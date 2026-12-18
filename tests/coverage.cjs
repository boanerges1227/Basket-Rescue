// 浏览器纯函数使用独立 CSV/SQLite 答案。异常样例走实际 Python 投影后再交给同一算法。
const test = require('node:test');
const assert = require('node:assert/strict');
const {execFileSync} = require('node:child_process');
const path = require('node:path');
const cwd = path.join(__dirname, '..');
const oracle = JSON.parse(execFileSync('python3', ['tests/coverage-oracle.py', '--json'], {cwd}));
const snapshot = require('../web/sales.json');
const C = require('../web/coverage.js');

// 人工小表只用于验证固定快照中没有的异常和未来分批发运。
function source() {
  return {
    salesOrders: [{ID:'O', CustomerId:'S', RequestShipDate:'2026-12-09', CommittedShipDate:'2026-12-10'}],
    salesOrderLines: ['L','M'].map(ID=>({ID, OrderId:'O', ProductId:'P', Quantity:'5', UoM:'eAcH'})),
    salesShipments: ['09','11','12'].map(ID=>({ID, CustomerId:'S', ShipDate:'2026-12-'+ID+' 23:59:59'})),
    salesShipmentLines: ['09','11','12'].map(ID=>({ID, OrderId:'O', ShipmentId:ID, ProductId:'P',
      OrderLineId:'L', UoM:'EACH', Quantity:'2'})),
    BOM: [{bomid:'B', ProductId:'P', ItemId:'X', Quantity:'2', 'Unit of Measure':'Each', 'Is Alternate':'NO'}],
    productInventory: [{id:'T', LocationId:'H', ProductId:'X', Quantity:'5.0', UoM:'Each', ExpirationDate:'2027-01-02 15:22:11'}]
  };
}

// 通过标准输入传递固定的小表，只检查对外输出和拒绝行为。
function project(tables) {
  const code = 'import sales,json,sys; json.dump(sales.project(json.load(sys.stdin)),sys.stdout)';
  return JSON.parse(execFileSync('python3', ['-c',code], {cwd, input:JSON.stringify(tables), stdio:'pipe'}));
}

test('official sales, components and date-priority IDs match the CSV oracle, independent of row order', ()=>{
  const pool=C.buildPool(snapshot), plan=C.allocate(pool);
  assert.match(pool.snapshotHash,/^[0-9a-f]{64}$/);
  assert.equal(pool.lots.length,120);
  assert.deepEqual(pool.issues,[]);
  assert.deepEqual([pool.dueOrders,pool.openOrders,pool.openBaskets,pool.storeCount],[3213,113,139,10]);
  assert.deepEqual(pool.ids,oracle.ids);
  assert.deepEqual(C.buildPool(snapshot,'promised').ids,oracle.promised);
  assert.deepEqual(pool.stock,oracle.stock);
  assert.deepEqual(pool.shortages,[{sku:'PART001', demand:86, stock:70, gap:16}]);
  assert.deepEqual(Object.fromEntries(pool.orders.map(o=>[o.id,o.needs])),oracle.needs);
  assert.deepEqual([plan.count,plan.baskets],[104,125]);
  assert.deepEqual(plan.ids,oracle.base);
  const reversed=C.buildPool({...snapshot,lines:[...snapshot.lines].reverse(),lots:[...snapshot.lots].reverse()});
  assert.deepEqual(C.allocate(reversed),plan);
});

test('projection sums two past shipments once, ignores a future shipment and preserves the lot timestamp', ()=>{
  const doc=project(source());
  assert.deepEqual(doc.issues,[]);
  assert.deepEqual([doc.lines[0].sent,doc.lines[0].open],[4,1]);
  assert.equal(doc.lots[0].expires,'2027-01-02 15:22:11');
  assert.equal(doc.lots[0].warehouse,'H');
  assert.deepEqual(C.buildPool(doc).demand,{X:12});
});

test('duplicate source keys and invalid recipes cannot silently overwrite evidence', ()=>{
  for(const key of Object.keys(source())){
    const tables=source();
    tables[key].push(tables[key][0]);
    assert.throws(()=>project(tables), /duplicate/);
  }
  for(const change of [{Quantity:'0'}, {Quantity:'1.2'}, {'Unit of Measure':'Pack'}]){
    const tables=source();
    Object.assign(tables.BOM[0],change);
    assert.throws(()=>project(tables),/BOM/);
  }
  const tables=source();
  tables.BOM.push({...tables.BOM[0],bomid:'B2'});
  assert.throws(()=>project(tables),/duplicate/);
});

