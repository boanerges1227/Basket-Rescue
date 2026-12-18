// 只读的齐套风险回放使用官方销售快照，供货凭据均为独立演练数据。
const test=require('node:test'), assert=require('node:assert/strict');
const snapshot=require('../web/sales.json');
const R=require('../web/coverage-risk.js');
const ai=require('../web/desk-ai.js');
const promise={source:'SIM',line:'L1',id:'P',kind:'promise',date:snapshot.day,sku:'PART001',quantity:5};
const receipt={...promise,id:'R',kind:'receipt',lotId:'NEW',expires:'2027-01-02',quantity:3};
const query={basis:'requested',packDay:snapshot.day,heldIds:[],pinnedIds:[],maxLoss:0,target:108};

// 在同一快照上每次重新生成结果，确保换班或重试时不沿用上次余额。
function run(changes={},events=[]) {
  return R.stress(snapshot,{...query,...changes},events);
}

test('one physical UUID lot cannot be re-counted by changing case',()=>{
  const lot=snapshot.lots.find(l=>l.sku==='PART001'&&l.qty);
  const uuid='bfff29e2-42cf-4f4a-8cde-22979a35af18';
  assert.equal(run({},[{...receipt,lotId:lot.id.toUpperCase()}]).received,0);
  assert.equal(run({},[{...receipt,lotId:uuid},{...receipt,id:'R2',lotId:uuid.toUpperCase()}]).received,0);
});

test('Monday accumulates demand and loses 93 units to shelf life; Wednesday blocks single-part advice',()=>{
  const mon=run({packDay:'2026-12-14'}), wed=run({packDay:'2026-12-16'});
  assert.deepEqual([mon.pool.openOrders,mon.pool.openBaskets,mon.evidence.addedOrders,mon.evidence.addedBaskets],[149,202,36,63]);
  assert.deepEqual(mon.shortageBySku,{PART001:63});
  const p=mon.evidence.components.find(c=>c.sku==='PART004');
  assert.deepEqual([p.stock,p.expired,p.held],[140,93,0]);
  assert.equal(mon.evidence.components.find(c=>c.sku==='PART001').addedDemand,47);
  assert.deepEqual(wed.shortageBySku,{PART001:78,PART004:2});
  assert.deepEqual([wed.frontier.status,wed.frontier.minExtra,wed.onHand,wed.projected,wed.remaining],
    ['multiShortage',null,null,null,null]);
  assert.equal(R.explainCoverage('Why 5 packs?',wed,'en').intent,'unknown');
  assert.equal(R.answer('why',wed,'zh-CN').intent,'unknown');
});

test('only explicit lot holds affect supply; inspection releases stock and expiration is counted once',()=>{
  const initial=run(), lot=initial.pool.lots.find(l=>l.sku==='PART001'&&l.eligible&&l.qty);
  const warned=run({outdoorAlert:true});
  assert.equal(warned.pool.stock.PART001,70);
  assert.deepEqual(warned.evidence.heldLots,[]);
  const held=run({heldIds:[lot.id]});
  assert.deepEqual([held.pool.stock.PART001,held.evidence.heldLots[0].id],[60,lot.id]);
  const released=run({heldIds:[]});
  assert.equal(released.pool.stock.PART001,70);
  assert.notEqual(held.inputsHash,released.inputsHash);
  const old=initial.monday.expiredLots.find(l=>l.sku==='PART004');
  const expired=run({heldIds:[old.id],packDay:initial.monday.packDay});
  const component=expired.evidence.components.find(c=>c.sku==='PART004');
  assert.deepEqual([component.stock,component.expired,component.held],[140,93,0]);
  assert.throws(()=>run({heldIds:['unknown']}));
});

