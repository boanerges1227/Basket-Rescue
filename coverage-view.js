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
    extra:0,promise:0,mode:'accepted',plan:'C',filter:'changed',search:'',expanded:new Set(),question:'',answer:null,downloaded:''});

  // 保持页面状态与业务快照同生命周期。切换语言不重放操作或重新获取订单。
  window.showCoverage=async function(root,model){
    root.classList.add('cv');root.translate=false;
    let snapshot,s=defaults(),revision=0;
    const review=model.coverageReview?window.coverageReviews(model,{h,L,button,field}):null;
    root.append(note(L('Reading sales and lot evidence…','正在读取订单和批次…')));
    try{
      const r=await window.readSample('./sales.json',{cache:'no-store'});
      if(!r.ok)throw Error('sales');
      snapshot=await r.json();
    }catch{
      root.replaceChildren(button('',L('Retry sales audit','重新读取销售对账'),()=>window.showCoverage(root,model)));return;
    }
    if(!root.isConnected)return;
    active=()=>{if(root.isConnected)draw()};
    draw();

    // 试算的到货与承诺使用同一行标识，实收到仓先抵扣在途，不增加真实库存。
    function inputs(){
      const {basis,packDay,target,maxLoss,pinnedIds,heldIds}=s;
      const query={basis,packDay,target,maxLoss,pinnedIds,heldIds};
      const sku=C.buildPool(snapshot,basis,packDay,heldIds).shortages[0]?.sku;
      const events=[];
      if(sku)for(const [kind,quantity] of [['promise',s.promise],['receipt',s.extra]]){
        if(quantity)events.push({kind,quantity,id:'SIM-'+kind,source:'SIM',line:'SIM-1',sku,
          lotId:'SIM-LOT-1',date:packDay,expires:'2027-12-31'});
        // 只有实收受收货单据状态影响。到货晚、效期不足均冲减原承诺。
        if(kind==='receipt'&&quantity){
          const receipt=events.at(-1);
          if(s.mode==='pending')delete receipt.lotId;
          if(s.mode==='late')receipt.date=new Date(Date.parse(packDay)+86400000).toISOString().slice(0,10);
          if(s.mode==='expired')receipt.expires=packDay;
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
      Object.assign(s,changes,{answer:null});
      if(scope){s.extra=s.promise=0;s.mode='accepted';if(s.plan==='H')s.plan='C';s.expanded.clear()}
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
      page.append(hero);
      if(pool.issues.length)page.append(note(L('Unverified rows · ','异常待核实 · ')+JSON.stringify(pool.issues.slice(0,10))));
      if(s.pinnedIds.length){
        const pins=line(L('Protected','已锁定必保'));
        for(const oid of s.pinnedIds)pins.append(button('',oid.slice(0,8)+' ×',()=>revise({pinnedIds:s.pinnedIds.filter(i=>i!==oid)})));
        page.append(pins);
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
      if(save.disabled){page.append(scenario);restore();return}
      mid.append(scenario,questions(ctx));page.append(mid);
      page.append(lotRisk(result),orderRows(ctx,plan,groups,selected));
      if(review)page.append(review(spec,f.minExtra));
      const footer=note(L('Data source · ','数据来源 · ')+pool.source+' · v'+C.VERSION+' · '+result.inputsHash);
      page.append(footer);
      restore();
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
            box.append(line(h('label','',pin,L(' Protect in C',' 方案 C 必保')),h('code','',oid)),note(components(needs)));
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