test('invalid movement, quantity, unit or missing recipe quarantines the entire order including its sound line', ()=>{
  for(const alter of [
    s=>s.salesShipmentLines[0].UoM='Case', s=>s.salesShipmentLines[0].OrderLineId='missing',
    s=>s.salesOrderLines[0].Quantity='1.5', s=>s.salesOrderLines[0].UoM='Case',
    s=>s.salesOrderLines[0].ProductId='UNKNOWN', s=>s.salesShipments[0].ShipDate='bad',
    s=>s.salesShipmentLines[0].Quantity='8', s=>s.BOM=[]
  ]){
    const tables=source();
    alter(tables);
    const doc=project(tables), pool=C.buildPool(doc);
    assert.ok(pool.issues.length>0);
    assert.deepEqual(doc.totals,[0,0,0]);
    assert.deepEqual(pool.ids,[]);
  }
});

// 紧凑的单组件样例，仓库本地日期用于 21 天边界，时分秒只用于合格批次排序。
function small(units, stock) {
  return {day:'2026-12-11', issues:[], bom:{P:{X:1}},
    lines:units.map((open,i)=>({id:'L'+i, order:String(i), store:'S', requested:'2026-12-10',
      promised:'2026-12-11', sku:'P', unit:'Each', demand:open, sent:0, open, history:[]})),
    lots:[{id:'T', sku:'X', warehouse:'H', qty:stock, unit:'EaCh', expires:'2027-01-02 01:00:00'}]};
}

// 纯日期与零点同刻，按 ID 打破平局；时刻分隔符不得改变先后次序。
const expiryOrder=[['A','2027-01-02T00:00:00'],['B','2027-01-02'],
  ['C','2027-01-02T01:00:00'],['D','2027-01-02 22:00:00']];

test('Python lot projection sorts warehouse times without replacing the original timestamps', ()=>{
  const tables=source();
  tables.productInventory=expiryOrder.map(([id,ExpirationDate])=>({...tables.productInventory[0],id,ExpirationDate})).reverse();
  assert.deepEqual(project(tables).lots.map(lot=>[lot.id,lot.expires]),expiryOrder);
});

test('FEFO picks mixed ISO, local and date-only timestamps in warehouse time order', ()=>{
  const doc=small([3],1);
  doc.lots=expiryOrder.map(([id,expires])=>({...doc.lots[0],id,expires})).reverse();
  const pool=C.buildPool(doc);
  assert.deepEqual(C.allocate(pool).rows[0].picks.map(p=>p.lotId),['A','B','C']);
  assert.deepEqual(pool.lots.map(lot=>[lot.id,lot.expires]),expiryOrder);
});

test('an empty demand line quarantines its whole order, leaving unaffected orders visible', ()=>{
  const doc=small([2,1],3);
  doc.lines.push({...doc.lines[0],id:'empty',demand:0,open:0});
  const pool=C.buildPool(doc);
  assert.deepEqual(pool.ids,['1']);
  assert.equal(C.frontier(pool,C.allocate(pool),{target:1}).status,'unverified');
});

test('invalid unselected shipping date prevents a verified result under either date basis', ()=>{
  for(const [basis,other] of [['requested','promised'],['promised','requested']]){
    const doc=small([2,1],3);
    doc.lines[0][other]='2026-02-30';
    const pool=C.buildPool(doc,basis);
    assert.deepEqual(pool.ids,['1']);
    assert.equal(C.frontier(pool,C.allocate(pool),{target:1}).status,'unverified');
  }
});

test('expiry day 21, held stock, FEFO time and ID ties, and simulated stock keep separate balances', ()=>{
  const sample=small([6,1],3);
  for(const [id,expires] of [['bad','2027-01-01 23:59:59'],['Z','2027-01-02 00:00:00'],
    ['A','2027-01-02 00:00:00'],['hold','2027-01-02 00:10:00']]){
    sample.lots.push({...sample.lots[0],id,expires,qty:2});
  }
  const pool=C.buildPool(sample,'requested',sample.day,['hold']);
  const plan=C.allocate(pool,pool.ids,{X:1});
  assert.deepEqual(plan.rows[0].picks.map(p=>[p.lotId,p.qty]),[['A',2],['Z',2],['T',2]]);
  assert.deepEqual(plan.rows[1].picks.map(p=>[p.lotId,p.qty]),[['T',1]]);
  assert.equal(plan.remaining.X,1);
  assert.equal(plan.balances.T,0);
  assert.equal(pool.stock.X,7);
  assert.equal(C.buildPool(sample,'requested','2026-12-12').stock.X,0);
  sample.lines[1].open=sample.lines[1].demand=2;
  const more=C.buildPool(sample,'requested',sample.day,['hold']);
  assert.equal(C.allocate(more,more.ids,{X:1}).rows[1].picks.at(-1).simulated,true);
  assert.throws(()=>C.allocate(pool,pool.ids,{X:-1}));
  assert.throws(()=>C.allocate(pool,['0','0']));
  assert.throws(()=>C.buildPool(sample,'requested','2026-02-30'));
  assert.throws(()=>C.buildPool(sample,'requested',sample.day,['missing']));
});

