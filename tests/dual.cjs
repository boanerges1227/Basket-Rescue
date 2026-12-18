// 冻结快照的双料边界和实收隔离回归。
const test=require('node:test'),assert=require('node:assert/strict');
const D=require('../web/dual'),R=require('../web/coverage-risk'),s=require('../web/sales.json');
const q={packDay:'2026-12-16',target:164};
const a='PART001',b='PART004';
const event=(sku,quantity,kind='receipt')=>({source:'T',line:sku,sku,id:sku+kind,kind,quantity,
  lotId:'L'+sku,date:q.packDay,expires:'2027-01-07'});
const run=(events=[],changes={})=>R.stress(s,{...q,...changes},events);
const {pool,base,evidence}=run();
test('16 日两条补量路线各有两张可暂缓订单，17 日有五条路线',()=>{
  const {dual:d}=run();
  assert.equal(base.count,128);
  assert.deepEqual(d.routes.map(r=>[...Object.values(r.extra),r.plan.count,r.alternatives.length]),[[74,2,164,2],[75,0,164,2]]);
  const r=run([],{packDay:'2026-12-17',target:170});
  assert.equal(r.base.count,130);
  assert.deepEqual(r.dual.routes.map(o=>Object.values(o.extra)),[[71,8],[72,5],[73,3],[74,2],[75,0]]);
});
test('实收达标、分别减一、承诺余量、额外必保缺口',()=>{
  for(const [x,y,n] of [[74,1,163],[73,2,163],[74,2,164],[75,0,164],[78,2,165]]){
    const d=run([event(a,x),...(y?[event(b,y)]:[]),event(b,2,'promise')]).dual;
    assert.equal(d.onHand.count,n);
    assert.equal(d.projected.count,x===74?164:n);
    assert.deepEqual(d.routes[0].remaining,{[a]:Math.max(0,74-x),[b]:Math.max(0,2-y)});
  }
  const pin=pool.ids.find(id=>id.startsWith('f0e7e27c'));
  const d=run([],{pinnedIds:[pin,base.ids[0]]}).dual;
  assert.equal(d.onHand,null);assert(d.missing[a]>0);
  assert(d.routes.every(r=>r.plan.ids.includes(pin)&&!r.alternatives.includes(pin)));
});
test('迟到、临界 21 天、已入库、凭据冲突均不能算实收',()=>{
  const e=event(b,2);
  for(const rows of [[{...e,date:'2026-12-17'}],[{...e,expires:'2027-01-06'}],[{...e,lotId:s.lots[0].id}],[e,{...e,quantity:3}]]){
    const d=run([event(a,74),...rows]).dual;
    assert.equal(d.received[b],0);assert.equal(d.onHand.count,163);
  }
  assert.equal(run([event(a,74),e,e]).dual.received[b],2);
});
test('超限、异常和三料均不退化为单料建议',()=>{
  for(const opt of [{maxLoss:1},{target:166},{target:null},{pinnedIds:['?']}]){
    assert.equal(run([],opt).dual.routes.length,0);
  }
  assert.equal(D.solve(pool,base,q,{states:2}).status,'budget');
  assert.equal(D.solve(pool,base,q,{steps:10}).status,'budget');
  assert.equal(D.solve({...pool,issues:[{}]},base,q).status,'unverified');
  const r=run([],{packDay:'2026-12-23'});
  assert.deepEqual(r.shortageBySku,{PART001:191,PART004:103,PART008:20});assert.equal(r.dual,null);
  assert.equal(r.frontier.plan,null);
});
test('无效实收证据和批次余额不一致时结构化停算',()=>{
  for(const v of [null,-1,1.5]){
    const components=evidence.components.map(c=>c.sku===a?{...c,received:v}:c);
    assert.equal(D.evaluate(pool,base,q,{components}).status,'unverified');
  }
  assert.equal(D.evaluate(pool,base,q,{components:[]}).status,'unverified');
  assert.equal(D.evaluate({...pool,lots:[]},base,q,evidence).status,'unverified');
});