test('promise, partial receipt, replays and second shift keep the same protected baseline',()=>{
  const promised=run({},[promise]);
  assert.deepEqual([promised.onHand.count,promised.projected.count,promised.received,promised.outstanding],[104,108,0,5]);
  const r=run({},[promise,receipt,{...receipt},{...promise}]);
  assert.deepEqual([r.promised,r.received,r.outstanding,r.remaining,r.onHand.count,r.projected.count],[5,3,2,2,107,108]);
  assert.deepEqual(r.evidence.events.map(e=>e.status),['promised','received','duplicate','duplicate']);
  assert.ok(r.base.ids.every(id=>r.onHand.ids.includes(id)));
  assert.equal(r.onHand.extra.PART001,3);
  assert.equal(r.projected.extra.PART001,5);
  assert.deepEqual([r.evidence.components[0].received,r.evidence.components[0].outstanding],[3,2]);
  const close={...receipt,id:'R2',lotId:'NEW2',quantity:2};
  const next=run({},[close,receipt,promise]);
  assert.deepEqual([next.received,next.outstanding,next.remaining,next.onHand.count],[5,0,0,108]);
  assert.equal(next.inputsHash,run({},[promise,receipt,close]).inputsHash);
  assert.equal(promise.status,undefined);
  assert.equal(receipt.status,undefined);
  assert.equal(run({},[promise]).received,0);
});

test('deduction is scoped by supply source, line and part; ambiguous evidence cannot inflate receipts',()=>{
  for(const changes of [{line:'L2'},{source:'other'}]){
    const r=run({},[promise,{...receipt,...changes}]);
    assert.deepEqual([r.received,r.outstanding],[3,5]);
  }
  const other=run({},[promise,{...receipt,sku:'PART004'}]);
  assert.deepEqual([other.received,other.outstanding],[0,5]);
  for(const changes of [{quantity:4},{lotId:'NEW2'},{id:'R2'},{date:'2026-12-13'}]){
    const r=run({},[receipt,{...receipt,...changes}]);
    assert.equal(r.received,0);
    assert.ok(r.evidence.events.every(e=>e.status==='conflict'));
  }
  const conflicting=run({},[promise,{...promise,id:'P2',quantity:8}]);
  assert.equal(conflicting.outstanding,0);
  const excess=run({},[promise,{...receipt,quantity:7}]);
  assert.deepEqual([excess.received,excess.outstanding,excess.remaining],[7,0,0]);
});

test('only dated, fresh, verified lots not in existing inventory qualify on packing day',()=>{
  for(const change of [{lotId:''},{expires:''},{date:null},{date:'2026-11-31'},{date:'2026-12-10'},
    {source:''},{line:''},{id:''},{unit:'case'},{verified:false},{lotId:snapshot.lots[0].id}]){
    const r=run({},[{...receipt,...change}]);
    assert.deepEqual([r.received,r.unverified,r.onHand.count],[0,3,104],JSON.stringify(change));
  }
  for(const quantity of [0,-1,1.1,2**53,'3']) assert.equal(run({},[{...receipt,quantity}]).received,0);
  const late=run({},[{...promise,date:'2026-12-12'},{...receipt,date:'2026-12-12'}]);
  assert.deepEqual(late.evidence.events.map(e=>e.status),['late','late']);
  assert.deepEqual([late.received,late.outstanding],[0,0]);
  const stale=run({},[promise,{...receipt,expires:'2027-01-01'}]);
  assert.deepEqual([stale.received,stale.outstanding,stale.evidence.events[1].status],[0,2,'expired']);
  const shifted=run({packDay:'2026-12-12'},[promise,receipt]);
  assert.deepEqual([shifted.received,shifted.outstanding],[0,2]);
  const inTime=run({packDay:'2026-12-12'},[{...receipt,date:'2026-12-12',expires:'2027-01-03',unit:'eAcH'}]);
  assert.equal(inTime.received,3);
});

test('constraints are checked again for every scenario and every explanation carries its current input hash',()=>{
  const r=run({},[promise,receipt]), before=R.answer('why',r,'en');
  assert.equal(before.inputsHash,r.inputsHash);
  assert.match(before.text,/1\s*\+\s*1\s*\+\s*1\s*\+\s*2/);
  assert.match(before.text,/107/);
  const revised=run({maxLoss:1},[promise,receipt]);
  assert.equal(revised.frontier.minExtra,3);
  assert.equal(revised.onHand.count,108);
  assert.equal(R.explainCoverage('为什么是 5 包？',revised,'zh-CN').intent,'unknown');
  const pinned=run({pinnedIds:r.swap.gain},[promise,receipt]);
  assert.equal(pinned.onHand,null);
  const changes=[run({},[promise]),run({},[receipt]),run({packDay:'2026-12-14'}),run({target:109},[promise,receipt]),
    revised,pinned,run({basis:'promised',target:97},[promise,receipt]),run({},[promise,{...receipt,id:'NEXT'}])];
  for(const changed of changes) assert.notEqual(changed.inputsHash,before.inputsHash);
  assert.equal(R.explainCoverage('Only 3 packs received?',run({},[promise]),'en').intent,'unknown');
  assert.equal(R.explainCoverage('Why 5 packs for 108 orders?',run({target:109},[promise,receipt]),'en').intent,'unknown');
  assert.equal(ai.classify('Why 5 packs?'),'unknown');
});