test('missing final component consumes no other stock, and a bad lot cannot inflate inventory', ()=>{
  const sample=small([1,1],1);
  sample.bom.Q={X:1,Y:1};
  sample.lines[0].sku='Q';
  sample.lots.push({...sample.lots[0],id:'case',qty:99,unit:'Box'});
  const pool=C.buildPool(sample), plan=C.allocate(pool);
  assert.ok(pool.issues.length);
  assert.deepEqual(plan.ids,['1']);
  assert.deepEqual(plan.rows[0].picks,[]);
  assert.deepEqual(plan.rows[0].gaps,[{sku:'Y',gap:1}]);
  assert.equal(plan.balances.T,0);
});

test('minimum additions and maximum attainable full ID sets match independent DP for every target and receipt', ()=>{
  const pool=C.buildPool(snapshot), base=C.allocate(pool);
  const minima=[];
  for(let maxLoss=0;maxLoss<=3;maxLoss++){
    for(let target=104;target<=113;target++){
      const result=C.frontier(pool,base,{target,maxLoss,pinnedIds:[]});
      assert.equal(result.status,'ok');
      assert.equal(result.sku,'PART001');
      assert.equal(result.minExtra,oracle.minimum[maxLoss][target-104]);
      assert.ok(result.plan.count>=target && result.loss.length<=maxLoss);
      if(target===108) minima.push(result.minExtra);
      for(const row of result.plan.rows){
        const picks={};
        for(const {sku,qty} of row.picks) picks[sku]=(picks[sku]||0)+qty;
        assert.deepEqual(picks,row.fulfilled?oracle.needs[row.orderId]:{});
      }
      assert.ok(Object.values(result.plan.balances).every(n=>n>=0));
    }
    for(let qty=0;qty<=16;qty++){
      const plan=C.attainable(pool,base,{target:108,maxLoss,pinnedIds:[]},qty);
      assert.deepEqual(new Set(plan.ids),new Set(oracle.attainable[maxLoss][qty]));
      assert.equal(plan.remaining.PART001+plan.ids.reduce((n,id)=>n+(oracle.needs[id].PART001||0),0),70+qty);
    }
  }
  assert.deepEqual(minima,[5,3,1,0]);
});

test('usage priority exposes both sides of CUST009, protected orders survive and forced swaps have a cost', ()=>{
  const pool=C.buildPool(snapshot), base=C.allocate(pool), cheap=C.allocate(pool,C.byUsage(pool));
  const changed=C.frontier(pool,base,{target:108,maxLoss:base.count});
  assert.deepEqual([cheap.count,cheap.baskets,changed.gain.length,changed.loss.length],[108,127,7,3]);
  assert.deepEqual(new Set(cheap.ids),new Set(changed.plan.ids));
  for(const rows of [changed.loss,changed.gain]){
    assert.equal(pool.orders.filter(o=>o.store==='CUST009'&&rows.includes(o.id)).length,1);
  }
  const preserved=C.frontier(pool,base,{target:108,maxLoss:99,pinnedIds:base.ids});
  assert.deepEqual([preserved.plan.baskets,preserved.minExtra,preserved.gain.length,preserved.loss.length],[132,5,4,0]);
  const pinnedIds=[changed.loss[0]];
  const locked=C.frontier(pool,base,{target:108,maxLoss:3,pinnedIds});
  assert.ok(locked.plan.ids.includes(pinnedIds[0]));
  assert.notEqual(changed.inputsHash,locked.inputsHash);
  assert.equal(C.attainable(pool,base,{maxLoss:0,pinnedIds:changed.gain},0),null);
});

