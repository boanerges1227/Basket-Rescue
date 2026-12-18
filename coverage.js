// 官方销售快照的整单齐套试算。只读输入，不产生实物预留或采购分配。
(() => {
  'use strict';
  const VERSION='1.7.0';
  const compare=(a,b)=>a<b?-1:a>b?1:0;
  const byDate=(a,b)=>compare(a.date,b.date)||compare(a.id,b.id);
  const each=unit=>typeof unit==='string' && unit.toUpperCase()==='EACH';
  const natural=n=>Number.isSafeInteger(n) && n>=0;
  const key=id=>typeof id==='string' && !!id && !(id in Object.prototype);

  // 仓库日期只比较日历天。用 UTC 计算天差，避免本地夏令时改变第 21 天的边界。
  function validDay(day) {
    if(typeof day!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(day)) return false;
    const value=Date.parse(day);
    return Number.isFinite(value) && new Date(value).toISOString().slice(0,10)===day;
  }

  // 仅排序时忽略 T 与空格的差异，纯日期等同仓库零点，原始到期字段保留。
  function expiryKey({expires}) {
    const raw=String(expires);
    return raw.slice(0,10)+(raw.slice(11)||'00:00:00');
  }

  // 所有累计值均须为精确整数，避免用截断或浮点舍入弥补非法数量。
  function add(table,sku,n) {
    if(!key(sku)||!natural(n)||!natural((table[sku]||0)+n)) throw Error('quantity');
    table[sku]=(table[sku]||0)+n;
  }

  // 主键唯一性和外部输入 ID 均在分配前核对，避免重复占用或静默跳过。
  function unique(ids, allowed) {
    const set=new Set(ids);
    if(set.size!==ids.length || ids.some(id=>!key(id)||(allowed&&!allowed.has(id)))) throw Error('id');
    return set;
  }

  // 业务日锁定历史发运。等待只增加到期订单和淘汰库存，不纳入未来发运。
  function buildPool(snapshot,basis='requested',packDay=snapshot.day,heldIds=[]) {
    const {day,source,snapshotHash,bom,lines}=snapshot;
    if(!['requested','promised'].includes(basis)||!validDay(day)||!validDay(packDay)||packDay<day) throw Error('date');
    const issues=[...(snapshot.issues||[])], blocked=new Set(issues.map(i=>i.order));
    const grouped=new Map(), orders=[], demand={}, stock={};
    unique(lines.map(line=>line.id));
    for(const recipe of Object.values(bom)){
      if(!recipe || Object.entries(recipe).some(([sku,n])=>!key(sku)||!natural(n)||!n)) throw Error('BOM');
    }
    // 先按整单隔离异常，再展开配方。坏行不能使同单其余行看似齐套。
    for(const line of lines){
      const {order:id,store,requested,promised,open,sku}=line;
      if(blocked.has(id)) continue;
      const group=grouped.get(id)||{id,store,requested,promised,date:line[basis],baskets:0,needs:{},lines:[]};
      if(!key(id)||!store||!each(line.unit)||!natural(open)||!natural(line.sent)||!natural(line.demand)||!line.demand
        ||line.demand!==line.sent+open||!key(sku)||!Object.keys(bom[sku]||{}).length
        ||store!==group.store||requested!==group.requested||promised!==group.promised){
        issues.push({order:id,line:line.id,code:'line'});
        blocked.add(id);
        continue;
      }
      group.lines.push(line);
      grouped.set(id,group);
    }
    let dueOrders=0;
    for(const order of grouped.values()){
      if(blocked.has(order.id)) continue;
      if(!validDay(order.requested)||!validDay(order.promised)){
        issues.push({order:order.id,code:'date'});
        continue;
      }
      if(order.date>packDay) continue;
      dueOrders++;
      order.lines.sort((a,b)=>compare(a.id,b.id));
      for(const line of order.lines){
        if(!line.open) continue;
        order.baskets+=line.open;
        for(const [sku,n] of Object.entries(bom[line.sku])) add(order.needs,sku,n*line.open);
      }
      if(!order.baskets) continue;
      for(const [sku,n] of Object.entries(order.needs)) add(demand,sku,n);
      orders.push(order);
    }
    orders.sort(byDate);

    const held=unique(heldIds,unique(snapshot.lots.map(lot=>lot.id)));
    const cutoff=Date.parse(packDay)+21*86400000;
    const lots=snapshot.lots.map(lot=>{
      const {id,sku,expires,unit,qty,warehouse}=lot, date=expires?.slice(0,10);
      const valid=key(sku)&&warehouse&&each(unit)&&natural(qty)&&validDay(date)
        && /^\d{4}-\d{2}-\d{2}([ T]([01]\d|2[0-3]):[0-5]\d:[0-5]\d)?$/.test(expires);
      const eligible=!!valid&&!held.has(id)&&Date.parse(date)>cutoff;
      if(!valid) issues.push({code:'lot',id});
      if(key(sku)) add(stock,sku,eligible?qty:0);
      return {...lot,held:held.has(id),eligible};
    }).sort((a,b)=>compare(expiryKey(a),expiryKey(b))||compare(a.id,b.id));
    const components=Object.keys(demand).sort().map(sku=>({sku,demand:demand[sku],stock:stock[sku]||0,
      gap:Math.max(0,demand[sku]-(stock[sku]||0))}));
    return {day,source,snapshotHash,basis,packDay,heldIds:[...held].sort(),lots,stock,demand,
      orders,ids:orders.map(o=>o.id),issues,components,shortages:components.filter(c=>c.gap),
      dueOrders,openOrders:orders.length,openBaskets:orders.reduce((n,o)=>n+o.baskets,0),
      storeCount:new Set(orders.map(o=>o.store)).size};
  }

  // 指定订单优先，其余订单沿用日期顺序。合格批次先到期先出，模拟数量另记并最后使用。
  function allocate(pool,orderedIds=pool.ids,extra={}) {
    const orders=new Map(pool.orders.map(o=>[o.id,o]));
    const first=unique(orderedIds,orders), remaining={...pool.stock}, balances={}, supplies=new Map();
    const ids=[], rows=[];
    let baskets=0;
    // 建立本轮独立批次余额，原始批次永远不随方案变化。
    function supply(id,sku,qty,simulated) {
      if(Object.hasOwn(balances,id)) throw Error('lot');
      balances[id]=qty;
      if(!supplies.has(sku)) supplies.set(sku,[]);
      supplies.get(sku).push({lotId:id,sku,simulated});
    }
    for(const lot of pool.lots) if(lot.eligible) supply(lot.id,lot.sku,lot.qty,false);
    for(const [sku,n] of Object.entries(extra)){
      if(!Object.hasOwn(pool.demand,sku)) throw Error('sku');
      add(remaining,sku,n);
      if(n) supply('SIM:'+sku,sku,n,true);
    }
    for(const orderId of [...first,...pool.ids.filter(id=>!first.has(id))]){
      const order=orders.get(orderId), gaps=[], picks=[];
      const needs=Object.entries(order.needs).sort(([a],[b])=>compare(a,b));
      // 完整预检后才动用任何物料，未齐套行保留当时所有缺料。
      for(const [sku,n] of needs){
        const gap=n-(remaining[sku]||0);
        if(gap>0) gaps.push({sku,gap});
      }
      rows.push({orderId,fulfilled:!gaps.length,picks,gaps});
      if(gaps.length) continue;
      ids.push(orderId);
      baskets+=order.baskets;
      for(const [sku,n] of needs){
        let need=n;
        for(const lot of supplies.get(sku)){
          const qty=Math.min(need,balances[lot.lotId]);
          if(qty) picks.push({...lot,qty});
          balances[lot.lotId]-=qty;
          remaining[sku]-=qty;
          need-=qty;
          if(!need) break;
        }
        if(need) throw Error('balance');
      }
    }
    return {ids,count:ids.length,baskets,rows,balances,remaining,extra:{...extra}};
  }

  // 单一瓶颈时，先配用量少的整单。同量时按所选发运日及原始 ID 排序。
  function byUsage(pool,sku=pool.shortages[0]?.sku) {
    return [...pool.orders].sort((a,b)=>(a.needs[sku]||0)-(b.needs[sku]||0)||byDate(a,b)).map(o=>o.id);
  }

  // FNV-1a 只用于识别已过时的本地解释。正式复核须由服务端重新校验来源并计算。
  function fingerprint(pool,base,{target,maxLoss=0,pinnedIds=[]}) {
    const {source,snapshotHash,day,basis,packDay,heldIds,lots,orders}=pool;
    const data=JSON.stringify([VERSION,source,snapshotHash,day,basis,packDay,heldIds,
      lots.map(l=>[l.id,l.sku,l.qty,l.expires,l.unit,l.warehouse]),
      orders.map(o=>[o.id,o.date,o.needs]),[...base.ids].sort(),target,maxLoss,
      Array.isArray(pinnedIds)?[...pinnedIds].sort():null]);
    let hash=0xcbf29ce484222325n;
    for(let i=0;i<data.length;i++) hash=BigInt.asUintN(64,(hash^BigInt(data.charCodeAt(i)))*0x100000001b3n);
    return hash.toString(16).padStart(16,'0');
  }

  // 每个前缀给出本组保留指定张数时最低的组件用量。
  function prefix(ids,units) {
    const sums=[0];
    for(const id of ids) sums.push(sums[sums.length-1]+units.get(id));
    return sums;
  }

  // 先固定全部必保单。每个可改排数只需检查基线内、外各自最省的前缀。
  // 给定目标时最小化补货量，给定到货量时最大化整单数，同分优先少改排。
  function solve(pool,base,{target,maxLoss=0,pinnedIds=[]},cap) {
    const sku=pool.shortages[0]?.sku??null, stock=pool.stock[sku]||0;
    const fixed=cap!==undefined;
    const ids=new Set(pool.ids);
    const valid=items=>Array.isArray(items)&&new Set(items).size===items.length&&items.every(id=>ids.has(id));
    if(!valid(base.ids)||!valid(pinnedIds)||!natural(maxLoss)
      ||(fixed?!natural(cap)||!natural(stock+cap):!natural(target)||!target||target>ids.size)) return null;
    const past=new Set(base.ids), pins=new Set(pinnedIds), ranked=byUsage(pool,sku);
    const units=new Map(pool.orders.map(o=>[o.id,o.needs[sku]||0]));
    const inside=[], outside=[];
    for(const id of ranked) if(!pins.has(id)) (past.has(id)?inside:outside).push(id);
    const locked=pinnedIds.reduce((n,id)=>n+units.get(id),0);
    const keep=prefix(inside,units), gain=prefix(outside,units);
    let best=null, y=0;
    for(let lost=0;lost<=Math.min(maxLoss,inside.length);lost++){
      const x=inside.length-lost, used=locked+keep[x];
      if(fixed){
        // 随着基线保留数减少，剩余容量只增不减，外组游标只需前进。
        if(used>stock+cap) continue;
        while(y<outside.length && used+gain[y+1]<=stock+cap) y++;
      }else{
        y=Math.max(0,target-pins.size-x);
        if(y>outside.length) break;
      }
      const extra=Math.max(0,used+gain[y]-stock), count=pins.size+x+y;
      if(!best||(fixed?count>best.count:extra<best.extra)) best={x,y,count,extra};
    }
    if(!best) return null;
    // 重新执行全组件、逐批次分配。目标之外的剩余量仍按同一优先级尝试补入整单。
    const chosen=new Set([...pins,...inside.slice(0,best.x),...outside.slice(0,best.y)]);
    const queue=[...pool.ids.filter(id=>pins.has(id)),...inside.slice(0,best.x),...outside.slice(0,best.y),
      ...ranked.filter(id=>!chosen.has(id))];
    const qty=fixed?cap:best.extra;
    const plan=allocate(pool,queue,sku&&qty?{[sku]:qty}:{});
    if(plan.ids.slice(0,chosen.size).some(id=>!chosen.has(id))||plan.count<chosen.size) throw Error('coverage');
    return {plan,sku,minExtra:best.extra};
  }

  // 有多个短缺或待核实的输入时，保留供需清单，关闭单物料反推。
  function frontier(pool,base,constraints={}) {
    const inputsHash=fingerprint(pool,base,constraints);
    const fail=(status,reason)=>({status,reason,sku:null,minExtra:null,plan:null,gain:[],loss:[],inputsHash});
    if(pool.issues.length) return fail('unverified','issues');
    if(pool.shortages.length>1) return fail('multiShortage','components');
    const result=solve(pool,base,constraints);
    if(!result) return fail('infeasible','constraints');
    const rules=typeof module!=='undefined'?require('./desk-rules.js'):window.RescueRules;
    const baseline=new Set(base.ids);
    const before=pool.ids.map(orderId=>({orderId,fulfilled:baseline.has(orderId)}));
    const {gain,loss}=rules.diff(before,result.plan.rows);
    return {...result,status:'ok',reason:null,gain,loss,inputsHash};
  }

  // 到货上限固定时忽略理想目标，若连必保单和保留数都无法满足则不提供名单。
  function attainable(pool,base,constraints,extraQty) {
    if(pool.issues.length||pool.shortages.length>1||!natural(extraQty)) return null;
    return solve(pool,base,constraints,extraQty)?.plan??null;
  }

  const api={VERSION,buildPool,allocate,byUsage,frontier,attainable};
  if(typeof module!=='undefined') module.exports=api;
  else window.Coverage=api;
})();
