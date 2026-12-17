// 纯函数共用于浏览器试算和离线验收，输入统一为业务时钟起点后的分钟。
(() => {
  'use strict';
  const int = n => Number.isSafeInteger(n) && n >= 0;

  // 只比较同一批已核实订单，防止遗漏记录被当成失去覆盖。
  function diff(left, right) {
    const result = {both:[], gain:[], loss:[], neither:[]};
    const index = new Map(right.map(r => [r.orderId,r.fulfilled]));
    if (left.length !== right.length || index.size !== left.length) throw Error('snapshot');
    for (const {orderId:id,fulfilled} of left) {
      if (!index.has(id)) throw Error('snapshot');
      const key = fulfilled ? (index.get(id) ? 'both':'loss') : (index.get(id) ? 'gain':'neither');
      result[key].push(id);
      index.delete(id);
    }
    return result;
  }

  // 从承运截止和承诺送达两条约束倒推最晚齐料时点。
  function orders(rows) {
    return rows.map(o => ({id:o.orderId,n:o.baskets,
      end:Math.min(o.carrierCutoffMinute,o.promisedMinute-o.deliveryMinutes)-o.assemblyMinutes}));
  }

  // 单一紧缺件、无调拨场景下整单分配。未齐套的单不消耗库存。
  function allocate(rows, units, minute, target) {
    const queue = [...rows].sort((a,b)=>Number(target.includes(b.id))-Number(target.includes(a.id))
      || a.end-b.end || a.id.localeCompare(b.id));
    const won=[];
    for (const row of queue) {
      if (minute<=row.end && row.n<=units) {
        units-=row.n;
        won.push(row.id);
      }
    }
    return won;
  }

  // 按数量递增逐个验证。可行性只在订单过期边界改变，逆序检查这些时点，不能二分数量。
  function search(rows, q) {
    const {target,minimum,limit,available,budget,cost,lead}=q;
    if (![minimum,limit,available,budget,cost].every(int) || limit>500 || !minimum ||
        (lead!==null && !int(lead)) || !rows.length || rows.some(o=>!int(o.n)||!o.n||!Number.isInteger(o.end))
        || target.some(id=>!rows.some(o=>o.id===id))) return {unknown:true};
    const times=[...new Set([available,...rows.map(o=>o.end).filter(t=>t>=available)])].sort((a,b)=>b-a);
    let near={score:-Infinity};
    for (let n=0;n<=limit && n*cost<=budget;n++) {
      for (const minute of times) {
        const won=allocate(rows,n,minute,target);
        const missed=target.filter(id=>!won.includes(id));
        const score=won.length-missed.length*(rows.length+1);
        if (score>near.score) near={won,missed,score,n,minute};
        if (!missed.length && won.length>=minimum) {
          return {possible:true,need:n,until:minute,won,cost:n*cost,call:lead===null?null:minute-lead};
        }
      }
    }
    return {possible:false,near};
  }

  // 凭据编号幂等，答复按实际答复时间排序。提前批次是原采购量的子集。
  function balance(events,total,now) {
    const seen=new Map();
    let received=0,reply=null;
    for (const e of events) {
      if (!e.id || !int(e.at) || !int(e.qty) || e.qty>total) throw Error('invalid');
      const token=JSON.stringify(e);
      if (seen.has(e.id)) {
        if (seen.get(e.id)!==token) throw Error('conflict');
        continue;
      }
      seen.set(e.id,token);
      if (e.at>now) continue;
      if (e.kind==='receipt') received+=e.qty;
      else if (['reply','decline','request'].includes(e.kind) && (!reply||e.at>=reply.at)) reply=e;
    }
    if (received>total) throw Error('over');
    const open=reply?.kind==='reply'?Math.max(0,reply.qty-received):0;
    const next=reply && received<total && (reply.kind==='decline'||((open||reply.kind==='request')&&now>=reply.due))?[reply.id]:[];
    return {received,transit:total-received,reply,open,early:reply?.eta>=now?open:0,next};
  }

  // 按标识对账，首次只有基线。排序优先考虑截止时间，其次必保条件。
  function delta(before,items) {
    const old=new Set((before||items).map(x=>x.id)), ids=new Set(items.map(x=>x.id));
    return {added:[...ids].filter(id=>!old.has(id)),closed:[...old].filter(id=>!ids.has(id)),
      kept:before?[...ids].filter(id=>old.has(id)):[],
      active:[...items].sort((a,b)=>a.end-b.end||Number(!!b.pin)-Number(!!a.pin)||a.id.localeCompare(b.id))};
  }

  // 室外湿度仅触发复检。已隔离库存即使完成移库，也需复检后才可恢复使用。
  function quarantine(lots,confirmed,capacity,minutes) {
    const result={moved:[],left:[],affected:[],stop:[],notify:[],pending:[]};
    if (!confirmed) return result;
    for (const lot of lots) {
      if (!lot.order || !lot.id) result.pending.push(lot);
      else if (lot.stage==='stock') {
        result.affected.push(lot.order);
        if (capacity>=lot.qty && minutes>=lot.minutes) {
          capacity-=lot.qty;
          minutes-=lot.minutes;
          result.moved.push(lot);
        } else result.left.push(lot);
      } else if (lot.stage==='transit') result.stop.push(lot);
      else if (lot.stage==='delivered') result.notify.push(lot);
    }
    return result;
  }

  // 按已满足数量保留最低含运费成本。每家可以跳过，或按起订量至容量整件下单。
  function buy(offers,demand,budget,end) {
    if (![demand,budget,end].every(int)||demand>500) throw Error('range');
    let plans=new Map([[0,{cost:0,units:[]}]]);
    for (const o of offers) {
      if (![o.min,o.cap,o.price,o.fee,o.eta].every(int)||o.cap>500) throw Error('range');
      const next=new Map();
      for (const [filled,p] of plans) {
        for (let n=0;n<=(o.eta<=end?o.cap:0);n++) {
          if (n && n<o.min) continue;
          const v=Math.min(demand,filled+n), cost=p.cost+(n?o.fee+n*o.price:0);
          if (cost<=budget && (!next.has(v)||next.get(v).cost>cost)) next.set(v,{cost,units:[...p.units,n]});
        }
      }
      plans=next;
    }
    const best=Math.max(...plans.keys());
    return {...plans.get(best),gap:demand-best};
  }
  // 优先占用未超过本单时限的最晚批次。只有能够全部分配时才消耗供应。
  function distribute(rows, supply, target) {
    const chunks=supply.map(x=>[...x]).sort((a,b)=>b[0]-a[0]);
    const queue=[...rows].sort((a,b)=>Number(target.includes(b.id))-Number(target.includes(a.id))||a.end-b.end);
    return queue.map(o=>{
      const eligible=chunks.filter(([t])=>t<=o.end);
      const gap=Math.max(0,o.n-eligible.reduce((n,c)=>n+c[1],0));
      if(!gap){
        let need=o.n;
        for (const c of eligible){
          const take=Math.min(need,c[1]);
          need-=take;
          c[1]-=take;
        }
      }
      return {orderId:o.id,gap,fulfilled:gap===0};
    });
  }

  // 按供应类型、来源和 SKU 关联共享余额，排除其他订单独享的预留。
  function competitors(rows,id,part){
    const key=x=>JSON.stringify([x.kind,x.source,x.sku]);
    const pool=new Set((part.availableSources||[]).filter(x=>x.shared).map(key));
    return rows.filter(o=>o.orderId!==id&&o.components.some(c=>
      (c.sources||[]).some(x=>x.shared&&pool.has(key(x))))).map(o=>o.orderId);
  }
  const rules={distribute,competitors,diff,orders,allocate,search,balance,delta,quarantine,buy};
  if (typeof module!=='undefined') module.exports=rules;
  else window.RescueRules=rules;
})();