test('invalid IDs, impossible targets, no shortage, multi-shortage and unverified evidence never suggest a spurious quantity', ()=>{
  const pool=C.buildPool(small([2,5],3)), base=C.allocate(pool);
  for(const invalid of [{pinnedIds:['unknown']},{pinnedIds:['0','0']},{maxLoss:-1},{target:3},{target:1.5},{target:0}]){
    const result=C.frontier(pool,base,{target:1,...invalid});
    assert.deepEqual([result.status,result.minExtra,result.plan],['infeasible',null,null]);
  }
  assert.equal(C.attainable(pool,base,{},-1),null);
  const full=C.buildPool(small([2,5],8)), ready=C.frontier(full,C.allocate(full),{target:1});
  assert.deepEqual([ready.status,ready.minExtra,ready.plan.count],['ok',0,2]);
  const other=small([2,5],3);
  other.bom.P.Y=2;
  const multi=C.buildPool(other), a=C.allocate(multi), result=C.frontier(multi,a,{target:1});
  assert.deepEqual([result.status,result.sku,result.minExtra,result.plan],['multiShortage',null,null,null]);
  assert.equal(C.attainable(multi,a,{},99),null);
  const bad=small([2,5],3);
  bad.lines[0].unit='box';
  const quarantine=C.buildPool(bad);
  assert.equal(C.frontier(quarantine,C.allocate(quarantine),{target:1}).status,'unverified');
});

test('credentials change with the baseline, stock, dates, pins or target, independently of source order', ()=>{
  const doc=small([4,1,2],4), pool=C.buildPool(doc), a=C.allocate(pool), b=C.allocate(pool,C.byUsage(pool));
  const hash=(p=pool,base=a,opts={})=>C.frontier(p,base,{target:2,maxLoss:1,...opts}).inputsHash;
  const changed=small([4,1,2],5);
  const values=[hash(),hash(pool,b),hash(C.buildPool(changed)),hash(C.buildPool(doc,'promised')),
    hash(C.buildPool(doc,'requested','2026-12-12')),hash(pool,a,{target:3}),hash(pool,a,{maxLoss:0}),
    hash(pool,a,{pinnedIds:['0']}),hash(C.buildPool(doc,'requested',doc.day,['T']))];
  assert.equal(new Set(values).size,values.length);
  assert.equal(hash(),hash(C.buildPool({...doc,lines:[...doc.lines].reverse()})));
  assert.equal(hash(pool,a,{pinnedIds:['0','1']}),hash(pool,a,{pinnedIds:['1','0']}));
});

// 枚举每个整单子集，不使用被测的前缀和算法。
function allSubsets(units,stock,base,pins,limit) {
  const feasible=[];
  for(let mask=0;mask<2**units.length;mask++){
    const picked=units.map((_,i)=>String(i)).filter(id=>mask&(1<<Number(id)));
    const loss=base.filter(id=>!picked.includes(id)).length;
    if(loss>limit||pins.some(id=>!picked.includes(id))) continue;
    const extra=Math.max(0,picked.reduce((n,id)=>n+units[id],0)-stock);
    feasible.push({count:picked.length,loss,extra});
  }
  return feasible;
}

test('exhaustive subsets including off-baseline pins and large swap limits bound the solver in both directions', ()=>{
  for(const [units,stock] of [[[8,3,2,2,1,2,5,4,1,3],12],[[4,3,2,2,1,3],4],[[8,2,1],0]]){
    const pool=C.buildPool(small(units,stock)), base=C.allocate(pool);
    for(const maxLoss of [0,1,2,100]){
      for(const pinnedIds of [[],['0'],['1','2'],pool.ids]){
        const possible=allSubsets(units,stock,base.ids,pinnedIds,maxLoss);
        for(let target=1;target<=units.length;target++){
          const result=C.frontier(pool,base,{target,maxLoss,pinnedIds});
          const best=possible.filter(p=>p.count>=target).sort((a,b)=>a.extra-b.extra||a.loss-b.loss)[0];
          assert.deepEqual([result.minExtra,result.loss.length],[best.extra,best.loss]);
          assert.ok(result.plan.count>=target && pinnedIds.every(id=>result.plan.ids.includes(id)));
        }
        for(let extra=0;extra<=12;extra++){
          const plan=C.attainable(pool,base,{maxLoss,pinnedIds},extra);
          const best=possible.filter(p=>p.extra<=extra).sort((a,b)=>b.count-a.count||a.loss-b.loss)[0];
          if(!best) assert.equal(plan,null);
          else {
            assert.equal(plan.count,best.count);
            assert.ok(pinnedIds.every(id=>plan.ids.includes(id)));
            assert.equal(base.ids.filter(id=>!plan.ids.includes(id)).length,best.loss);
          }
        }
      }
    }
  }
});
