// 销售齐套决策台。官方只读快照、补货假设与本机复核凭据各自保留来源。
(() => {
  'use strict';
  const C=window.Coverage, R=window.CoverageRisk;
  const L=(en,zh)=>window.BasketI18n.lang==='zh-CN'?zh:en;
  const label=(key,en,zh)=>[key,L(en,zh)];
  let active;
  document.addEventListener('basket-language-change',()=>active?.());

  // 业务字段只作为文本节点呈现，避免将订单或批次号解释成标记。
  function h(name,cls='',...children){
    const e=document.createElement(name);e.className=cls;e.append(...children);return e;
  }
  function id(e,key){if(key)e.id=key;return e}
  function button(key,title,action){
    const e=id(h('button','',title),key);e.type='button';e.onclick=action;return e;
  }
  function field(title,control){return h('label','cv-field',h('span','',title),control)}
  function select(key,options,value,change){
    const e=id(h('select'),key);
    for(const [k,title] of options)e.add(new Option(title,k));
    e.value=value;e.onchange=()=>change(e.value);return e;
  }
  function number(key,n,min,max,change){
    const e=id(h('input'),key);
    Object.assign(e,{type:'number',value:n,min,max,step:1,required:true});
    e.oninput=()=>change(e.validity.valid?e.valueAsNumber:null);
    return e;
  }
  const metric=(key,n)=>id(h('strong','',String(n)),key);
  const line=(...nodes)=>h('div','cv-row',...nodes);
  const note=(...nodes)=>h('p','cv-note',...nodes);
  const unit=n=>n+L(n===1?' unit':' units',' 件');
  const components=values=>Object.entries(values).map(([sku,n])=>sku+' × '+n).join('  ·  ');
  const defaults=()=>({basis:'requested',packDay:'2026-12-11',target:108,maxLoss:0,pinnedIds:[],heldIds:[],
    supplies:{},route:0,showReceipts:false,extra:0,promise:0,mode:'accepted',plan:'C',filter:'changed',search:'',expanded:new Set(),question:'',answer:null,downloaded:''});

  // 保持页面状态与业务快照同生命周期。切换语言不重放操作或重新获取订单。
  window.showCoverage=async function(root,model){
    root.classList.add('cv');root.translate=false;
    let snapshot,inbound,s=defaults(),revision=0;
    const review=model.coverageReview?window.coverageReviews(model,{h,L,button,field}):null;
    root.append(note(L('Reading sales and lot evidence…','正在读取订单和批次…')));
    try{
      const r=await window.readSample('./sales.json',{cache:'no-store'});
      if(!r.ok)throw Error('sales');
      snapshot=await r.json();
    }catch{
      root.replaceChildren(button('',L('Retry sales audit','重新读取销售对账'),()=>window.showCoverage(root,model)));return;
    }
    // 采购投影故障不阻断销售试算，同时保留明确的核对失败提示。
    try{
      const r=await window.readSample('./inbound.json',{cache:'no-store'});
      const data=await r.json();
      if(r.ok&&data.day===snapshot.day&&Array.isArray(data.rows))inbound=data;
    }catch{inbound=null}
    if(!root.isConnected)return;
    active=()=>{if(root.isConnected)draw()};
    draw();

    // 试算的到货与承诺使用同一行标识，实收到仓先抵扣在途，不增加真实库存。
    function inputs(){
      const {basis,packDay,target,maxLoss,pinnedIds,heldIds}=s;
      const query={basis,packDay,target,maxLoss,pinnedIds,heldIds};
      const {shortages}=C.buildPool(snapshot,basis,packDay,heldIds);
      const events=[];
      for(const {sku} of shortages){
        const v=shortages.length===1?s:(s.supplies[sku]??={extra:0,promise:0,mode:'accepted'});
        const tag=shortages.length===1?'1':sku;
        for(const [kind,quantity] of [['promise',v.promise],['receipt',v.extra]]){
          if(!quantity)continue;
          const row={kind,quantity,id:'SIM-'+kind+'-'+tag,source:'SIM',line:'SIM-'+tag,sku,
            lotId:'SIM-LOT-'+tag,date:packDay,expires:'2027-12-31'};
          if(kind==='receipt'){
            if(v.mode==='pending')delete row.lotId;
            if(v.mode==='late')row.date=new Date(Date.parse(packDay)+86400000).toISOString().slice(0,10);
            if(v.mode==='expired')row.expires=packDay;
            if(v.mode==='conflict')events.push({...row,quantity:quantity+1});
          }
          events.push(row);
        }
      }
      const result=R.stress(snapshot,query,events);
      const {pool,base,frontier}=result;
      const plans={A:base,B:pool.shortages.length===1?result.swap.plan:null,C:frontier.plan,H:result.onHand};
      const spec={snapshotHash:snapshot.snapshotHash,...query};
      return {result,pool,base,frontier,plans,spec,events};
    }
    // 改变业务条件时撤销旧解释，绝不自动携带另一物料的假设补货。
    function revise(changes,scope=false){
      if(!('route' in changes)&&!('showReceipts' in changes)){s.route=0;s.showReceipts=false}
      Object.assign(s,changes,{answer:null});
      if(scope){s.supplies={};s.extra=s.promise=0;s.mode='accepted';if(s.plan==='H')s.plan='C';s.expanded.clear()}
      revision++;draw();
    }
    // 生成只读凭据，保留完整 ID、订单分组与计算时的全部约束。
    function download(ctx,selected,groups){
      const {pool,plans,frontier,spec,events,result}=ctx;
      const report={format:'BR17',version:C.VERSION,source:pool.source,asOf:pool.day,...spec,
        inputsHash:result.inputsHash||frontier.inputsHash,baseline:plans.A.ids,selected,groups,plans,
        minExtra:frontier.minExtra,status:frontier.status,events:result.evidence.events,onHand:result.onHand,projected:result.projected,
        components:pool.components,lots:pool.lots,orders:pool.orders,issues:pool.issues};
      const a=h('a');a.href=URL.createObjectURL(new Blob([JSON.stringify(report,null,2)],{type:'application/json'}));
      a.download='BasketRescue-coverage-'+pool.packDay+'.json';a.click();setTimeout(()=>URL.revokeObjectURL(a.href),1500);
      s.downloaded=String(revision);draw();
    }
    function reset(){
      s=defaults();revision=0;draw();
    }

    // 统一渲染日期、可用量和行动下界。输入失效时移除上一份结论与提交入口。
    function draw(){
      const focus=root.contains(document.activeElement)?document.activeElement.id:'';
      const heading=h('div','cv-heading',h('div','',h('div','cv-kicker','CRUNCHCO   /   LOC-WARE-001   /   '+snapshot.day),
        h('h1','',L('Kit coverage','整单齐套试算'))));
      const back=h('a','',L('Decision desk ↗','决策台 ↗'));back.href='#/rescue?budget=20';
      const tools=line(back,button('cv-reset',L('Reset','重置'),reset));
      tools.prepend(button('cv-dual',L('Dec 16 · Two shortages','12 月 16 日 · 双料演练'),()=>{
        s=defaults();
        revise({packDay:'2026-12-16',target:164,supplies:{
          PART001:{extra:74,promise:0,mode:'accepted'},PART004:{extra:1,promise:0,mode:'accepted'}}});
      }));
      heading.append(tools);
      const day=id(h('input'),'cv-day');
      Object.assign(day,{type:'date',min:snapshot.day,max:'2027-01-31',value:s.packDay,required:true});
      day.onchange=()=>revise({packDay:day.value},true);
      const basis=select('cv-basis',[label('requested','Requested ship date','要求发运日'),label('promised','Committed ship date','承诺发运日')],s.basis,value=>revise({basis:value},true));
      const controls=h('div','cv-controls',field(L('Date basis','统计口径'),basis),field(L('Pack on','集中包装日期'),day),
        field(L('Target orders','目标订单数'),number('cv-target',s.target,1,9999,n=>revise({target:n}))),
        field(L('Max displaced','最多改排单数'),number('cv-swap',s.maxLoss,0,9999,n=>revise({maxLoss:n}))));
      const page=h('div','cv-page',heading,controls);
      root.replaceChildren(page);
      function restore(){if(focus)document.getElementById(focus)?.focus({preventScroll:true})}
      if(!day.validity.valid||s.target==null||s.maxLoss==null){
        page.append(note(L('Check the date and whole numbers.','请检查日期和整数范围。')));restore();return;
      }
      const ctx=inputs();
      const {pool,base,plans,frontier:f,spec,result}=ctx;
      if(s.downloaded&&s.downloaded!==String(revision))
        page.append(id(note(L('Inputs changed. Export fresh evidence.','输入已改变，旧凭据已过期，请重新导出。')),'cv-stale'));
      const open=line(metric('cv-open',pool.openOrders),L('open orders','单欠发'),'/',metric('cv-baskets',pool.openBaskets),L('baskets','篮'),
        ' · '+pool.storeCount+L(' stores',' 家门店'));
      controls.append(open);
      const selected=plans[s.plan]?s.plan:'A', plan=plans[selected], groups=RescueRules.diff(base.rows,plan.rows);
      const save=button('cv-export',L('Export evidence ↓','导出凭据 ↓'),()=>download(ctx,selected,groups));
      tools.append(save);
      const deficits=id(h('div','cv-deficits'),'cv-deficit');
      for(const c of pool.shortages){
        deficits.append(h('div','',h('strong','',c.sku+'  −'+c.gap),note(L('Demand ','需求 ')+c.demand+L('  /  Eligible ','  /  合格库存 ')+c.stock)));
      }
      if(!pool.shortages.length)deficits.append(note(L('All components available','组件齐全')));
      const hero=h('section','cv-hero');
      const msg=f.status==='multiShortage'?L('Multiple shortages · single-item estimate paused','多种组件短缺，已暂停单料反推'):
        f.status==='unverified'?L('Resolve data exceptions first','请先复核异常记录'):L('Check target and protected orders','请核对目标和必保订单');
      const headline=f.status==='ok'?h('div','cv-number',metric('cv-min',f.minExtra),h('div','',h('b','',f.sku==='PART001'?L('PART001 · Candy canes','PART001 · 拐杖糖'):f.sku||'—'),
        note(f.sku==='PART001'?L('Minimum extra packs','最低补货量（包）'):L('Minimum extra units','最低补货量（件）')))):h('h2','',msg);
      const trade=h('div','cv-trade');
      if(pool.shortages.length===1){
        for(let loss=0;loss<=3;loss++){
          const v=C.frontier(pool,base,{...spec,maxLoss:loss});
          const b=button('cv-loss-'+loss,h('span','',L('Allow ','允许改排 ')+loss+L(' displaced',' 单'),h('strong','',v.minExtra==null?'—':'+'+unit(v.minExtra))),()=>revise({maxLoss:loss,plan:'C'}));
          b.setAttribute('aria-pressed',String(loss===s.maxLoss));trade.append(b);
        }
      }
      hero.append(h('div','cv-top',headline,deficits,trade),note(L('Snapshot simulation · whole kits only. No reservations, dispatch or customer acceptance.','固定快照试算 · 整单齐套才分配，不代表已锁库、发运或签收。')));
      if(pool.shortages.length<2)page.append(hero);
      if(pool.issues.length)page.append(note(L('Unverified rows · ','异常待核实 · ')+JSON.stringify(pool.issues.slice(0,10))));
      if(s.pinnedIds.length){
        const pins=line(L('Protected','已锁定必保'));
        for(const oid of s.pinnedIds)pins.append(button('',oid.slice(0,8)+' ×',()=>revise({pinnedIds:s.pinnedIds.filter(i=>i!==oid)})));
        page.append(pins);
      }
      if(pool.shortages.length>=2){
        showDual(ctx,page,save,deficits);
        page.append(lotRisk(result));restore();return;
      }
      const cards=h('div','cv-cards');
      for(const [k,title] of [label('A','Ship date first','发运日优先'),label('B','Lowest usage first','用量少优先'),label('C','Protect the schedule','保护原排单')]){
        const p=plans[k], b=button('cv-plan-'+k,h('span','cv-tag',k),()=>{s.plan=k;s.filter=k==='A'?'all':'changed';s.expanded.clear();draw()});
        b.className='cv-plan';b.disabled=!p;b.setAttribute('aria-pressed',String(k===selected));b.append(h('b','',title));
        if(p){
          const delta=RescueRules.diff(base.rows,p.rows);
          const bar=h('span','cv-track');
          // SVG 以订单为单位，颜色和文字同时区分保留、新增、失去覆盖。
          const svg=document.createElementNS('http://www.w3.org/2000/svg','svg');
          svg.setAttribute('viewBox','0 0 '+Math.max(1,pool.openOrders)+' 1');svg.setAttribute('preserveAspectRatio','none');
          let at=0;
          for(const [key,fill] of [['both','#648ac0'],['gain','#5cf3cd'],['loss','#ff947e']]){
            const rect=document.createElementNS(svg.namespaceURI,'rect');
            rect.setAttribute('width',delta[key].length);rect.setAttribute('x',at);rect.setAttribute('height',1);rect.setAttribute('fill',fill);svg.append(rect);at+=delta[key].length;
          }
          bar.append(svg);
          b.append(h('span','cv-tally',metric('cv-'+k,p.count),L(' orders / ',' 单 / '),metric('cv-'+k+'-baskets',p.baskets),L(' baskets',' 篮')),bar,
            h('span','cv-legend',L('Kept ','保留 ')+delta.both.length,h('span','cv-plus',L('New ','新增 ')+delta.gain.length),h('span','cv-minus',L('Lost ','失去 ')+delta.loss.length)));
        }else b.append(note(L('Unavailable under these inputs','当前条件下不可用')));
        cards.append(b);
      }
      page.append(cards);
      const mid=h('div','cv-mid');
      const scenario=h('section','cv-panel',h('h2','',L('Delivery rehearsal','补货演练')));
      if(f.sku){
        scenario.append(line(field(L('Promised units','承诺数量'),number('cv-promise',s.promise,0,1000000,n=>revise({promise:n}))),
          field(L('Receipt units','模拟收货量'),number('cv-extra',s.extra,0,1000000,n=>revise({extra:n}))),
          field(L('Receipt evidence','收货凭据'),select('cv-mode',[label('accepted','Accepted','合格实收'),
            label('pending','Missing lot ID','批号待核实'),label('late','Arrives next day','次日才到'),
            label('expired','Expires on packing day','包装日到期')],s.mode,mode=>revise({mode})))));
        if(s.extra!=null&&s.promise!=null){
          const actual=button('cv-onhand',L('Inspect receipt plan','查看实收方案'),()=>{
            s.plan='H';s.filter='changed';s.search='';s.expanded.clear();draw();
            document.getElementById('cv-orders').scrollIntoView();
          });
          actual.disabled=!result.onHand;actual.setAttribute('aria-pressed',String(selected==='H'));
          scenario.append(line(L('Accepted','合格实收'),metric('cv-accepted',result.received),
            L('Unverified','待核验'),metric('cv-unverified',result.unverified),
            L('Late / expired','迟到或失效'),metric('cv-excluded',s.extra-result.received-result.unverified)),
            line(L('With receipts','按实收齐套'),metric('cv-attainable',result.onHand?.count??'—'),
            L('Outstanding','承诺余量'),metric('cv-outstanding',result.outstanding),L('If fulfilled','兑现后齐套'),metric('cv-projected',result.projected?.count??'—')),
            note(L('Still needed to reach target · ','保护条件下达标仍需补 ')+unit(result.remaining)),actual);
        }else {save.disabled=true;scenario.append(note(L('Enter non-negative integers.','请填写非负整数。')))}
        const receipt=ctx.events.find(e=>e.kind==='receipt');
        if(receipt)scenario.append(note([receipt.lotId||'—',L('Arrival ','到仓 ')+receipt.date,L('Expiry ','效期至 ')+receipt.expires].join(' · ')));
        scenario.append(note(L('Promises count only in the projection. C assumes the minimum arrives. The receipt plan uses accepted quantities only.',
          '承诺只计入预计数量。C 假设最低补货量已到，实收方案只计合格数量。')));
      }else scenario.append(note(msg));
      if(f.sku)scenario.append(transit(f.sku));
      if(save.disabled){page.append(scenario);restore();return}
      mid.append(scenario,questions(ctx));page.append(mid);
      page.append(lotRisk(result),orderRows(ctx,plan,groups,selected));
      if(review)page.append(review(spec,f.minExtra));
      const footer=note(L('Data source · ','数据来源 · ')+pool.source+' · v'+C.VERSION+' · '+result.inputsHash);
      page.append(footer);
      restore();
    }

    // 展示采购原始行。只按快照日判断逾期，未来日期不构成验收凭据。
    function transit(sku){
      const rows=inbound?.rows.filter(r=>r.sku===sku);
      if(!rows||!['PART001','PART004'].includes(sku))return note(L('Transit data unavailable. Check separately.','无对应在途数据，请另行核实。'));
      const overdue=r=>r.eta&&r.eta<snapshot.day;
      const box=h('details','duo-inbound',h('summary','',
        L('In transit · ','在途 ')+rows.length+L(' lines / overdue ',' 行 / 已过 ETA ')+rows.filter(overdue).length));
      box.append(note(L('Delivery date missing. Check lot, quantity, expiry, inventory and assignment. Credited to stock · 0.',
        '交付日期为空，请核实批号、合格数量、效期、库存记录和归属。抵扣库存 0。')));
      for(const row of rows){
        box.append(h('p',overdue(row)?'duo-warning':'duo-note',
          h('strong','',row.supplier+' · '+row.qty+measure(sku)+' · ETA '+(row.eta||L('unknown','待核'))+
          (overdue(row)?L(' · overdue',' · 已过期未核'):'')),h('br'),
          L('PO / line ','采购单 / 行 ')+row.po+' / '+row.line,h('br'),
          L('Shipped ','发运 ')+row.shipDate+' · '+row.shipment+' / '+row.id));
      }
      return box;
    }

    // 两种单位分别显示；其余动态出现的瓶颈沿用 EACH。
    function measure(sku,zh=BasketI18n.lang==='zh-CN',n){
      return sku==='PART001'?(zh?' 包':n===1?' pack':' packs'):(zh?' 件':n===1?' unit':' units');
    }

    // 双料只读区。单料工单和单料反推均不挂载，旧解释随每次业务变更失效。
    function showDual(ctx,page,save,deficits){
      const {result,pool,base,spec}=ctx,{dual:d,evidence}=result;
      const panel=h('section','duo cv-panel');
      const row=h('div','cv-heading',h('h2','duo-title',L('Two-part coverage · read only','双料齐套 · 只读试算')),
        line(L('Baseline ','基线 '),metric('cv-A',base.count),' / '+pool.openOrders+L(' orders',' 单')));
      panel.append(row,deficits);page.append(panel);
      const fallback={
        displacement:L('Set Max displaced to 0 to compare pairs.','将最多改排单数设为 0 后可比较路线。'),
        budget:L('Calculation limit reached. Shorten the date range.','计算超出预算，请缩短日期范围。'),
        constraints:L('Check target or protected orders outside this date range.','请检查目标数或超出日期范围的必保订单。'),
        unverified:L('Resolve inconsistent evidence first.','请先复核数据或批次异常。'),
        components:L('Three or more shortages. Only the baseline is verified.','三种及以上物料短缺，只展示可复核的基线。')
      };
      save.disabled=true;
      if(!d||d.status!=='ok'){
        if(!d)row.firstChild.textContent=L('Multiple shortages · read only','多料短缺 · 只读');
        panel.append(h('p','duo-warning',fallback[d?.status||'components']));
        page.append(orderRows(ctx,base,RescueRules.diff(base.rows,base.rows),'A'));return;
      }
      const skus=pool.shortages.map(c=>c.sku);
      const pair=(q,zh=BasketI18n.lang==='zh-CN')=>skus.map(k=>q[k]+measure(k,zh,q[k])).join(' + ');
      const grid=h('div','duo-grid');
      let valid=true;
      for(const sku of skus){
        const v=s.supplies[sku],c=evidence.components.find(r=>r.sku===sku);
        const edit=(k,value)=>revise({supplies:{...s.supplies,[sku]:{...v,[k]:value}}});
        const name=sku==='PART001'?L('Candy canes','拐杖糖'):sku==='PART004'?L('Gingerbread','姜饼'):'';
        const tile=h('article','duo-tile',h('h3','',sku+' · '+name+' · '+measure(sku).trim()),
          h('div','duo-fields',field(L('Promised','承诺数量'),number('duo-p-'+sku,v.promise,0,1000000,n=>edit('promise',n))),
            field(L('Simulated receipt','模拟收货'),number('duo-r-'+sku,v.extra,0,1000000,n=>edit('extra',n))),
            field(L('Evidence','收货凭据'),select('duo-m-'+sku,[label('accepted','Accepted','合格实收'),
              label('pending','No lot ID','批号待核'),label('late','Late','迟到'),label('expired','Expired','效期不足'),
              label('conflict','Conflicting','凭据冲突')],v.mode,m=>edit('mode',m)))));
        if(v.promise==null||v.extra==null)valid=false;
        const status={received:L('Accepted','合格'),late:L('Late','迟到'),expired:L('Expired','失效'),
          conflict:L('Conflict','冲突'),unverified:L('Unverified','待核')};
        const rec=evidence.events.find(e=>e.sku===sku&&e.kind==='receipt');
        tile.append(note(L('Accepted ','合格实收 ')+c.received+L(' · Outstanding ',' · 承诺余量 ')+c.outstanding+
          L(' · Held ',' · 隔离 ')+c.held+(rec&&rec.status!=='received'?' · '+status[rec.status]+' '+v.extra:'')),transit(sku));
        grid.append(tile);
      }
      panel.append(grid);
      if(!valid){panel.append(h('p','duo-warning',L('Enter non-negative integers.','请填写非负整数。')));return}
      const current=d.routes[s.route]||d.routes[0],idx=d.routes.indexOf(current);
      const plan=s.showReceipts&&d.onHand?d.onHand:current.plan;
      const selected=plan===d.onHand?'H':'R'+(idx+1);
      const groups=RescueRules.diff(base.rows,plan.rows);
      const hash=[result.inputsHash,selected,idx,inbound?.manifest||'-'].join('.');
      const summary=line(L('With receipts','按实收齐套'),metric('cv-attainable',d.onHand?.count??'—'),
        L('If promises arrive','承诺兑现后'),metric('cv-projected',d.projected?.count??'—'),
        L('Target ','目标 ')+spec.target);
      summary.setAttribute('role','status');
      const inspect=button('cv-onhand',L('Inspect receipts','查看实收名单'),()=>choose(idx,true));
      inspect.disabled=!d.onHand;inspect.setAttribute('aria-pressed',String(selected==='H'));
      summary.append(inspect);panel.append(summary);
      if(!d.onHand)panel.append(h('p','duo-warning',L('Protected orders alone still need ','仅保住必保单和原排单仍需 ')+pair(d.missing)));
      const routes=h('div','duo-routes');
      // 只换显示名单，绝不覆写实收或承诺。
      function choose(i,actual=false){
        revise({route:i,showReceipts:actual,filter:'changed',search:'',expanded:new Set()});
      }
      d.routes.forEach((r,i)=>{
        const b=button('duo-route-'+i,h('strong','', 'R'+(i+1)+' · '+pair(r.extra)),()=>choose(i));
        b.className='duo-route';b.setAttribute('aria-pressed',String(selected==='R'+(i+1)));
        b.append(h('small','',L('Still needed ','实收后再补 ')+pair(r.remaining)),
          h('small','',r.plan.count+L(' orders · ',' 单 · ')+r.plan.baskets+L(' baskets',' 篮')));
        routes.append(b);
      });
      panel.append(routes,note(L('Routes show minimum pairs above snapshot stock. No interim packing, new shipments or reservations. ETA adds zero stock.',
        '路线标注相对快照的补量，分别扣除合格实收后显示还需补多少。期间不提前包装或新增发运，试算不锁库。在途抵扣为零。')));
      const byId=new Map(pool.orders.map(o=>[o.id,o]));
      const waiting=p=>p.rows.filter(r=>!r.fulfilled).map(r=>byId.get(r.orderId));
      const describe=(o,zh)=>[o.store,o.id.slice(0,8),o.date,o.baskets+(zh?' 篮':' baskets'),
        (spec.pinnedIds.includes(o.id)||base.ids.includes(o.id))?(zh?'必保':'protected'):(zh?'未锁':'unlocked')].join(' · ');
      const info=id(h('div','duo-impact'),'duo-impact');
      info.setAttribute('aria-live','polite');
      info.append(h('strong','',selected+' · '+plan.count+L(' orders / ',' 单 / ')+plan.baskets+L(' baskets · Waiting ',' 篮 · 暂缓 ')+waiting(plan).length));
      for(const o of waiting(plan).slice(0,3))info.append(note(describe(o,BasketI18n.lang==='zh-CN')+' · '+pair(Object.fromEntries(skus.map(k=>[k,o.needs[k]||0])))));
      if(waiting(plan).length>3)info.append(button('duo-wait',L('See all waiting orders','查看全部暂缓单'),()=>{
        s.filter='neither';s.search='';draw();document.getElementById('cv-orders').scrollIntoView();
      }));
      // 同量的替代名单由锁单选择，重新走完整求解和批次验证。
      if(selected!=='H'&&current.alternatives?.length>1){
        const alt=h('details','',h('summary','',L('Other orders that could wait · protect one','同量可暂缓订单 · 可锁定必保')));
        for(const oid of current.alternatives){
          alt.append(line(describe(byId.get(oid),BasketI18n.lang==='zh-CN'),button('pin-'+oid,L('Protect','设为必保'),()=>revise({pinnedIds:[...s.pinnedIds,oid]}))));
        }
        info.append(alt);
      }
      panel.append(info);
      // 中英文均从当前批次回放生成，问答只解释输入，绝不执行操作。
      function brief(zh){
        const t=(en,cn)=>zh?cn:en;
        const lines=[pool.packDay+' · '+t('Snapshot ','快照 ')+pool.day+' · '+t('baseline ','基线 ')+base.count+
          t(' / target ',' / 目标 ')+spec.target+' · '+t('Viewing ','当前 ')+selected,
          skus.join(' / ')+' · '+t('accepted ','实收 ')+pair(d.received,zh)+t(' → orders ',' → 齐套 ')+(d.onHand?.count??'—')+
          t(' · projected ',' · 预计 ')+(d.projected?.count??'—')];
        if(!d.onHand)lines.push(t('Protected orders still need ','必保仍需 ')+pair(d.missing,zh));
        for(const [i,r] of d.routes.entries()){
          const deferred=waiting(r.plan);
          lines.push('R'+(i+1)+' · '+pair(r.extra,zh)+t(' · still needed ',' · 还需 ')+pair(r.remaining,zh)+
            ' → '+r.plan.count+t(' orders / ',' 单 / ')+r.plan.baskets+t(' baskets',' 篮')+
            (deferred.length?t(' · Wait ',' · 暂缓 ')+deferred.slice(0,3).map(o=>describe(o,zh)).join(' / ')+
              (deferred.length>3?t(' and ',' 等 ')+deferred.length+t(' total',' 单'):''):''));
        }
        const overdue=inbound?.rows.filter(r=>skus.includes(r.sku)&&r.eta&&r.eta<pool.day).length;
        lines.push(t('Overdue lines to verify ','逾期待核 ')+(overdue??'—')+t(' · Transit credit 0. No stock reservation.',' · 在途抵扣 0。未锁库。'));
        return lines.join('\n');
      }
      const answer=id(h('div',''),'cv-answer');
      const ask=id(h('input'),'cv-question');
      ask.type='search';ask.value=s.question;ask.maxLength=160;
      // 用两份暂缓名单的实际配方说明差异，不能从物料名推断替换比。
      function explain(){
        const q=ask.value.trim();
        s.question=q;s.answer={inputsHash:hash};
        if(/下单|提交|采购执行|锁库|发运操作|submit|place an order|reserve|dispatch/i.test(q)){
          answer.replaceChildren(note(L('Read only. No operation performed.','只读试算，未执行任何操作。')));return;
        }
        if(q&&!/why|ginger|candy|order|receipt|route|target|eta|姜饼|糖|补|订单|路线|实收|在途|为什么/i.test(q)){
          answer.replaceChildren(note(L('Ask about supply or the current routes.','可询问当前路线或补货量。')));return;
        }
        const text=[];
        if(skus[0]==='PART001'&&skus[1]==='PART004'){
          const noGinger=d.routes.find(r=>!r.extra.PART004);
          if(noGinger)text.push(L('Without new gingerbread, '+noGinger.extra.PART001+' packs of candy canes cover at least '+spec.target+' orders.',
            '姜饼未到时，新增 '+noGinger.extra.PART001+' 包拐杖糖就能配齐至少 '+spec.target+' 单。'));
          else text.push(L('All routes require additional gingerbread.','当前目标的所有路线均需新增姜饼。'));
        }
        text.push(L('The order mix changes. The recipe stays fixed.','补料差异来自暂缓不同的整单，配方保持不变。'));
        for(const [i,r] of d.routes.entries()){
          const orders=waiting(r.plan);
          if(orders.length===1){
            const o=orders[0],use=Object.fromEntries(skus.map(k=>[k,o.needs[k]||0]));
            text.push('R'+(i+1)+L(' defers ',' 暂缓 ')+o.id.slice(0,8)+L(' and frees ','，省下 ')+pair(use)+L('.','。'));
          }
        }
        answer.replaceChildren(note(text.join(' ')),h('p','duo-brief',brief(BasketI18n.lang==='zh-CN')));
      }
      ask.oninput=()=>{s.question=ask.value;s.answer=null;answer.replaceChildren()};
      ask.onkeydown=e=>{if(e.key==='Enter')explain()};
      if(s.answer?.inputsHash===hash)explain();
      panel.append(line(field(L('Offline question','离线问答'),ask),button('cv-ask',L('Explain routes','解释路线'),explain)),answer);
      // 导出时保持实收、承诺和预估路线各自的批次与订单证据。
      function exportDual(json){
        const handover={en:brief(false),'zh-CN':brief(true)};
        const report={format:'BR18',version:'1.8.0',readOnly:true,source:pool.source,asOf:pool.day,...spec,
          inputsHash:hash,baseline:base.ids,selected,groups,dual:d,evidence,inbound:inbound||null,
          lots:pool.lots,orders:pool.orders,handover};
        const data=json?JSON.stringify(report):[handover['zh-CN'],handover.en,hash].join('\n\n');
        const a=h('a');a.href=URL.createObjectURL(new Blob([data],{type:json?'application/json':'text/plain;charset=utf-8'}));
        a.download='BasketRescue-BR18-'+pool.packDay+(json?'.json':'.txt');a.click();
        setTimeout(()=>URL.revokeObjectURL(a.href),1500);s.downloaded=String(revision);draw();
      }
      save.disabled=false;save.textContent=L('Export review ↓','导出复核清单 ↓');save.onclick=()=>exportDual(true);
      panel.append(button('duo-handover',L('Handover · 中文 / English ↓','双语交班摘要 ↓'),()=>exportDual(false)));
      page.append(orderRows(ctx,plan,groups,selected));
    }

    // 仅在明确隔离批次时扣减可用量。等待日期会改变需求池和合格批次。
    function lotRisk({pool,evidence}){
      const panel=h('section','cv-panel');
      const rows=pool.lots.filter(l=>l.eligible&&l.qty>0).sort((a,b)=>a.sku.localeCompare(b.sku));
      const choices=[label('','Select lot to hold…','选择模拟隔离批次…'),...rows.map(l=>[l.id,l.sku+' · '+l.id.slice(0,8)+' · '+l.qty])];
      const selectLot=select('cv-hold',choices,'',lot=>{if(lot)revise({heldIds:[...s.heldIds,lot]},true)});
      panel.append(line(h('h2','',L('Lot inspection','批次复检')),field(L('Simulated hold','模拟隔离'),selectLot),
        button('',L('Wait until Monday','等到周一'),()=>revise({packDay:'2026-12-14'},true))));
      panel.append(note(L('An outdoor alert prompts an inspection only. Waiting assumes no interim packing, shipments or new supply.',
        '室外告警只提示巡检。等待试算假设期间不包装、不发运、不补货。')));
      if(s.heldIds.length)panel.append(id(line(s.heldIds.join(' · '),button('cv-release',L('Release after inspection','模拟复检放行'),()=>revise({heldIds:[]},true))),'cv-held'));
      const detail=h('details','',h('summary','',L('Demand, expiry and held stock by component','逐组件查看新增需求、效期淘汰和隔离量')));
      for(const c of evidence.components){
        const group=h('details','',h('summary','',c.sku+' · '+L('Demand ','需求 ')+c.demand+' (+'+c.addedDemand+') · '+
          L('Eligible ','合格 ')+c.stock+L(' · Aged out ',' · 效期淘汰 ')+c.expired+L(' · Hold ',' · 隔离 ')+c.held));
        for(const l of pool.lots.filter(l=>l.sku===c.sku)){
          const status=l.held?L('Held','隔离'):l.eligible&&l.qty?L('Eligible','合格'):L('Excluded','排除');
          group.append(id(note([l.id,l.warehouse,l.expires,'× '+l.qty,status].join(' · ')),'lot-'+l.id));
        }
        detail.append(group);
      }
      detail.id='cv-lots';panel.append(detail);return panel;
    }

    // 解释只读取当前版本的证据。点击引用可打开对应的逐单清单或批次核对。
    function questions({result}){
      const panel=h('section','cv-panel',h('h2','',L('Ask about the plan','询问当前方案')));
      const q=id(h('input'),'cv-question');q.type='search';q.value=s.question;q.maxLength=160;
      const out=id(h('div'),'cv-answer');
      const reply=(intent)=>{
        s.question=q.value;s.intent=intent;
        s.answer=intent?R.answer(intent,result,BasketI18n.lang):R.explainCoverage(q.value,result,BasketI18n.lang);
        out.replaceChildren(note(s.answer.text));
        // 每个引用精确跳至该凭据，问题中的订单不会被当前筛选遮蔽。
        for(const ref of s.answer.refs.slice(0,8)){
          out.append(button('',(ref.kind==='lot'?L('Lot ','批次 '):L('Order ','订单 '))+ref.id.slice(0,8)+' ↓',()=>{
            if(ref.kind==='order'){
              s.filter='all';s.search=ref.id;s.expanded.add(ref.id);
              s.plan={swap:'B',why:'C',partial:'H'}[s.answer.intent]||s.plan;
              draw();document.getElementById('cv-orders').scrollIntoView();
            }else{
              const lot=document.getElementById('lot-'+ref.id);
              if(lot){document.getElementById('cv-lots').open=true;lot.closest('details').open=true;lot.scrollIntoView({block:'center'})}
            }
          }));
        }
      };
      if(s.answer?.inputsHash===result.inputsHash)reply(s.intent);
      q.oninput=()=>{s.question=q.value;s.answer=null;out.replaceChildren()};
      q.onkeydown=e=>{if(e.key==='Enter')reply()};
      const chips=line();
      for(const [key,text] of [label('why','Why this quantity?','为什么要补这些？'),label('partial','Partial receipt','部分实收'),label('swap','Who loses?','改排影响谁？'),label('wait','Wait until Monday?','等到周一？')]){
        chips.append(button('cv-ask-'+key,text,()=>reply(key)));
      }
      panel.append(chips,line(field(L('Offline question','离线问答'),q),button('cv-ask',L('Ask','查询'),()=>reply())),out);
      return panel;
    }

    // 逐单显示新增与失去，两张单即便属于同一门店也不能相抵。
    function orderRows({pool,base},plan,groups,selected){
      const panel=id(h('section','cv-panel'),'cv-orders');
      const search=id(h('input'),'cv-search');search.type='search';search.value=s.search;
      const filters=[label('changed','Changes','变动'),label('all','All','全部'),label('gain','New','新增'),label('loss','Displaced','失去覆盖'),label('both','Kept','保留'),label('neither','Waiting','均未齐套')];
      const type=select('cv-filter',filters,s.filter,v=>{s.filter=v;list()});
      const rows=h('div');
      panel.append(line(h('h2','',L('Order changes','逐单差异')+'   A → '+(selected==='H'?L('Accepted receipts','合格实收'):selected)),
        h('span','cv-plus',L('New ','新增 '),metric('cv-gain',groups.gain.length)),h('span','cv-minus',L('Lost ','失去 '),metric('cv-loss',groups.loss.length)),
        field(L('Show','筛选'),type),field(L('Store / order / SKU','门店 / 订单 / 物料'),search)),rows);
      const labels=Object.fromEntries(filters),types=new Map(),matches=new Map(plan.rows.map(r=>[r.orderId,r]));
      const baseline=new Map(base.rows.map(r=>[r.orderId,r]));
      for(const [k,ids] of Object.entries(groups))for(const oid of ids)types.set(oid,k);
      const lots=new Map(pool.lots.map(l=>[l.id,l]));
      function list(){
        rows.replaceChildren();
        for(const order of pool.orders){
          const {id:oid,store,lines,needs}=order,delta=types.get(oid),r=matches.get(oid);
          if(s.filter==='changed'?!['gain','loss'].includes(delta):s.filter!=='all'&&s.filter!==delta)continue;
          if(![oid,store,...Object.keys(needs),...lines.map(l=>l.sku)].join(' ').toLowerCase().includes(s.search.toLowerCase().trim()))continue;
          const box=h('details','cv-order',h('summary','',h('b','',labels[delta]),h('strong','',store),h('code','',oid.slice(0,8)),
            order.date+' · '+order.baskets+L(' baskets',' 篮')));
          box.dataset.order=oid;box.dataset.delta=delta;
          // 明细惰性展开，避免一次生成数千个批次节点。
          function expand(){
            if(box.children.length>1)return;
            const pin=h('input');pin.type='checkbox';pin.checked=s.pinnedIds.includes(oid);
            pin.onchange=()=>revise({pinnedIds:pin.checked?[...s.pinnedIds,oid]:s.pinnedIds.filter(i=>i!==oid)});
            box.append(line(h('label','',pin,L(' Protect this order',' 锁定为必保单')),h('code','',oid)),note(components(needs)));
            for(const l of lines)box.append(note(l.id+' · '+l.sku+' · '+L('Ordered / sent / open ','订购 / 已发 / 欠发 ')+[l.demand,l.sent,l.open].join(' / ')));
            for(const [name,row] of (selected==='A'?[[selected,r]]:[['A',baseline.get(oid)],[selected,r]])){
              box.append(h('b','',(name==='H'?L('Accepted receipts','合格实收'):name)+' · '+(row.fulfilled?L('Pick list','拣货依据'):L('Short components','缺料'))));
              for(const g of row.gaps)box.append(note(g.sku+' −'+g.gap));
              for(const p of row.picks)box.append(note([p.sku,'× '+p.qty,p.lotId,lots.get(p.lotId)?.expires||L('Simulated supply','模拟补货')].join(' · ')));
            }
          }
          if(s.expanded.has(oid)){box.open=true;expand()}
          box.ontoggle=()=>{if(!box.isConnected)return;if(box.open){s.expanded.add(oid);expand()}else s.expanded.delete(oid)};
          rows.append(box);
        }
        if(!rows.children.length)rows.append(note(L('No matching changes. Choose All to inspect the order list.','没有符合条件的变动，选择“全部”查看订单。')));
      }
      search.oninput=()=>{s.search=search.value;list()};list();return panel;
    }
  };
})();