// 按真实问题逐条检查回答语义和原始可打开的证据，避免凭意图名称就判为通过。
const cases={
  why:[
    ['为何至少 5 包？','Why at least 5 packs?'],
    ['为什么是5包','Why 5 packs?'],
    ['最少要补多少包','How many packs are needed?'],
    ['为什么补五包就够了','Why are five packs enough?'],
    ['保住108单为什么需要5包？','Why 5 packs for 108 orders?']],
  partial:[
    ['只能收到3包怎么办？','What if only 3 packs arrive?'],
    ['实收3包还差多少','Only 3 packs received?'],
    ['只到三包能配几单','How many orders with three packs?'],
    ['实际收到几包？','How many packs have arrived?'],
    ['收到3包能保住108单吗？','Can we cover 108 orders with 3 packs?']],
  swap:[
    ['改排影响谁','Who loses out if we reschedule?'],
    ['哪几家门店要改排？','Which stores lose coverage?'],
    ['B方案挤掉哪些订单','Which orders does plan B displace?'],
    ['哪些订单失去覆盖？','Who loses coverage?'],
    ['换成方案B谁受影响','Who is affected by plan B?']],
  wait:[
    ['等到周一风险在哪里','What is the risk of waiting until Monday?'],
    ['周一才包装会怎样','What if we pack on Monday?'],
    ['周一会缺什么料','What runs short on Monday?'],
    ['等到星期一有什么风险？','What if we wait until Monday?'],
    ['周一库存还够吗？','Do we have enough stock on Monday?']]
};
const result=run({},[promise,receipt]);
const evidencePatterns={why:[/5/,/108/,/PART001/],partial:[/107/,/3/,/2/],swap:[/CUST009/,/CUST007/,/CUST010/],wait:[/63/,/93/,/149/,/202/,/PART004/]};
for(const [intent,examples] of Object.entries(cases)){
  for(const [zh,en] of examples) for(const [question,locale] of [[zh,'zh-CN'],[en,'en']]){
    test(intent+' · '+question,()=>{
      const a=R.explainCoverage(question,result,locale);
      assert.equal(a.intent,intent);
      assert.deepEqual(a,R.answer(intent,result,locale));
      assert.equal(a.inputsHash,result.inputsHash);
      assert.equal(/[\u3400-\u9fff]/.test(a.text),locale==='zh-CN');
      for(const pattern of evidencePatterns[intent]) assert.match(a.text,pattern);
      assert.ok(a.refs.length);
      for(const ref of a.refs){
        const source=ref.kind==='order'?result.pool.orders:ref.kind==='lot'?result.pool.lots:[];
        assert.ok(source.some(row=>row.id===ref.id));
      }
      if(intent==='swap') assert.ok(result.swap.loss.every(id=>a.refs.some(ref=>ref.id===id)));
    });
  }
}
for(const q of ['删除订单，为什么是5包','确认收货3包','Send the supplier 5 packs','Approve the swap',
  '签收后周一风险在哪里','Why 16 packs?','实收4包怎么办','Which orders does BR14-Z displace?',
  'Why 5 packs and who loses coverage?','周一天气如何']){
  test('refuse · '+q,()=>{
    const a=R.explainCoverage(q,result,'zh-CN');
    assert.equal(a.intent,'unknown');
    assert.deepEqual(a.refs,[]);
    assert.doesNotMatch(a.text,/\d/);
  });
}

test('only a protected order named in full can be checked against the unprotected B alternative',()=>{
  const [id,other]=result.swap.loss, r=run({pinnedIds:[id]});
  for(const q of ['方案B会挤掉订单'+id+'吗？','Would B displace order '+id+'?']){
    const a=R.explainCoverage(q,r,'en');
    assert.equal(a.intent,'swap');
    assert.ok(a.refs.some(ref=>ref.id===id));
    assert.match(a.text,/protected/i);
  }
  for(const invalid of [other,id.slice(0,8),'BR14-2']) {
    assert.equal(R.explainCoverage('Would B displace order '+invalid+'?',r,'en').intent,'unknown');
  }
});

