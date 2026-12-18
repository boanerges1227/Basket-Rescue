// 双料整单齐套，浏览器和离线验收共用。固定原排单，不允许跨物料折算。
(() => {
  'use strict';
  const C=typeof module!=='undefined'?require('./coverage.js'):window.Coverage;
  const valid=n=>Number.isSafeInteger(n)&&n>=0;
  const fail=status=>({status,routes:[]});

  // 按发运日和完整 ID 稳定决胜。每张必保单只计一次，固定用量可以超过库存。
  function solve(pool,base,{target,maxLoss=0,pinnedIds=[]},limits={}){
    if(pool.issues.length)return fail('unverified');
    if(pool.shortages.length!==2)return fail('components');
    if(maxLoss!==0)return fail('displacement');
    const orders=[...pool.orders].sort((a,b)=>a.date.localeCompare(b.date)||a.id.localeCompare(b.id));
    const all=new Set(orders.map(o=>o.id));
    if(!valid(target)||target>orders.length||!Array.isArray(pinnedIds)||new Set(pinnedIds).size!==pinnedIds.length
      ||all.size!==orders.length||[...base.ids,...pinnedIds].some(id=>!all.has(id)))return fail('constraints');
    const fixed=new Set([...base.ids,...pinnedIds]), locked=[], free=[];
    const [a,b]=pool.shortages.map(c=>c.sku);
    let ax=pool.stock[a]??0,by=pool.stock[b]??0,sx=0,sy=0;
    if(a===b||!valid(ax)||!valid(by))return fail('unverified');
    for(const o of orders){
      const x=o.needs[a]??0,y=o.needs[b]??0;
      if(!valid(x)||!valid(y)||!valid(sx+=x)||!valid(sy+=y))return fail('unverified');
      if(fixed.has(o.id)){locked.push(o.id);ax-=x;by-=y}
      else free.push({id:o.id,x,y});
    }
    const pair=(x,y)=>({[a]:Math.max(0,x-ax),[b]:Math.max(0,y-by)});
    const required=pair(0,0);
    if(free.length>200)return fail('budget');
    const dp=Array.from({length:free.length+1},()=>new Map());
    dp[0].set(0,{y:0});
    let states=1,steps=0,k=0;
    // 按张数倒序更新，避免本轮订单被再次选中。路径节点不可变，便于复原旧状态。
    for(const item of free){
      for(let j=++k;j>=1;j--){
        const dest=dp[j];
        for(const [x,prev] of dp[j-1]){
          if(++steps>(limits.steps??2000000))return fail('budget');
          const nx=x+item.x,y=prev.y+item.y,prior=dest.get(nx);
          if(prior&&prior.y<=y)continue;
          if(!prior&&++states>(limits.states??100000))return fail('budget');
          dest.set(nx,{y,id:item.id,prev});
        }
      }
    }
    // 恢复订单路径，固定组在前，其余组按日期和 ID 排列。
    function ids(node){
      const path=[];
      for(;node.prev;node=node.prev)path.push(node.id);
      return locked.concat(path.reverse());
    }
    // 实收和承诺分别从最大张数向下找。必保需求未满足时绝不移除必保单。
    function best(cap){
      if(!valid(cap[a])||!valid(cap[b]))return null;
      for(let j=k;j>=0;j--){
        let chosen=null,cost=Infinity;
        for(const [x,node] of dp[j]){
          if(x-ax<=cap[a]&&node.y-by<=cap[b]&&x<cost){chosen=node;cost=x}
        }
        if(chosen)return ids(chosen);
      }
      return null;
    }
    const routes=[];
    // 先抵库存再按两维排序，第一料相同时只留第二料最少的方案。
    const candidates=[...dp[Math.max(0,target-locked.length)]].map(([x,node])=>({extra:pair(x,node.y),node,x}));
    candidates.sort((u,v)=>u.extra[a]-v.extra[a]||u.extra[b]-v.extra[b]||u.x-v.x);
    let min=Infinity;
    for(const {extra,node} of candidates){
      if(extra[b]>=min)continue;
      if(routes.length>=64)return fail('budget');
      routes.push({extra,ids:ids(node)});min=extra[b];
    }
    return {status:'ok',routes,best,required,states,steps};
  }

  // 用全部组件和真实批次复算每条路线。验收数量与目标的假设补货严格分开。
  function evaluate(pool,base,constraints,evidence){
    const dp=solve(pool,base,constraints);
    if(dp.status!=='ok')return dp;
    const {required,states,steps}=dp;
    const skus=pool.shortages.map(c=>c.sku);
    const values=fn=>Object.fromEntries(skus.map(s=>[s,fn(s)]));
    const component=s=>evidence?.components?.find(c=>c.sku===s);
    if(skus.some(s=>!valid(component(s)?.received)||!valid(component(s)?.outstanding)))return fail('unverified');
    const received=values(s=>component(s).received);
    const promised=values(s=>received[s]+component(s).outstanding);
    const balance=extra=>values(s=>Math.max(0,extra[s]-received[s]));
    if(skus.some(s=>!valid(promised[s]+(pool.stock[s]||0))))return fail('unverified');
    // 分配器会继续尝试剩余整单。所有优先选中的订单都必须齐套且顺序不变。
    function replay(ids,extra){
      if(!ids)return null;
      try{
        const plan=C.allocate(pool,ids,extra);
        return ids.every((id,i)=>plan.ids[i]===id)?plan:null;
      }catch{return null}
    }
    const routes=dp.routes.map(({ids,extra})=>({extra,remaining:balance(extra),plan:replay(ids,extra)}));
    const actual=dp.best(received),future=dp.best(promised);
    const onHand=replay(actual,received),projected=replay(future,promised);
    if(routes.some(r=>!r.plan)||(actual&&!onHand)||(future&&!projected))return fail('unverified');
    // 只差一张单时逐单核查等量替代名单，锁单后再次计算，不替换配方。
    const protectedIds=new Set([...base.ids,...(constraints.pinnedIds||[])]);
    for(const r of routes){
      if(r.plan.count!==pool.openOrders-1)continue;
      r.alternatives=pool.orders.filter(o=>!protectedIds.has(o.id)&&
        pool.shortages.every(c=>c.gap-(o.needs[c.sku]||0)<=r.extra[c.sku])).map(o=>o.id);
    }
    return {status:'ok',routes,onHand,projected,required,missing:balance(required),received,promised,states,steps};
  }
  const api={solve,evaluate};
  if(typeof module!=='undefined')module.exports=api;
  else window.DualCoverage=api;
})();
