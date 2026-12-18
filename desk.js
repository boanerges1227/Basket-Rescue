// 多单救援决策台。演练输入和官方销售快照隔离，任何试算都不会调用库存过账。
(() => {
  'use strict';
  BasketI18n.add({'Decision desk':'决策台','Kit coverage':'齐套试算'});
  const D=window.RescueRules;
  const L=(en,zh)=>BasketI18n.lang==='zh-CN'?zh:en;
  const list=ids=>ids.join(' · ')||'—';
  const pad=n=>String(n).padStart(2,'0');
  const time=n=>n==null?'—':n<0?L('Already passed','已过期'):pad(6+Math.floor(n/60))+':'+pad(n%60);
  const fmt=plan=>plan==='deadline'?L('Deadline','截止优先'):L('Whole orders','整单优先');
  const state=new Map();
  let sales,active;
  document.addEventListener('basket-language-change',()=>active?.());

  // 仅创建文本节点，凭据、备注和外部字段不作为 HTML 解释。
  function h(tag,cls,...children) {
    const e=document.createElement(tag);
    if (cls) e.className=cls;
    e.append(...children);
    return e;
  }
  function btn(id,label,action) {
    const b=h('button','',label);
    b.type='button'; b.id=id; b.onclick=action;
    return b;
  }
  function input(key,value,type='number',max=1079) {
    const e=h('input');
    e.type=type;e.id=key;e.value=value??'';
    if(type==='number'){e.min=0;e.max=max;e.step=1;}
    return e;
  }
  function select(id,choices,value) {
    const e=h('select');e.id=id;
    for(const [key,label] of choices) e.add(new Option(label,key));
    e.value=value;
    return e;
  }
  const field=(title,control)=>h('label','',title,control);
  const note=text=>h('p','dd-note',text);
  const bar=(...items)=>h('div','dd-bar',...items);
  const stat=(title,value,cls='')=>h('div','dd-stat '+cls,h('small','',title),h('strong','',String(value)));
  const stats=(...items)=>h('div','dd-stats',...items);
  const num=e=>e.value!==''&&e.checkValidity()?Number(e.value):null;
  const warn=()=>h('p','dd-bad',L('Check the required values and times.','请核对必填字段和时点。'));
  function download(name,data) {
    const link=h('a');
    link.href=URL.createObjectURL(new Blob([JSON.stringify(data,null,2)],{type:'application/json'}));
    link.download=name+'.json';link.click();
    setTimeout(()=>URL.revokeObjectURL(link.href),2000);
  }
  // 同一业务输入保留试算草稿，已保存的历史方案只展示其冻结值。
  window.RescueDesk=function(p,decision,model,refresh) {
    const root=h('section','dd'), tabs=h('div','dd-tabs'), body=h('div','dd-body');
    root.translate=false;
    const [left,right]=p.candidates, impact=p.impact;
    const pending=(impact.lines||[]).filter(x=>!x.executable).map(x=>x.orderId);
    const rows=D.orders(p.spec.orders);
    const authorized=['BR14-A','BR14-B','BR14-C'].includes(model.operatorOrder);
    const supported=!decision && impact.purchaseLineId==='BR14-PO-1' && rows.length===3 &&
      rows.every(o=>impact.lines.some(x=>x.orderId===o.id&&x.executable&&x.required===o.n));
    const key=p.version+(decision?.id||'');
    if(!state.has(key)) state.set(key,{tab:'compare',events:[],now:10,filter:'due',page:0,query:'',
      q:{target:['BR14-A'],minimum:1,available:0,limit:20,budget:40,cost:2,lead:30},
      dry:5,crew:8,hold:false,offers:[[10,1,40,3,4],[10,1,30,2,0],[6,2,40,2,1],[4,1,50,1,1]],
      purchase:[10,20,60],note:'',baseline:null});
    const s=state.get(key);
    let reverse=false, current=null;
    const nav=[['compare','Order changes','逐单对比'],['clock','Call window','催单时限'],['supplier','Supplier','供应商答复'],
      ['sales','Sales audit','销售对账'],['risk','Lot hold','批次隔离'],['buy','Sourcing','备用采购'],
      ['shift','Handover','交班'],['ai','Ask AI','AI 问答']];
    const draw={compare,clock,supplier,sales:audit,risk,buy,shift,ai};
    const enabled=supported?nav:nav.filter(([id])=>['compare','sales','buy'].includes(id));
    if(!supported) s.tab='compare';
    const balance=()=>D.balance(s.events,impact.orderedUnits,s.now);
    const analysis=()=>D.search(rows,s.q);
    const groups=()=>D.diff(...(reverse?[right.orders,left.orders]:[left.orders,right.orders]));
    const recommended=p.candidates.find(x=>x.strategy===p.recommended);
    const covered=plan=>plan?.orders.filter(x=>x.fulfilled).map(x=>x.orderId)||[];
    const deficit=p.budget==null?0:Math.max(0,Math.min(...p.candidates.map(x=>x.freightCNY))-p.budget);
    function reason(){
      if(!recommended) return L('No eligible plan under current constraints','当前约束下无可选方案');
      if(p.pinned) return L('Protected order · ','必保订单 · ')+p.pinned;
      return left.wholeOrders!==right.wholeOrders?L('More complete orders on time','预计准时整单更多'):
        left.freightCNY!==right.freightCNY?L('Lower freight','运费更低'):L('Tie · earliest deadline first','结果相同，默认截止优先');
    }
    // 切换语言只刷新展示，绝不重放操作。
    function render(){
      tabs.replaceChildren();
      for (const [id,en,zh] of enabled) {
        const b=btn('tab-'+id,L(en,zh),()=>{s.tab=id;render()});
        b.dataset.desk=id;
        b.setAttribute('aria-pressed',String(s.tab===id));tabs.append(b);
      }
      body.replaceChildren();
      // 交班、实收和问答共享同一读取屏障，不能将尚未读取的日志误报为零。
      if(authorized && ['supplier','shift','ai'].includes(s.tab) && !s.loaded){
        body.append(note(L('Reading supplier journal…','正在读取答复日志…')));
        if(!s.loading) s.loading=journal().finally(()=>{s.loading=null});
        s.loading.then(()=>{if(root.isConnected)render()}).catch(()=>{
          if(root.isConnected && ['supplier','shift','ai'].includes(s.tab))
            body.replaceChildren(btn('retry-load',L('Retry journal','重试读取'),render));
        });
        return;
      }
      draw[s.tab]();
    }
    active=()=>{if(root.isConnected) render()};
    root.append(tabs,body);
    render();
    // 只读校验历史决定的输入。即使失败仍允许阅读旧证据，不宣称其有效。
    if(decision) checkVersion();
    async function checkVersion(){
      try{
        const response=await window.readSample('./rescue',{cache:'no-store'});
        if(response.ok) current=(await response.json()).version===p.version;
      }catch{current=null}
      if(root.isConnected&&s.tab==='compare')render();
    }
    return root;

    // 使用同一版输入生成页面和可复查的导出文件，保留两种方案的逐单用料。
    function review(){
      return {snapshot:p.version,clockUTC:impact.clockUTC||null,strategyVersion:'1.6.0',
        direction:(reverse?[right,left]:[left,right]).map(x=>x.strategy),budget:p.budget,pinned:p.pinned,
        groups:groups(),pending,recommended:p.recommended,reason:reason(),impact,plans:p.candidates,
        decision:decision?.id||null,strategy:decision?.strategy||null,current,actual:decision?.actual||[]};
    }
    function compare(){
      const g=groups(), net=g.gain.length-g.loss.length;
      const [a,b]=reverse?[right,left]:[left,right];
      const direction=fmt(a.strategy)+' → '+fmt(b.strategy);
      const title=h('h2','',direction+'   /   '+L('Net ','净变化 ')+(net>0?'+':'')+net);
      const header=bar(title,btn('reverse',L('Reverse','反向比较'),()=>{reverse=!reverse;render()}),
        btn('export-review',L('Export evidence ↓','导出凭据 ↓'),()=>download('BR16-review',review())));
      const cells=stats();
      for(const [id,en,zh,cls] of [['gain','Newly covered','新增覆盖','good'],['loss','Displaced','失去覆盖','bad'],
          ['both','Kept','共同保住',''],['neither','Still waiting','仍未覆盖','']]){
        const box=stat(L(en,zh)+' · '+g[id].length,list(g[id]),cls);
        box.dataset.group=id;cells.append(box);
      }
      body.append(header,cells);
      const advice=h('p',recommended?'dd-good':'dd-bad',(recommended?L('Recommend ','推荐 ')+fmt(p.recommended)+' · ':'')+reason());
      if(deficit){advice.id='deficit';advice.append(L(' · Additional freight required ',' · 运费预算还差 ')+'CNY '+deficit);}
      body.append(advice);
      if(pending.length) body.append(note(L('Unverified links · excluded   ','关联待确认，未计入   ')+list(pending)));
      const details=h('details','',h('summary','',L('Snapshot & per-order evidence','快照与逐单证据')+'  ·  '+p.version.slice(0,12)));
      details.append(note([impact.clockUTC||L('Scenario minutes','场景分钟'),'v1.6.0',p.version,
        L('Budget ','预算 ')+(p.budget??'∞'),L('Protected ','必保 ')+(p.pinned||'—')].join(' · ')));
      for (const plan of [a,b]) {
        for(const o of plan.orders) {
          const info=h('details','',h('summary','',fmt(plan.strategy)+' · '+o.orderId+' · '+
            L('Latest start +','最晚组装 +')+o.latestAssemblyMinute+' min'));
          for(const c of o.components){
            const users=D.competitors(plan.orders,o.orderId,c);
            info.append(note([c.sku,L('Short ','缺口 ')+c.shortage,
              L('From ','来源 ')+list((c.sources||[]).map(x=>x.source+' × '+x.units)),
              L('Other allocations ','其他占用 ')+list(users)].join(' · ')));
          }
          details.append(info);
        }
      }
      body.append(details);
      if(!supported&&!decision) body.append(note(L('Need all three verified BR14 orders for the isolated supplier rehearsal.','独立供应商演练需三张关联完整且仍未完成的 BR14 订单。')));
      if(decision){
        const status=h('p',current===false?'dd-bad':'dd-note',current===false?
          L('Expired · stock or ETA changed. Recalculate and requote.','旧建议已失效，库存或到货信息已变化，请重新试算并核价。'):
          current?L('Frozen inputs still match · verify before execution','历史快照仍匹配，执行前须复核'):L('Historical record · validity unverified','历史记录，有效性待核实'));
        if(current===false)status.id='stale';
        body.append(status);
      }
      else body.append(bar(btn('refresh-desk',L('Recheck inputs','复查当前输入'),refresh),
        note(L('Estimates only · shipment and signed delivery require separate receipts.','仅为试算，发运与签收各需独立凭据。'))));
    }

    // 在关闭调拨的演练中，反推满足整单目标的最小可用数量和最晚时点。
    function clock(){
      const q=s.q;
      body.append(h('h2','',L('What must arrive, and by when?','最少要到多少件，最迟几点能用？')),
        note(L('Isolated BR14 · 06:00 UTC + minutes · zero stock · transfers off · one part per basket',
          '独立 BR14 演练 · 06:00 UTC 起算，单位为分钟 · 零库存 · 关闭调拨 · 每篮一件')));
      const targets=rows.map(o=>{
        const c=input('pin-'+o.id,'','checkbox'); c.checked=q.target.includes(o.id);
        return [o,c];
      });
      body.append(bar(...targets.map(([o,c])=>field(o.id+' × '+o.n+' · '+time(o.end),c))));
      const fields=[['minimum','Minimum orders','目标整单数',3],['limit','Max units','数量上限',20],['available','Earliest +min','最早可用 +分钟'],
        ['cost','CNY / unit','每件费用（元）',9999],['budget','CNY limit','费用上限（元）',999999],['lead','Lead time (optional)','催单提前量（可空）']];
      const controls={};
      const form=bar(...fields.map(([k,en,zh,max])=>field(L(en,zh),controls[k]=input(k,q[k],'number',max))));
      const result=h('div');
      form.append(btn('calculate',L('Calculate','反推'),()=>{
        const next={target:targets.filter(t=>t[1].checked).map(t=>t[0].id)};
        for (const [k,e] of Object.entries(controls)) next[k]=num(e);
        if(D.search(rows,next).unknown||(!controls.lead.checkValidity())){result.replaceChildren(warn());return}
        s.q=next;render();
      }));
      body.append(form,result);
      const v=analysis();
      if(!v.possible){
        result.id='impossible';
        result.append(h('p','dd-bad',L('No solution · check quantity, cost or timing','无解，请核对数量、费用或时限')+
          ' · 0–'+q.limit+' · CNY '+q.budget+' · ≥ '+time(q.available)),
          note(L('Closest feasible allocation ','最接近的分配 ')+v.near.n+' × BR14-PART · '+time(v.near.minute)+' · '+list(v.near.won)+
          L(' · Uncovered targets ',' · 未满足目标 ')+list(v.near.missed)));
      } else {
        result.id='need-result';
        result.append(stats(stat(L('Minimum units','最低数量'),v.need,'good'),stat(L('Usable by UTC','最晚齐料 UTC'),time(v.until)),
          stat(L('Call by UTC','最晚催单 UTC'),time(v.call)),stat(L('Cost','费用'),'CNY '+v.cost)),
          note(L('Covered ','预计保住 ')+list(v.won)+' · '+L('Formula: min(carrier cutoff, promise − delivery) − assembly',
          '最晚齐料取承运截止与承诺减配送时间的较早值，再扣除组装时间')));
      }
      for(const c of [...Object.values(controls),...targets.map(t=>t[1])]) c.oninput=()=>result.replaceChildren(note(L('Recalculate after editing','输入已变更，请重新反推')));
    }

    // 已收仅在凭据时点起可用。未收提前批与原在途余额互斥，按订单截止前可用量分配。
    function forecast(events){
      const b=D.balance(events,impact.orderedUnits,s.now);
      const chunks=events.filter(x=>x.kind==='receipt'&&x.at<=s.now).map(e=>[e.at,e.qty]);
      if(b.early) chunks.push([b.reply.eta,b.early]);
      if(p.spec.event.revisedMinute>=s.now) chunks.push([p.spec.event.revisedMinute,b.transit-b.open]);
      return D.distribute(rows,chunks,s.q.target);
    }
    // 操作员会话使用受保护的本地日志，访客只保留本页演练数据。
    async function journal(event){
      const options=event?{method:'POST',headers:{'X-Basket-Rescue':'dispatch','Content-Type':'application/json'},
        body:JSON.stringify({event,revision:s.events.length})}:{cache:'no-store'};
      const response=await window.readSample('./supplier-journal',options);
      if(!response.ok) throw Error('journal');
      const data=await response.json();
      s.events=data.events;s.loaded=true;
      s.now=Math.max(s.now,...s.events.map(x=>x.at));
    }
    function supplier(){
      const b=balance(),r=b.reply;
      const now=input('now',s.now);
      body.append(h('h2','',L('Early delivery · independent 20-unit rehearsal','提前到货 · 独立 20 件演练')),
        note(L('06:00 UTC + minutes · no transfers or SCO posting · ','06:00 UTC 起算，单位为分钟 · 关闭调拨，不过账至 SCO · ')+
          (authorized?L('Local operator journal','本地操作员日志'):L('Guest simulation · resets on reload','访客试算，刷新即清空'))),
        bar(field(L('Clock +min','当前时点 +分钟'),now),btn('advance',L('Advance clock','推进时钟'),()=>{
          if(num(now)===null||num(now)<s.now){now.value=s.now;return}
          s.now=num(now);render();
        }),note(time(s.now)+' UTC')));
      const totals=stats(stat(L('Received','演练实收'),b.received),stat(L('In transit','在途'),b.transit),
        stat(L('Early gap','提前批尚欠'),b.open,'bad'),stat(L('Remaining original lot','原在途余量'),b.transit-b.open));
      totals.id='balance';body.append(totals);
      const after=forecast(s.events),before=forecast(s.events.slice(0,-1)),change=D.diff(before,after);
      body.append(note(L('Forecast · ','预计齐套 · ')+list(after.filter(o=>o.fulfilled).map(x=>x.orderId))+
        L(' / Gained ',' / 新保住 ')+list(change.gain)+L(' / Lost ',' / 失去 ')+list(change.loss)));
      const gaps=after.filter(o=>o.gap&&s.q.target.includes(o.orderId));
      if(b.next.length||gaps.length){
        const msg=h('p','dd-bad',(r?.owner||'—')+' · '+(b.next.length?L('Escalate once · ','升级跟进一项 · '):L('Verify gap · ','核实缺口 · '))+
          list(gaps.map(x=>x.orderId+' −'+x.gap)));
        msg.id='escalate';body.append(msg);
      }
      const kinds=[['reply',L('Promise','承诺')],['request',L('Request','已催单')],['decline',L('Decline','拒绝')],['receipt',L('Receipt','演练收货')]];
      const kind=select('kind',kinds,'reply'),qty=input('qty',10,'number',20),at=input('at',s.now),
        eta=input('eta',Math.max(55,s.now)),due=input('due',Math.max(45,s.now)),owner=input('owner',r?.owner||model.operatorActor||'Alex','text'),
        ref=input('reference','EV-'+(s.events.length+1),'text');
      const line=input('line',impact.purchaseLineId,'text'),shipment=input('shipment','BR14-SHIP-1','text');
      line.readOnly=shipment.readOnly=true;
      kind.onchange=()=>{
        qty.disabled=['request','decline'].includes(kind.value);
        eta.disabled=kind.value!=='reply';due.disabled=kind.value==='receipt';
      };
      const error=h('div');
      const record=btn('record',L('Record & recalculate','登记并重算'),async()=>{
        const e={id:ref.value.trim(),kind:kind.value,line:line.value,shipment:shipment.value,at:num(at),
          qty:qty.disabled?0:num(qty),eta:eta.disabled?0:num(eta),due:due.disabled?0:num(due),owner:owner.value.trim()};
        try {
          if(!/^[A-Za-z0-9_-]{1,50}$/.test(e.id)||!e.owner||e.owner.length>60||e.at===null||e.eta===null||e.due===null||
            (!qty.disabled&&!e.qty)||(!eta.disabled&&e.eta<e.at)||(!due.disabled&&e.due<e.at)) throw Error();
          record.disabled=true;
          if(authorized) await journal(e);
          else {
            D.balance([...s.events,e],20,Math.max(e.at,s.now));
            if(!s.events.some(x=>x.id===e.id)) s.events.push(e);
          }
          s.now=Math.max(e.at,s.now);render();
        } catch {
          record.disabled=false;
          error.replaceChildren(warn(),note(L('Check duplicate reference, quantity and revision.','检查凭据编号、数量与版本。')));
          if(authorized) error.append(btn('reload-log',L('Reload journal','重读日志'),()=>{s.loaded=false;render()}));
        }
      });
      body.append(bar(field(L('Purchase line','采购行'),line),field(L('Shipment line','运输行'),shipment),field(L('Event','事件'),kind),
        field(L('Reference','凭据号'),ref),field(L('Owner','负责人'),owner),field(L('Time +min','发生 +分钟'),at),
        field(L('Units','数量'),qty),field(L('ETA +min','预计可用 +分钟'),eta),field(L('Follow up +min','跟进 +分钟'),due),record),error);
      for(const e of [...s.events].reverse()) body.append(note([e.id,time(e.at),e.owner,kinds.find(k=>k[0]===e.kind)[1],
        '× '+e.qty,e.kind==='reply'?'ETA '+time(e.eta):'',e.kind==='receipt'?'':L('Follow up ','跟进 ')+time(e.due),
        e.id===r?.id?L('Current','当前有效'):L('Recorded','已记录')].filter(Boolean).join(' · ')));
    }

    // 惰性加载固定销售快照，以订单为单位分页，显示行号、发运和组件来源。
    async function audit(){
      const out=h('div');body.append(out);
      if(!sales){
        out.append(note(L('Reconciling sales…','正在核对销售行…')));
        try{
          const response=await window.readSample('./sales.json');
          if(!response.ok) throw Error();
          sales=await response.json();
        }catch{out.replaceChildren(btn('retry-sales',L('Retry sales','重试对账'),render));return}
      }
      if(!body.contains(out)) return;
      const options=[['due',L('Due · still open','到期欠发')],['partial',L('Partially shipped','部分发运')],['zero',L('No shipment','未发运')],
        ['split',L('Multiple shipments','多次发运')],['done',L('Complete','完成')],['future',L('Future','未来到期')],['issues',L('Exceptions','异常')],['all',L('All','全部')]];
      const f=select('audit-filter',options,s.filter),q=input('query',s.query,'search');
      f.onchange=()=>{s.filter=f.value;s.page=0;render()};
      const summary=stats(stat(L('Due lines','到期行数'),sales.totals[0]),stat(L('Due orders','到期订单'),sales.totals[1]),
        stat(L('Due · open','到期欠发'),sales.totals[2],'bad'),stat(L('Exceptions','异常'),sales.issues.length));
      summary.id='sales-summary';
      const coverage=h('a','btn',L('Check whole-order coverage →','查看整单齐套试算 →'));
      coverage.id='sales-coverage';coverage.href='#/rescue?view=coverage';
      out.replaceChildren(coverage,summary,note(L('Requested ship date · ','按客户要求发运日 · ')+sales.day+' · SCO '+sales.source.slice(0,10)),
        bar(field(L('Status','状态'),f),field(L('Store / order / SKU','门店 / 订单 / SKU'),q),btn('find-sales',L('Search','搜索'),()=>{s.query=q.value.trim();s.page=0;render()})));
      if(s.filter==='issues'){
        out.append(note(L('Exceptions · ','异常记录 · ')+sales.issues.length));
        for(const item of sales.issues)out.append(note([item.code,item.id,item.line,item.shipment].join(' · ')));
        return;
      }
      const grouped=new Map();
      for(const line of sales.lines){
        if(!grouped.has(line.order)) grouped.set(line.order,[]);
        grouped.get(line.order).push(line);
      }
      const found=[...grouped.values()].filter(lines=>{
        const sent=lines.some(x=>x.sent), open=lines.some(x=>x.open), future=lines[0].requested>sales.day;
        return ({due:open&&!future,partial:open&&sent,zero:!sent,split:new Set(lines.flatMap(x=>x.history.filter(m=>m[3]).map(m=>m[1]))).size>1,
          done:!open,future,all:true})[s.filter]&&lines.some(x=>[x.store,x.id,x.sku].join(' ').toLowerCase().includes(s.query.toLowerCase()));
      });
      const pager=bar(note(found.length+L(' orders · page ',' 张订单 · 页 ')+(s.page+1)));
      if(s.page) pager.append(btn('prev','←',()=>{s.page--;render()}));
      if(found.length>(s.page+1)*10) pager.append(btn('next','→',()=>{s.page++;render()}));
      const area=h('div');area.id='sales-list';out.append(pager,area);
      for(const lines of found.slice(s.page*10,s.page*10+10)){
        const x=lines[0];
        const item=h('details','',h('summary','',x.store+' · '+x.order+' · '+L('Requested ','要求发运 ')+x.requested+L(' / Committed ',' / 承诺发运 ')+x.promised));
        for(const row of lines){
          item.append(h('strong','',row.id+' · '+row.sku),note(L('Ordered / shipped / open   ','订购 / 已发 / 欠发   ')+[row.demand,row.sent,row.open].join(' / ')));
          for(const [ref,id,date,n] of row.history) item.append(note([date,'× '+n,id,ref].join(' · ')));
          item.append(note('BOM · '+list(Object.entries(sales.bom[row.sku]||{}).map(([k,n])=>k+' × '+n+' / '+(sales.stock[k]??'—')))));
        }
        item.append(note(L('BOM per basket / eligible stock. See Kit coverage for shared stock. Purchase assignment unverified.',
          '每篮用量 / 合格库存。共享库存请查看齐套试算，采购归因待核实。')));
        area.append(item);
      }
    }

    // 独立追溯样例明确标注模拟库位和运输行，不从室外天气推断损坏。
    function lotCase(){
      const lots=[
        {id:'SIM-L01',bin:'Z1',order:'BR14-B',stage:'stock',qty:5,minutes:8},
        {id:'SIM-L02',bin:'Z2',order:'BR14-C',stage:'stock',qty:5,minutes:8},
        {id:'SIM-L03',bin:'SIM-TR03',order:'SIM-STORE-03',stage:'transit',qty:4},
        {id:'SIM-L04',bin:'SIM-POD04',order:'SIM-STORE-04',stage:'delivered',qty:3}
      ];
      return {lots,...D.quarantine(lots,s.hold,s.dry,s.crew)};
    }
    function risk(){
      const {lots,moved,left,stop,notify,affected}=lotCase();
      const hold=input('hold','','checkbox');hold.checked=s.hold;
      const cap=input('places',s.dry),crew=input('minutes',s.crew);
      body.append(h('h2','',L('Simulated humidity trace · 81% outdoors','模拟湿度追溯 · 室外 81%')),
        note(L('Outdoor warning prompts inspection only. Moving a lot does not release its hold.',
          '室外告警只触发复检。移库后仍需复检，不自动解除隔离。')),
        bar(field(L('Inspected · isolate affected lots','已复检，模拟隔离关联批次'),hold),
          field(L('Dry capacity (units)','干燥库容量（件）'),cap),field(L('Crew minutes','可用工时（分钟）'),crew),
          btn('review-hold',L('Simulate','模拟处置'),()=>{
            if(num(cap)===null||num(crew)===null){body.append(warn());return}
            s.dry=num(cap);s.crew=num(crew);s.hold=hold.checked;render();
          })));
      const free=10-lots.filter(l=>affected.includes(l.order)).reduce((n,l)=>n+l.qty,0);
      const box=stats(stat(L('Eligible units','可用件数'),free),stat(L('Whole orders at +30','第 30 分钟齐套'),list(D.allocate(rows,free,30,['BR14-B','BR14-C']))),
        stat(L('Unmoved units','未移件数'),left.reduce((n,l)=>n+l.qty,0),'bad'));
      if(s.hold) box.id='held';
      body.append(box);
      for(const lot of lots) {
        const action=moved.includes(lot)?L('Move & hold','移库隔离'):left.includes(lot)?L('Hold in place','原位隔离'):
          stop.includes(lot)?L('Evaluate interception','评估拦截'):notify.includes(lot)?L('Contact store','联系门店'):L('Inspect','待复检');
        body.append(bar(h('strong','',action),note([lot.id,lot.bin,lot.order,'× '+lot.qty,lot.minutes?lot.minutes+' min':''].join(' · '))));
      }
    }
    // 所有选项共用同一目标、交期和预算，采购组合只对两家备用报价进行拆单。
    function buy(){
      const names=[L('Expedite','加急'),L('Transfer','调拨'),L('Vendor A','备选 A'),L('Vendor B','备选 B')];
      const controls=s.purchase.map((n,i)=>input('p'+i,n,'number',[500,999999,1079][i]));
      body.append(h('h2','',L('Compare simulated offers','模拟报价对比')),bar(...controls.map((e,i)=>field([L('Target units','目标数量'),L('Budget CNY','预算（元）'),L('Latest +min','最晚到货 +分钟')][i],e))));
      const cells=s.offers.map((row,i)=>row.map((n,j)=>input('offer-'+i+'-'+j,n,'number',j<2?500:9999)));
      const labels=[L('Capacity','产能'),L('Minimum','起订'),L('ETA +min','到货 +分钟'),L('Unit CNY','单价'),L('Freight CNY','运费')];
      cells.forEach((arr,i)=>body.append(bar(h('strong','',names[i]),...arr.map((c,j)=>field(labels[j],c)))));
      const out=h('div');out.id='source-plan';
      body.append(btn('optimize',L('Recalculate','重新比价'),()=>{
        if([...controls,...cells.flat()].some(e=>num(e)===null)){out.replaceChildren(warn());return}
        s.purchase=controls.map(num);s.offers=cells.map(arr=>arr.map(num));render();
      }),out);
      const offers=s.offers.map(([cap,min,eta,price,fee])=>({cap,min,eta,price,fee}));
      const ranked=[[offers[0]],[offers[1]],offers.slice(2)].map((items,i)=>({...D.buy(items,...s.purchase),i}))
        .sort((a,b)=>a.gap-b.gap||a.cost-b.cost);
      for(const [index,r] of ranked.entries()){
        const label=r.i===2?L('Split A / B','拆单 A / B'):names[r.i];
        out.append(bar(h('strong',index?'':'dd-good',label),note(L('Units ','数量 ')+r.units.join(' / ')+' · CNY '+r.cost+
          L(' · Gap ',' · 剩余缺口 ')+r.gap)));
      }
      for(const e of [...controls,...cells.flat()])e.oninput=()=>out.replaceChildren(note(L('Recalculate after editing','输入已变更，请重新比价')));
    }

    // 将每个风险指向实际决策凭据或对应证据页。班次记录保留当时的结果和独立备注。
    function tasks(){
      const items=[],b=balance(),owner=b.reply?.owner||'—';
      for(const x of forecast(s.events).filter(x=>x.gap)){
        items.push({id:x.orderId,end:rows.find(r=>r.id===x.orderId).end,pin:s.q.target.includes(x.orderId),
          owner,tab:'clock',evidence:'BR14-PART × '+x.gap});
      }
      for(const id of b.next) items.push({id,end:b.reply.due,owner,tab:'supplier',evidence:impact.purchaseLineId});
      for(const id of pending) items.push({id,end:Infinity,owner,tab:'compare',evidence:impact.eventId});
      for(const lot of lotCase().left.concat(lotCase().stop,lotCase().notify)) items.push({id:lot.id,end:s.now,owner,tab:'risk',evidence:lot.bin});
      if(sales) {
        const due=new Map(sales.lines.filter(x=>x.open&&x.requested<=sales.day).map(x=>[x.order,x]));
        for(const x of due.values())items.push({id:x.order,end:Infinity,owner:'—',tab:'sales',evidence:x.store+' · '+x.requested});
      }
      return items;
    }
    function shift(){
      const items=tasks(),sheet=h('article','dd-sheet');
      const coverage=h('a','btn',model.coverageReview?L('Review queue →','复核交接队列 →'):L('Check whole-order coverage →','查看整单齐套试算 →'));
      coverage.href='#/rescue?view=coverage';body.append(coverage);
      // 数据范围变化时将新纳入的域作为基线，不能把首次加载误判为新增或解除。
      const prior=s.baseline?.filter(x=>x.tab!=='sales'||sales);
      if(prior&&sales&&!s.hadSales)prior.push(...items.filter(x=>x.tab==='sales'));
      const d=D.delta(prior,items);
      if(!s.hadSales)d.kept=d.kept.filter(id=>!items.some(x=>x.id===id&&x.tab==='sales'));
      const simple=arr=>list(arr.slice(0,3))+(arr.length>3?' +'+(arr.length-3):'');
      sheet.append(h('h2','',L('Shift report','班次交接单')+' · '+time(s.now)+' UTC'),
        note('BR14 / '+p.version.slice(0,16)+' · '+(sales?'SCO '+sales.day:L('Rehearsal only','仅演练数据'))),
        note(s.baseline?L('New / resolved / persistent   ','新增 / 解除 / 持续   ')+[d.added.length,d.closed.length,d.kept.length].join(' / ')+
          L(' · New ',' · 新增 ')+simple(d.added)+L(' · Closed ',' · 解除 ')+simple(d.closed):L('Baseline · no previous shift','首班基线，暂无上一班快照')));
      if(s.priorNote) sheet.append(note(L('Previous note · ','上一班备注 · ')+s.priorNote));
      const action={clock:L('Verify shortage','核实缺口'),supplier:L('Escalate','升级跟进'),compare:L('Check link','核查分配'),risk:L('Inspect lot','复核批次'),sales:L('Review shipment','核对发运')};
      const open=item=>{if(item.tab==='sales'){s.query=item.id;s.filter='all';s.page=0} s.tab=item.tab;render()};
      const extra=h('details','',h('summary','',L('Other tasks · ','其他待办 · ')+Math.max(0,items.length-5)));
      d.active.forEach((item,i)=>{
        const card=bar(h('strong','',(i+1)+' · '+item.id),h('span','',(item.end===Infinity?'—':time(item.end))+' / '+item.owner),
          btn('task'+i,action[item.tab],()=>open(item)),note(item.evidence));
        (i<5?sheet:extra).append(card);
      });
      const memo=h('textarea');memo.id='shift-note';memo.value=s.note;memo.maxLength=200;
      const printed=h('p','dd-printed',s.note);
      memo.oninput=()=>{s.note=memo.value;printed.textContent=s.note};
      sheet.append(printed);
      body.append(sheet);
      if(d.active.length>5) body.append(extra);
      body.append(field(L('Shift note · 200 characters','交班备注 · 200 字'),memo),
        bar(btn('baseline',L('Capture baseline','留存本班基线'),()=>{
          s.baseline=structuredClone(items);s.frozen=review();s.hadSales=!!sales;s.priorNote=s.note;render();
        }),btn('print',L('Print top five · A4','打印前五项 · A4'),()=>window.print()),
        btn('shift-save',L('Export shift','导出交班单'),()=>download('BR16-shift',{format:'BR16',hadSales:!!sales,note:s.note,previous:s.frozen,review:review(),delta:d,events:s.events}))));
      // 只提取上班快照的标识和备注，绝不以文件内容覆盖当前事件或库存。
      const file=h('input');file.type='file';file.id='import-shift';file.accept='.json,application/json';
      file.onchange=async()=>{
        try{
          const f=file.files[0];
          if(!f||f.size>2000000)throw Error();
          const old=JSON.parse(await f.text());
          if(old.format!=='BR16'||old.review.impact.purchaseLineId!==impact.purchaseLineId||
            !Array.isArray(old.delta.active)||old.delta.active.some(x=>typeof x.id!=='string'||typeof x.tab!=='string')||
            typeof old.note!=='string'||old.note.length>200)throw Error();
          if(old.hadSales&&!sales){
            const response=await window.readSample('./sales.json');
            if(!response.ok)throw Error();
            sales=await response.json();
          }
          s.baseline=old.delta.active.map(x=>({id:x.id,tab:x.tab}));
          s.hadSales=!!old.hadSales;s.frozen=old.review;s.priorNote=old.note;render();
        }catch{body.append(warn())}
      };
      body.append(field(L('Import previous shift (JSON)','导入上一班交接单（JSON）'),file));
      if(s.frozen) body.append(btn('prior',L('Previous evidence ↓','上班凭据 ↓'),()=>download('BR16-previous',s.frozen)));
      if(!sales) body.append(btn('include-sales',L('Load official sales audit','加载官方销售对账'),()=>{s.tab='sales';render()}));
    }

    // 语言模型只选择意图，答案中的数值和凭据始终来自当前计算，模型不可用时仍提供规则查询。
    function ai(){
      const v=analysis(),b=balance(),unknown=L('No verified evidence.','缺少可核实的证据。');
      const choices={
        covered:['Which orders are covered?','哪些订单可以保住？',recommended?list(covered(recommended)):reason(),p.version],
        lost:['Which orders lose coverage?','哪些订单失去覆盖？',list(groups().loss),review().direction.map(fmt).join(' → ')],
        why:['Why this plan?','为什么推荐？',reason(),p.version],
        fee:['Freight cost?','运费多少？',recommended?'CNY '+recommended.freightCNY:reason(),p.version],
        need:['Minimum units?','最少补货量？',v.possible?v.need:unknown,impact.purchaseLineId],
        deadline:['Latest usable time?','最晚齐料时间？',v.possible?time(v.until)+' UTC':unknown,impact.clockUTC],
        call:['When to call?','何时催单？',v.call!=null?time(v.call)+' UTC':unknown,impact.clockUTC],
        received:['Received units?','已收多少？',b.received,impact.purchaseLineId],
        gap:['Early shortfall?','提前批还欠多少？',b.reply?.kind==='reply'?b.open:unknown,b.reply?.id||impact.purchaseLineId],
        unknown:['Who signed for delivery?','谁已签收？',unknown,'—']
      };
      const query=input('ask',s.question||'','search');query.maxLength=160;
      const reply=h('div');reply.id='reply';
      function answer(id){
        const [en,zh,value,source]=choices[id];
        reply.replaceChildren(h('h2','',L(en,zh)),h('strong','dd-good',String(value)),note(L('Evidence · ','依据 · ')+source));
        if(['need','deadline','call'].includes(id)) reply.append(note(list(s.q.target)+' · '+s.q.minimum+' / ≤ '+s.q.limit+' · CNY '+s.q.budget+' · '+time(s.q.available)));
      }
      const ask=()=>{s.question=query.value;answer(window.DeskAI?.classify(query.value)||'unknown')};
      query.onkeydown=e=>{if(e.key==='Enter')ask()};
      const chips=bar();
      for(const [id,[en,zh]] of Object.entries(choices)) chips.append(btn('intent-'+id,L(en,zh),()=>{query.value=L(en,zh);answer(id)}));
      body.append(h('h2','',L('Ask about this decision','询问当前决定')),
        note(L('Offline · read only. Strategy questions use SCO. Quantity, clock and receipt answers use the independent BR14 scenario.',
          '离线只读。方案问题取自 SCO，数量、时限和实收问题取自独立 BR14 演练。')),
        bar(field(L('Question','问题'),query),btn('answer',L('Ask','查询'),ask)),chips,reply);
    }
  };
})();