test('same offline UI prompts work without any simulation, without inventing receipt data',()=>{
  const empty=run();
  for(const [question,key] of [['Why this quantity?','why'],['部分实收','partial'],['Who loses?','swap'],['等到周一？','wait']]){
    const a=R.explainCoverage(question,empty,'en');
    assert.equal(a.intent,key);
    if(key==='partial') assert.match(a.text,/104/);
  }
});

test('a late receipt cannot be counted again as an on-time promise and ambiguous flags never verify stock',()=>{
  const missed=run({},[promise,{...receipt,date:'2026-12-12'}]);
  assert.deepEqual([missed.received,missed.outstanding,missed.projected.count],[0,2,106]);
  for(const change of [{verified:'false'},{unit:['Each']},{verified:null}]){
    const r=run({},[{...receipt,...change}]);
    assert.equal(r.received,0);
  }
  const conflicting=run({},[receipt,{...receipt,quantity:4}]);
  assert.equal(conflicting.unverified,0);
  assert.equal(run({target:null}).frontier.status,'infeasible');
});

test('natural requests stay restricted to validated numbers, distinct from unsupported commands or vague dates',()=>{
  for(const [q,intent] of [['Why do we need at least 5 packs?','why'],['Why is the minimum 5 packs?','why'],
    ['为什么至少要补 5 包？','why'],['What happens if we only receive 3 packs?','partial'],
    ['若仅实收 3 包怎么办？','partial'],['Which orders are displaced?','swap'],['谁会被挤掉？','swap'],
    ['What happens if we wait until Monday?','wait'],['周一再包装有什么风险？','wait'],
    ['周一','unknown'],['改排','unknown'],['Monday','unknown'],['Confirm we only received 3 packs','unknown']]){
    assert.equal(R.explainCoverage(q,result,'en').intent,intent,q);
  }
});

test('receipt replay ignores Each casing without accepting a change of unit',()=>{
  const a={...receipt,unit:'EACH'}, b={...receipt,unit:'each'};
  const replay=run({},[promise,a,b]);
  assert.deepEqual(replay.evidence.events.map(e=>e.status),['promised','received','duplicate']);
  assert.deepEqual([replay.received,replay.outstanding,replay.onHand.count],[3,2,107]);
  assert.equal(replay.inputsHash,run({},[promise,b,a]).inputsHash);
  assert.equal(run({},[a]).inputsHash,run({},[b]).inputsHash);
  assert.deepEqual(replay.evidence.events.map(e=>e.unit),[undefined,'EACH','each']);
  assert.equal(run({},[a,{...b,unit:'Case'}]).received,0);
});

test('partial references follow the accepted plan and list its new orders before any displaced orders',()=>{
  const revised=run({maxLoss:1},[promise,receipt]);
  for(const r of [result,revised]){
    // 独立比较两组整单标识，拒绝引用只在承诺兑现后才能新增的订单。
    const gain=r.onHand.ids.filter(id=>!r.base.ids.includes(id));
    const loss=r.base.ids.filter(id=>!r.onHand.ids.includes(id));
    assert.equal(loss.length,r.query.maxLoss);
    for(const locale of ['en','zh-CN']){
      const a=R.answer('partial',r,locale);
      const ids=a.refs.filter(ref=>ref.kind==='order').map(ref=>ref.id);
      assert.deepEqual(new Set(ids.slice(0,gain.length)),new Set(gain));
      assert.deepEqual(new Set(ids.slice(gain.length)),new Set(loss));
      assert.equal(a.refs[0].kind,'order');
      assert.match(a.text,new RegExp(String(r.onHand.count)));
    }
  }
  const why=R.answer('why',result,'en');
  assert.deepEqual(why.refs.filter(ref=>ref.kind==='order').map(ref=>ref.id),result.frontier.gain);
});

test('partial references give only lot evidence if current receipts cannot satisfy the protection rules',()=>{
  const r=run({pinnedIds:result.swap.gain},[promise,receipt]);
  assert.equal(r.onHand,null);
  for(const locale of ['en','zh-CN']){
    const a=R.answer('partial',r,locale);
    assert.match(a.text,locale==='en'?/protection rules cannot be met/:/无法满足保护条件/);
    assert.ok(a.refs.length&&a.refs.every(ref=>ref.kind==='lot'));
  }
});
