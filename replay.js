// Guest-only transport for the static site. 只读取演练快照，不连接操作员服务。
(() => {
  'use strict';
  const cache = new Map();
  const get = (object, key) => Object.hasOwn(object,key) ? object[key] : undefined;

  // Load only the projections used by the current view. 按需缓存各页面数据。
  async function load(name) {
    if (!cache.has(name)) {
      cache.set(name,fetch('./'+name+'.json').then(r => {
        if (!r.ok) throw Error(name);
        return r.json();
      }).catch(error => {cache.delete(name); throw error;}));
    }
    return cache.get(name);
  }

  // Apply the live planner's freight limit to each precomputed allocation. 按真实运费过滤已计算的候选方案。
  async function rescue(q) {
    const original = get(await load('plans'),q.get('pinned') || '');
    if (!original || q.has('benchmark')) return;
    const result = structuredClone(original);
    if (!q.get('budget')) return result;
    if (!/^(0|[1-9][0-9]{0,8})$/.test(q.get('budget'))) return;
    result.budget = Number(q.get('budget'));
    for (const plan of result.candidates) {
      plan.budgetCNY = result.budget;
      if (plan.freightCNY > result.budget) {
        plan.eligible = false;
        plan.reasonCode = plan.reasonCode === 'pinned' ? 'pinned-budget' : 'budget';
        plan.reason = ((plan.reason || '') + ' Freight ' + plan.freightCNY + ' CNY exceeds budget ' + result.budget + ' CNY.').trim();
      }
    }
    const ranked = result.candidates.filter(p=>p.eligible)
      .sort((a,b)=>b.wholeOrders-a.wholeOrders || a.freightCNY-b.freightCNY);
    result.recommended = ranked[0]?.strategy || '';
    return result;
  }

  // Re-evaluate shelf life against unmodified CrunchCo rows. 按日期和批次顺序重新检查严格大于 21 天的条件。
  async function lot(q) {
    const item = q.get('item'), asOf = q.get('asOf') || '2026-12-11';
    const inventory = get(await load('inventory'),item);
    if (!inventory) return;
    const day = Date.parse(asOf+'T00:00:00Z');
    if (!Number.isFinite(day) || new Date(day).toISOString().slice(0,10) !== asOf) return;
    const cutoff = new Date(day + 21*86400000).toISOString().slice(0,10);
    const result = {item,asOf,cutoff,catalog:await load('catalog'),lot:null,skipped:[]};
    for (const row of inventory) {
      const {expiresAt,...summary} = row;
      if (row.expiresOn <= cutoff || !row.available) result.skipped.push({...summary,reason:row.expiresOn<asOf?'expired':row.expiresOn <= cutoff?'short-life':'no-stock'});
      else if (!result.lot) result.lot=row;
    }
    return result;
  }

  // Dispatch only allowlisted read operations. 仅允许已发布的只读请求，检查采购单归属。
  async function project(route,q) {
    const key=q.get('key') || '', order=q.get('order') || '';
    if (route === './openapi.json') {
      const spec = structuredClone(await load('openapi'));
      for (const path in spec.paths) if (path.includes('{id}')) delete spec.paths[path];
      return spec;
    }
    if (route === './lots/next') return lot(q);
    if (route === './inbound.json') return load('inbound');
    if (route === './sales.json') return load('sales');
    if (route === './rescue') return rescue(q);
    if (route === './forecast-data') return load('forecast');
    if (route === './suppliers') {
      const group = get(await load('suppliers'),q.get('supplier') || '');
      if (!order) return group;
      if (group?.orders?.some(o=>o.order===order)) return get(await load('details'),order);
      return;
    }
    const views=await load('views');
    if (route === './lifecycle') return get(views,'lifecycle/'+order);
    if (route === './allocation') return views.allocation;
    if (route !== './data' || q.get('after')) return;
    const view=q.get('view') || 'home';
    if (view === 'command') return get(views,'command/'+(q.get('filter') || 'all')+'/'+key);
    if (view === 'orders') return get(views,'orders/'+key);
    if (['warehouse','home','risks','records'].includes(view)) return views[view];
  }

  // Preserve the browser client's response contract. 未收录的查询明确返回错误，禁止提交写请求。
  window.readSample = async (url,options={}) => {
    if ((options.method || 'GET') !== 'GET') return Response.json({error:'Read-only demo'},{status:405});
    const [route,query]=url.split('?');
    const result=await project(route,new URLSearchParams(query));
    return result ? Response.json(result) : Response.json({error:BasketI18n.lang==='zh-CN'?'演练样本不含此查询。':'Outside the demo sample.'},{status:404});
  };
  BasketI18n.add({'Read-only SCO replay':'SCO 只读回放','Multi-order rescue':'多单联动救援',
    'Review suppliers':'查看供应商','API explorer':'接口查询'});
})();
