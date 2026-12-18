// 复核区仅在本地授权会话中挂载，候选方案与原生 Issue 用独立的凭据编号关联。
(() => {
  'use strict';
  window.coverageReviews=function(model,ui){
    const {h,L,button,field}=ui;
    const host=h('section','cv-panel cv-review'), listing=h('div'), notice=h('p','cv-message');
    let tasks=[],busy=false,pending=null,current=null,seq=0;
    let drafts=new Map();
    const actors=()=>L('Operator','操作员')+' · '+model.operatorActor+(model.coverageSupervisor?L(' / Supervisor',' / 主管'):'');
    // 保留当前请求 ID。若响应丢失，重试时重放相同的载荷。
    async function send(command){
      if(busy)return;
      const retry=Boolean(pending);
      busy=true; pending=command;
      notice.replaceChildren(L('Verifying in SCO…','正在 SCO 中核对…'));
      try{
        const response=await window.readSample('./coverage-review',{method:'POST',headers:{'Content-Type':'application/json','X-Basket-Rescue':'dispatch'},body:JSON.stringify(command)});
        const value=await response.json();
        if(response.status>=500)throw Error();
        pending=null;
        if(!response.ok) {
          const reasons={
            owner:L('Check the assigned owner.','请核对负责人。'),duplicate:L('Duplicate receipt or lot.','凭据或批次重复。'),
            expiry:L('The lot needs more than 21 days left.','批次剩余效期必须超过 21 天。'),
            stale:L('Another operator updated this task. Refresh and review.','任务已被更新，请刷新复核。'),
            snapshot:L('Snapshot changed. Reopen the plan.','快照已变化，请重新打开方案。'),
            confirmation:L('Supervisor approval and verified receipts are required.','需要合格收货凭据和主管确认。')
          };
          notice.textContent=reasons[value.error]||L('Check your inputs and refresh the queue.','请核对输入并刷新队列。');
          return;
        }
        seq++;
        // 幂等重放返回首次回执，刷新列表以免覆盖另一班刚刚完成的操作。
        if(retry){busy=false;await load();return}
        tasks=[value,...tasks.filter(t=>t.issueId!==value.issueId)];
        notice.textContent=L('Saved in SCO · ','已保存到 SCO · ')+value.issueId;
        draw();
      }catch{
        notice.replaceChildren(L('Response unavailable. ','响应未收到。'),button('',L('Retry same request','重试同一请求'),()=>send(command)));
      }finally{busy=false}
    }
    // 新操作必须绑定当前版本。网络结果不明时先解决前次请求。
    function submit(kind,item,values={}){
      if(pending||busy)return;
      const request={kind,requestId:crypto.randomUUID(),expectedRevision:item?.revision||0,
        snapshotHash:item?.spec.snapshotHash||current.spec.snapshotHash,...values};
      if(item)request.issueId=item.issueId;
      send(request);
    }
    async function load(){
      if(busy||pending)return;
      const token=++seq;
      notice.textContent=L('Reading handover…','正在读取交班记录…');
      try{
        const r=await window.readSample('./coverage-review',{cache:'no-store'});
        if(!r.ok)throw Error();
        const result=await r.json();
        if(token!==seq)return;
        tasks=result.tasks;notice.textContent='';draw();
      }catch{if(token===seq)notice.textContent=L('Unable to read the review queue.','复核队列读取失败。')}
    }
    // 交接和收货均需负责人操作，关闭按钮只提供给主管。
    function draw(){
      const names={open:L('Unclaimed','待认领'),active:L('Following up','跟进中'),review:L('Ready for review','待复核'),closed:L('Closed','已结案')};
      const labels={create:L('Created','建单'),claim:L('Claimed','认领'),receive:L('Received','实收'),handoff:L('Handover','交接'),close:L('Confirmed','确认结案')};
      const input=(name,type='text',value='')=>Object.assign(h('input'),{name,type,value,required:true});
      function act(kind,label,click){
        const b=button('',label,click);b.dataset.action=kind;return b;
      }
      const heading=h('div','cv-row',h('h2','',L('SCO review & handover','SCO 复核与交班')),h('small','',actors()),button('cv-refresh',L('Refresh','刷新'),load));
      const create=h('div','cv-row');
      if(current?.minExtra>0){
        const due=current.due??=input('due','datetime-local',new Date(Date.now()+3600000).toISOString().slice(0,16));
        create.append(field(L('Review by · UTC','复核期限 · UTC'),due),act('create',L('Create review','创建复核任务'),()=>{
          if(due.reportValidity()&&confirm(L('Create a rehearsal issue in local SCO?','确认在本地 SCO 中创建演练复核任务？')))
            submit('create',null,{...current.spec,due:due.value+'Z'});
        }));
      }
      // 仅在本页内复用同工单、同版本的输入框。重绘后丢弃已交接、升级或移除的旧草稿。
      const previous=drafts;
      drafts=new Map();
      listing.replaceChildren();
      host.replaceChildren(heading,h('p','',L('Rehearsal only. Receipts are separate from inventory and sales.','演练复核。收货凭据单独保存，不改变实际库存和销售单。')),create,notice,listing);
      for(const t of [...tasks].sort((a,b)=>Number(a.state==='closed')-Number(b.state==='closed')||a.due.localeCompare(b.due))){
        const badge=h('strong','',names[t.state]);badge.dataset.state=t.state;
        const link=h('a','',t.issueId);
        link.href='/api/SC/scdata/v1/issues/'+encodeURIComponent(t.issueId);link.target='_blank';link.rel='noopener';
        const card=h('section','cv-issue',h('div','cv-row',badge,link,h('span','',t.owner||'—'),h('time','',t.due)),
          h('p','',[t.spec.packDay,t.spec.basis==='requested'?L('Requested','要求日'):L('Committed','承诺日'),
            t.baseCount+' → '+t.spec.target,L('Max displaced ','最多改排 ')+t.spec.maxLoss,
            t.sku,L('Required ','需补 ')+t.need,L('Received ','实收 ')+t.received,L('Remaining ','还差 ')+t.remaining].join('  ·  ')));
        card.dataset.reviewId=t.issueId;
        if(t.state!=='closed'&&Date.parse(t.due)<Date.now())
          badge.append(h('span','cv-minus',L(' · Review overdue',' · 已过复核期限')));
        if(t.state==='open')card.append(act('claim',L('Claim','认领'),()=>submit('claim',t)));
        if(t.state==='active'&&t.owner===model.operatorActor){
          const key=t.issueId+':'+t.revision;
          const draft=previous.get(key)??{
            qty:input('qty','number'),ref:input('reference'),lot:input('lotId'),expires:input('expires','date'),to:input('to')
          };
          drafts.set(key,draft);
          const {qty,ref,lot,expires,to}=draft;
          qty.min=1;qty.max=1000000;
          card.append(h('div','cv-row',field(L('Quantity','合格数量'),qty),field(L('Receipt ID','凭据编号'),ref),
            field(L('Lot','批次'),lot),field(L('Expires','到期日'),expires),act('receive',L('Record receipt','登记实收'),()=>{
              if([qty,ref,lot,expires].every(x=>x.reportValidity()))
                submit('receive',t,{qty:Number(qty.value),reference:ref.value.trim(),lotId:lot.value.trim(),expires:expires.value});
            })),h('div','cv-row',field(L('Next owner','接手人'),to),act('handoff',L('Hand over','交接'),()=>{
              if(to.reportValidity())submit('handoff',t,{to:to.value.trim()});
            })));
        }
        if(t.state==='review'&&model.coverageSupervisor)card.append(act('close',L('Approve and close','复核结案'),()=>{
          if(confirm(L('Verify the evidence and close this issue?','确认复核凭据并关闭这条工单？')))submit('close',t);
        }));
        const history=h('details','',h('summary','',L('Evidence trail','处置记录')+' · '+t.revision));
        for(const e of t.history)history.append(h('p','',[e.at,labels[e.kind],e.actor,e.to,e.reference,e.lotId,e.qty,e.expires,e.receiptId].filter(Boolean).join(' · ')));
        history.append(h('p','',L('Protected orders','必保订单')+' · '+(t.spec.pinnedIds.join(', ')||'—')),
          h('p','',L('Held lots','隔离批次')+' · '+(t.spec.heldIds.join(', ')||'—')),h('code','',t.evidence));
        card.append(history);listing.append(card);
      }
    }
    load();
    // 截止时间只属于当前试算方案，切换语言保留编辑值，改变业务条件则重新初始化。
    return (spec,minExtra)=>{
      const key=JSON.stringify(spec);
      current={spec,minExtra,key,due:current?.key===key?current.due:null};
      draw();return host;
    };
  };
})();
