// 用实际演练的订单约束和独立集合验证决策规则。
const test=require('node:test'), a=require('node:assert/strict');
const d=require('../web/desk-rules.js');
const spec=require('../data/rescue-impact.json');
const ids=['BR14-A','BR14-B','BR14-C'];
const rows=(won)=>[...'ABCD'].map(orderId=>({orderId,fulfilled:won.includes(orderId)}));
test('equal counts, different recipients',()=>{
  a.deepEqual(d.diff(rows('AB'),rows('BC')),{both:['B'],gain:['C'],loss:['A'],neither:['D']});
  a.deepEqual(d.diff(rows('BC'),rows('AB')).gain,['A']);
  a.throws(()=>d.diff(rows('A'),[]));
});
test('10 units, no stock, exhaustive quantity and clock boundaries',()=>{
  const q={target:[ids[0]],minimum:1,available:0,limit:20,budget:20,cost:2,lead:30};
  const orders=d.orders(spec.orders);
  const best=d.search(orders,q);
  a.deepEqual([best.need,best.until,best.call],[10,60,30]);
  for(let n=0;n<=20;n++)for(const minute of [0,59,60,61,75,90,91]){
    const p=d.allocate(orders,n,minute,q.target);
    a.equal(p.includes(ids[0]),n>=10&&minute<=60);
    a.ok(orders.filter(o=>p.includes(o.id)).reduce((v,o)=>v+o.n,0)<=n);
  }
  a.equal(d.search(orders,{...q,lead:null}).call,null);
  a.equal(d.search(orders,{...q,available:61}).possible,false);
  a.equal(d.search(orders,{...q,budget:19}).possible,false);
  a.equal(d.search(orders,{...q,limit:9}).possible,false);
  a.deepEqual(d.search(orders,{...q,limit:9}).near.missed,[ids[0]]);
  a.deepEqual(d.search(orders,{...q,target:ids.slice(1)}).won,ids.slice(1));
  a.equal(d.search(orders,{...q,available:null}).unknown,true);
  const mix=[6,2,3].map((n,i)=>({id:ids[i],n,end:60+i}));
  a.equal(d.allocate(mix,5,0,[]).length,2);
  a.equal(d.allocate(mix,6,0,[]).length,1);
  a.equal(d.search(mix,{...q,minimum:2,target:[]}).need,5);
});
test('supplier response, late history, timeout, duplicate receipt, split delivery',()=>{
  const reply={kind:'reply',id:'x',at:2,eta:55,qty:10,due:20,owner:'Alex'};
  const receipt={...reply,kind:'receipt',at:10,id:'r',qty:6};
  let events=[reply,receipt,receipt,{...reply,at:1,id:'old',qty:17}];
  let p=d.balance(events,20,21);
  a.equal(p.received,6);a.equal(p.transit,14);a.equal(p.open,4);a.equal(p.next.length,1);
  a.equal(p.reply.id,'x');a.equal(p.early,4);a.equal(d.balance(events,20,56).early,0);
  a.equal(d.balance([reply],20,2).early,10);
  a.equal(d.balance([reply,{...reply,kind:'decline',id:'declined',at:3}],20,4).early,0);
  a.equal(d.balance([reply,{...receipt,qty:10}],20,21).next.length,0);
  a.throws(()=>d.balance([receipt,{...receipt,qty:5}],20,10));
  a.throws(()=>d.balance([{...receipt,qty:21}],20,10));
});
test('handover delta, stable ordering, baseline',()=>{
  const items=[...'abcde'].map((id,i)=>({id,end:5,pin:i===3}));
  const before=items.slice(0,3).concat({id:'z'});
  a.deepEqual(d.delta(null,items).added,[]);
  let diff=d.delta(before,items);
  a.deepEqual(diff.added,['d','e']);a.deepEqual(diff.closed,['z']);a.deepEqual(diff.kept,['a','b','c']);
  a.equal(diff.active[0].id,'d');
});
test('humidity: evidence, capacity, time, traceability',()=>{
  const lots=['stock','stock','transit','delivered'].map((stage,i)=>({id:String(i),stage,qty:5,minutes:8,order:ids[i%3]}));
  a.equal(d.quarantine(lots,false,5,8).affected.length,0);
  const r=d.quarantine(lots,true,5,8);
  a.equal(r.moved.length,1);a.equal(r.left.length,1);a.equal(r.stop.length,1);a.equal(r.notify.length,1);
  a.equal(d.quarantine(lots,true,50,7).moved.length,0);
});
test('backup sourcing with capacities, minimums, costs and deadlines',()=>{
  const offers=[{name:'a',cap:6,min:2,eta:40,price:2,fee:1},{name:'b',cap:4,min:1,eta:50,price:1,fee:1}];
  const b=d.buy(offers,10,18,50);
  a.equal(b.cost,18);a.deepEqual(b.units,[6,4]);a.equal(b.gap,0);
  a.equal(d.buy(offers,10,17,50).gap,1);
  a.equal(d.buy(offers,10,18,49).gap,4);
  a.equal(d.buy(offers,10,18,39).gap,10);
  a.equal(d.buy(offers,10,4,40).gap,10);
});
test('reserve late chunks for protected C without starving early A',()=>{
  const out=d.distribute(d.orders(spec.orders),[[10,10],[85,5]],['BR14-C']);
  a.deepEqual(out.filter(x=>x.fulfilled).map(x=>x.orderId),['BR14-C','BR14-A']);
  a.equal(out.find(x=>x.orderId==='BR14-B').gap,5);
});
test('exclude exclusive and unrelated sources',()=>{
  const shared={kind:'transfer',source:'HQ',sku:'bar',shared:true};
  const part={availableSources:[shared]};
  const all=[shared,{...shared,shared:false},{...shared,source:'Other'}].map((s,i)=>({orderId:String(i),components:[{sources:[s]}]}));
  a.deepEqual(d.competitors(all,'new',part),['0']);
});
test('independent minute-by-minute oracle for all limits and target sets',()=>{
  // 全部数量与分钟穷举，对照只搜索截止边界的生产算法。
  const rows=d.orders(spec.orders);
  for(const target of [[],[ids[0]],ids.slice(1),[ids[2]],ids]){
    for(const minimum of [1,2,3])for(let limit=0;limit<=20;limit++){
      let best=null;
      for(let n=0;n<=limit&&!best;n++){
        for(let minute=0;minute<=91;minute++){
          let stock=n;
          const result=[];
          const queue=[...spec.orders.filter(o=>target.includes(o.orderId)),...spec.orders.filter(o=>!target.includes(o.orderId))];
          for(const o of queue){
            if(stock<o.baskets||minute+o.assemblyMinutes>o.carrierCutoffMinute||
                minute+o.assemblyMinutes+o.deliveryMinutes>o.promisedMinute) continue;
            result.push(o.orderId);
            stock-=o.baskets;
          }
          if(result.length>=minimum&&target.every(id=>result.includes(id))) best=[n,minute,result];
        }
      }
      const v=d.search(rows,{target,minimum,available:0,limit,budget:40,cost:2,lead:30});
      a.deepEqual(v.possible?[v.need,v.until,v.won]:null,best);
    }
  }
});
