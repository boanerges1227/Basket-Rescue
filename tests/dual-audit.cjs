// 对照独立 SQL/动态规划生成的补量表，复算所有批次余额并记录端到端计算时间。
const fs=require('node:fs'),assert=require('node:assert/strict');
const C=require('../web/coverage'),D=require('../web/dual'),R=require('../web/coverage-risk'),snapshot=require('../web/sales.json');
const oracle=new Map();
for(const line of fs.readFileSync(process.argv[2],'utf8').trim().split(/\r?\n/).slice(1)){
  const [date,n,t,x,y]=line.split(','),key=date+'/'+t;
  if(!oracle.has(key))oracle.set(key,[]);
  oracle.get(key).push([+n,+x,+y]);
}
let routes=0,groups=0;
for(let i=16;i<=22;i++){
  const packDay='2026-12-'+i,pool=C.buildPool(snapshot,'requested',packDay),base=C.allocate(pool);
  let peak=0,wide=0,targetWide=0;
  for(let target=base.count;target<=pool.openOrders;target++){
    const d=D.solve(pool,base,{target});
    assert.equal(d.status,'ok');
    peak=Math.max(peak,d.states);
    if(d.routes.length>wide){wide=d.routes.length;targetWide=target}
    assert.deepEqual(d.routes.map(r=>[base.count,r.extra.PART001,r.extra.PART004]),oracle.get(packDay+'/'+target));
    groups++;
    for(const r of d.routes){
      const plan=C.allocate(pool,r.ids,r.extra),ids=new Set(plan.ids);
      assert(plan.count>=target&&base.ids.every(id=>ids.has(id))&&r.ids.every(id=>ids.has(id)));
      assert(Object.values(plan.balances).every(n=>n>=0));
      assert(plan.rows.every(o=>o.fulfilled||!o.picks.length));
      // 任一正数减一后，同约束下无法达到目标。
      for(const [sku,n] of Object.entries(r.extra))if(n){
        assert((d.best({...r.extra,[sku]:n-1})?.length??0)<target);
      }
      routes++;
    }
  }
  const times=[];
  for(let t=-3;t<30;t++){
    const start=performance.now(),result=R.stress(snapshot,{packDay,target:targetWide});
    assert.equal(result.dual.routes.length,wide);
    if(t>=0)times.push(performance.now()-start);
  }
  const p95=times.sort((a,b)=>a-b)[28];
  console.log(packDay,'peak',peak,'target',targetWide,'routes',wide,'p95(ms)',p95.toFixed(1));
  assert(p95<500);
}
assert.equal(groups,oracle.size);assert.equal(groups,452);assert.equal(routes,3499);
console.log('BR18_AUDIT_OK',groups,routes);
