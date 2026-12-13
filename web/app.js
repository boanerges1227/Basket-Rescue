(function dispatchConsole() {
  'use strict';
  const main = document.querySelector('#workspace');
  let model;
  const execution = new Map();
  let selectedScenario = 'on-time';
  const escape = value => String(value ?? '').replace(/[&<>"']/g, ch => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[ch]));
  const key = encodeURIComponent;
  const sku = id => String(id).replace(/^BR-/, '').toLowerCase().replace(/-/g, ' ');
  const metrics = pairs => `<div class="stats">${pairs.map(([k,v])=>`<div class="metric"><span>${escape(k)}</span><strong>${escape(v)}</strong></div>`).join('')}</div>`;
  const facts = pairs => `<dl class="kv">${pairs.map(([k,v])=>`<dt>${escape(k)}</dt><dd>${escape(v)}</dd>`).join('')}</dl>`;
  const panel = (title, body) => `<section class="panel"><div class="panelhead"><h2>${escape(title)}</h2></div><div class="pad">${body}</div></section>`;
  const receiptLink = r => `<a class="btn primary" href="#/records/${key(r.reservationId)}">View receipt #${escape(r.reservationId)} →</a>`;
  const compareLink = r => `<a class="btn primary" href="#/orders/${key(r.orderId)}">Compare plans →</a>`;
  const heading = (title, desc) => `<div class="top"><div><h1>${escape(title)}</h1><p class="lead">${escape(desc)}</p></div><button data-refresh>↻ Refresh</button></div>`;
  const back = (href, text) => `<a class="back" href="${href}">← ${escape(text)}</a>`;
  const empty = text => `<p class="empty">${escape(text)}</p>`;

  // Add scenario-relative minutes to the stored clock without relying on the browser's time zone.
  function timeAt(clock, offset) {
    const match = / (\d\d):(\d\d)/.exec(clock);
    if (!match || !Number.isFinite(Number(offset))) return '—';
    const minutes = Number(match[1])*60 + Number(match[2]) + Number(offset);
    const day = Math.floor(minutes / 1440);
    const within = ((minutes % 1440) + 1440) % 1440;
    return `${String(Math.floor(within/60)).padStart(2,'0')}:${String(within%60).padStart(2,'0')}${day ? ` (${day>0?'+':''}${day}d)` : ''}`;
  }

  // Navigate between the operational queue, the shared-stock exercise and the contest inventory.
  // 在同一导航中切换缺料订单、共享库存和官方批次查询。
  function riskNavigation(active) {
    const sections = [['risks','Shortage alerts'],['risks/allocation','Shared-stock replay'],['risks/lots','CrunchCo lot finder']];
    return `<nav class="subnav" aria-label="Warehouse tools">${sections.map(([route,label]) =>
      `<a href="#/${route}" ${route === active ? 'aria-current="page"' : ''}>${label}</a>`).join('')}</nav>`;
  }

  // Render each open issue against the quantities frozen when the sales order was imported.
  function riskList() {
    const queue = model.risks.map(r => `<article class="item"><div class="spread"><a class="order" href="#/orders/${key(r.orderId)}">${escape(r.orderId)}</a><span class="tag warn">Open · Severity ${escape(r.severity)}</span></div>
      ${r.shortages.map(g=>`<p>${escape(g.warehouse)} · Short <strong>${escape(g.missing)} units</strong> of ${escape(sku(g.sku))}</p><progress aria-label="Available units out of required units" value="${Number(g.available)}" max="${Number(g.required)}"></progress><small class="quiet">${escape(g.available)} available / ${escape(g.required)} required</small>`).join('')}
      <div class="taskline"><span class="small">${escape(r.basketsOrdered)} baskets ordered</span>${compareLink(r)}</div></article>`).join('');
    const stock = model.stock;
    const stockPanel = stock ? panel('Source warehouse stock', `<h3>${escape(stock.warehouse)} · ${escape(sku(stock.sku))}</h3><p class="small">Current SCO inventory</p>${facts([['On hand',stock.onHand],['Reserved',stock.reserved],['Available to transfer',stock.onHand-stock.reserved]])}`) : '';
    return heading('Risk orders','Holiday basket orders with an open component shortage.') + riskNavigation('risks') +
      metrics([['Open risk orders',model.risks.length],['Baskets on risk orders',model.risks.reduce((n,r)=>n+r.basketsOrdered,0)],['Transfer receipts',model.receipts.length]]) +
      `<div class="grid"><section class="panel"><div class="panelhead"><h2>Shortage alerts</h2><span class="tag">${model.risks.length} open</span></div>${queue||empty('No open shortage alerts.')}</section><div>${stockPanel}${panel('Execution log',model.receipts.length?`<a href="#/records">Browse ${model.receipts.length} saved transfer receipt${model.receipts.length===1?'':'s'} →</a>`:'No transfers have been confirmed.')}</div></div>`;
  }

  // Render server-side strategy results, retaining the exact order and component allocations.
  // 按服务端分配顺序展示各订单的整单结果及组件来源。
  function allocationResults(replay, original) {
    const result = original ? replay.before : replay;
    const winner = result.recommendation === 'transfer' ? 'Transfer' : 'Wait';
    const makeRow = (label,a,b) => `<tr><th scope="row">${escape(label)}</th><td>${escape(a)}</td><td>${escape(b)}</td></tr>`;
    const scorecard = `<table class="data"><thead><tr><th>Measure</th><th>Wait</th><th>Transfer</th></tr></thead><tbody>${[
      makeRow('Whole orders on time',result.wait.wholeOrders,result.transfer.wholeOrders),
      makeRow('Baskets on fulfilled orders',result.wait.onTimeBaskets,result.transfer.onTimeBaskets),
      makeRow('Additional freight',`CNY ${result.wait.freightCNY}`,`CNY ${result.transfer.freightCNY}`)].join('')}</tbody></table>`;
    const detail = result.transfer.orders.map(order => {
      const parts = order.components.map(part =>
        `<tr><td>${escape(part.sku)}</td><td>${escape(part.required)}</td><td>${escape(part.fromLocal)}</td><td>${escape(part.fromSupplier)}</td><td>${escape(part.fromTransfer)}</td><td>${escape(part.allocated)}</td></tr>`).join('');
      return `<details class="item"><summary><strong>${escape(order.orderId)}</strong> · ${escape(order.baskets)} baskets · ${order.fulfilled ? 'Covered' : 'At risk'}</summary>
        <p>Priority ${escape(order.priority)} · latest assembly +${escape(order.latestAssemblyMinute)} min · ${escape(order.reason)}</p>
        <div class="scroll"><table class="data"><thead><tr><th>Component</th><th>Required</th><th>Local</th><th>Inbound</th><th>Transfer</th><th>Allocated</th></tr></thead><tbody>${parts}</tbody></table></div></details>`;
    }).join('');
    return `<section class="panel"><div class="panelhead"><h2>Strategy comparison</h2></div><div class="tabs">
      <button data-arrival="before" aria-pressed="${original}">Original ETA · +${escape(replay.expectedMinute)} min</button>
      <button data-arrival="after" aria-pressed="${!original}">Delayed ETA · +${escape(replay.revisedMinute)} min</button></div>
      <div class="scroll">${scorecard}</div><div class="pad"><strong>Recommendation · ${winner}</strong></div></section>
      <section class="panel"><div class="panelhead"><h2>Order allocation with transfer</h2></div>${detail}</section>
      ${panel('Supplier event',facts([['Scenario',replay.scenarioId],['Version',replay.version],['Event ID',replay.eventId],['History',replay.recorded?'Recorded':'Preview']]))}`;
  }

  // Update only the active view when a request finishes after a navigation or refresh.
  // 只更新发起请求的页面节点，避免旧响应覆盖当前视图。
  async function loadAllocation(target) {
    try {
      const response = await fetch('./allocation',{cache:'no-store'});
      if (!response.ok) throw Error('Unable to load shared stock.');
      const replay = await response.json();
      target.innerHTML = allocationResults(replay,false);
      target.addEventListener('click', event => {
        const control = event.target.closest('[data-arrival]');
        if (!control) return;
        target.innerHTML = allocationResults(replay,control.dataset.arrival==='before');
        target.querySelector('[aria-pressed="true"]')?.focus();
      });
    } catch {
      target.innerHTML = empty('Shared-stock inputs are unavailable. Check the installation and refresh.');
    }
  }

  // Look up an official inventory item using the same REST endpoint reviewers can call directly.
  // 使用与外部调用者相同的接口，按货品和日期查询可发批次。
  async function findLot(form) {
    const inputs = new FormData(form);
    const params = new URLSearchParams({item:String(inputs.get('item')).trim(),asOf:String(inputs.get('asOf'))});
    const output = form.parentElement.querySelector('[data-lot-result]');
    const url = './lots/next?' + params;
    form.querySelector('button').disabled = true;
    output.textContent = 'Checking eligible lots…';
    try {
      const response = await fetch(url,{cache:'no-store'});
      const result = await response.json();
      if (!response.ok) throw Error(result.error || 'Lookup failed.');
      const lot = result.lot;
      output.innerHTML = (lot ? panel('Next eligible lot',facts([['Item',result.item],['Lot',lot.lotId],
        ['Warehouse',lot.warehouse],['Available',`${lot.available} ${lot.unit}`],['Expires',lot.expiresOn],['Must expire after',result.cutoff]]))
        : panel('No eligible lot',`<p>No stocked lot for ${escape(result.item)} expires after ${escape(result.cutoff)}.</p>`))
        + `<a href="${escape(url)}" target="_blank" rel="noopener">Open JSON response ↗</a>`;
    } catch (error) {
      output.textContent = error.message;
    } finally {
      form.querySelector('button').disabled = false;
    }
  }

  // Keep the official snapshot date editable so warehouse staff can move the shipping horizon.
  // 默认以官方库存快照日为基准，允许调整查询日期。
  function lotView() {
    return heading('CrunchCo lot finder','Pick stock with more than three weeks of shelf life left.') +
      riskNavigation('risks/lots') + `<section class="panel"><div class="pad"><form id="lot-search" class="lookup">
      <label>Item ID<input name="item" value="PART004" maxlength="120" required></label>
      <label>As of<input type="date" name="asOf" value="2026-12-11" required></label><button class="primary">Find lot</button></form>
      <p class="small">Official CrunchCo inventory snapshot · December 11, 2026</p><div aria-live="polite" data-lot-result></div></div></section>`;
  }

  // Compare two strategies using the server's results for the selected hypothetical route.
  function orderView(id) {
    const r = model.risks.find(item=>item.orderId===id);
    const receipt = model.receipts.find(item=>item.orderId===id);
    if (!r && receipt) return back('#/risks','Risk orders') + heading(id,'Transfer execution') +
      panel('Saved transfer',`<p>${escape(receipt.stage)} · ${receipt.assembledUTC ? escape(receipt.basketsAssembled)+' baskets' : escape(receipt.quantity)+' transfer units'}</p>${receiptLink(receipt)}`);
    if (!r) return missing('Open risk order not found.');
    const s = r.scenarios.find(item=>item.scenario===selectedScenario) || r.scenarios[0];
    const intro = back('#/risks','Risk orders') + heading(r.orderId,'Order plan comparison · '+r.basketsOrdered+' baskets');
    const alert = panel('Open shortage',r.shortages.map(g=>`<p>${escape(g.warehouse)} needs <strong>${escape(g.missing)} more units</strong> of ${escape(sku(g.sku))}.</p>`).join('')+`<small class="id">SCO issue ${escape(r.issueId)}</small>`);
    const record = executionPanel(r, s, receipt);
    if (!s) return intro+alert+panel('Plan comparison','No dispatch scenario is configured for this order.')+record;
    const scenarioTitle = route => {
      const timing = route.transfer.arrivalMinutes <= route.latestAssemblyMinutes ? 'timely' : 'late';
      return `${route.transfer.freeAtB} boxes · ${timing}`;
    };
    const arrive = timeAt(model.clock,s.transfer.arrivalMinutes);
    const reason = {
      'rescues-order':`Transfer ${s.transfer.proposedBoxes} boxes. Arrival at ${arrive} covers the whole order for CNY ${s.transfer.freightCNY} in additional freight.`,
      'insufficient-quantity':`Wait. A transfer would prepare ${s.transfer.readyBaskets} of ${r.basketsOrdered} baskets; the order requires full delivery.`,
      'late-transfer':`Wait. Arrival at ${arrive} misses the ${timeAt(model.clock,s.latestAssemblyMinutes)} assembly deadline.`,
      'wait-sufficient':'Wait for the supplier. The whole order can be delivered on time.'
    }[s.reason] ?? s.reason;
    const comparisons = [['Baskets ready by deadline',s.wait.readyBaskets,s.transfer.readyBaskets],['Whole orders on time',s.wait.onTimeOrders,s.transfer.onTimeOrders],['Additional freight',`CNY ${s.wait.freightCNY}`,`CNY ${s.transfer.freightCNY}`],['Supply arrival',timeAt(model.clock,model.supplierArrival),arrive]];
    return intro + `<div class="grid"><div><section class="panel"><div class="panelhead"><div><h2>Dispatch scenarios</h2><p class="small">Compare options from the original planning snapshot.</p></div></div><div class="tabs" aria-label="Transfer scenarios">${r.scenarios.map(a=>`<button data-scenario="${escape(a.scenario)}" aria-pressed="${a===s}">${escape(scenarioTitle(a))}</button>`).join('')}</div><div class="scroll"><table class="data"><thead><tr><th>Measure</th><th>Wait for supply</th><th>Transfer from B</th></tr></thead><tbody>${comparisons.map(([k,a,b])=>`<tr><td>${escape(k)}</td><td>${escape(a)}</td><td><strong>${escape(b)}</strong></td></tr>`).join('')}</tbody></table></div><div class="pad"><div class="note"><strong>Recommendation</strong><br>${escape(reason)}</div></div></section>
    ${panel('Dispatch window',facts([['Latest assembly start',timeAt(model.clock,s.latestAssemblyMinutes)],['Carrier cutoff',timeAt(model.clock,model.cutoff)],['Scenario clock',model.clock]]))}</div><div>${alert}${record}</div></div>`;
  }

  // Keep historical scenarios separate from the live quote that can reserve stock.
  function executionPanel(order, scenario, storedReceipt) {
    const state = execution.get(order.orderId) || {};
    const receipt = storedReceipt || state.receipt;
    let body;
    if (receipt) {
      body = `<p><span class="tag good">${escape(receipt.stage)}</span></p><p>${escape(receipt.quantity)} units from ${escape(receipt.fromWarehouse)}.</p>${receiptLink(receipt)}`;
    } else if (!scenario || scenario.scenario !== 'on-time') {
      body = empty('Select the timely transfer scenario to request a live quote.');
    } else if (model.operatorOrder !== order.orderId) {
      body = `<p>Start a local operator session for this order and open its printed link.</p><code>./dispatch-session.py ${escape(order.orderId)}</code>`;
    } else {
      const q = state.quote;
      const quoted = q?.status === 'quoted';
      const action = quoted ? 'confirm' : 'quote';
      const label = quoted ? `Confirm reservation · ${q.quantity} boxes` : q ? 'Recalculate quote' : 'Calculate live quote';
      body = `<p>${escape(order.source)} · Confirmation at ${escape(timeAt(model.clock,order.confirmMinute))} on the scenario clock.</p>`;
      if (quoted) {
        body += facts([['Plan',q.planId],['Available now at quote',q.available],['Boxes to reserve',q.quantity],['Freight',`CNY ${q.freightCNY}`],['Latest departure',timeAt(model.clock,q.latestDepartureMinute)]]);
      } else if (q?.status === 'requote') {
        const why = {'stock-changed':'Source inventory changed.', 'cutoff-missed':'The departure deadline passed.', 'plan-changed':'The transfer plan changed.', 'route-changed':'The route changed.'};
        body += `<p role="status">${escape(why[q.reason] || 'The quote expired.')} ${q.available != null ? escape(q.available)+' boxes available. ' : ''}Recalculate before confirming.</p>`;
      } else if (q?.status === 'wait') {
        body += `<p role="status">Wait. ${escape(q.available)} boxes available. A transfer would not improve on-time whole orders.</p>`;
      }
      if (state.error) body += `<p role="alert">${escape(state.error)}</p>`;
      body += `<p><button class="primary" data-action="${action}" data-order="${escape(order.orderId)}" ${state.busy?'disabled':''}>${state.busy?'Checking SCO…':escape(label)}</button></p>`;
    }
    return panel('Transfer execution',body);
  }

  // Retain the plan on transport errors so retries use the same idempotent confirmation.
  async function submitAction(order, action, receiptId) {
    const state = execution.get(order) || {};
    if (state.busy || model.operatorOrder !== order) return;
    const plan = state.quote?.planId;
    const id = ['ship','receive','assemble','dispatch'].includes(action) ? receiptId : plan;
    if (action !== 'quote' && !id) return;
    execution.set(order,state);
    state.action = action;
    state.busy = true;
    state.error = '';
    render();
    try {
      const path = `./actions/${key(order)}/${action}` + (action !== 'quote' ? '/' + key(id) : '');
      const response = await fetch(path,{method:'POST',headers:{'X-Basket-Rescue':'dispatch'}});
      const result = await response.json();
      if (!response.ok) {
        state.error = result.error || 'SCO could not complete this action.';
        return;
      }
      if (result.reservationId) {
        state.receipt = result;
        const receipt = {...result, clock:model.clock};
        if (!model.receipts.some(r=>r.reservationId===receipt.reservationId)) model.receipts.unshift(receipt);
        await refresh();
      } else {
        state.quote = result;
      }
    } catch (error) {
      state.error = `Result unavailable. Retry the same action. ${error.message}`;
    } finally {
      state.busy = false;
      render();
    }
  }

  // Show inventory evidence and allow only the next transition on the authorized receipt.
  function movementPanel(r, risk) {
    const state = execution.get(r.orderId) || {};
    const rows = [];
    if (r.shippedUTC) {
      rows.push(['Shipped (UTC)',r.shippedUTC],['Source on hand',`${r.sourceAfter+r.quantity} → ${r.sourceAfter}`],
        ['Source reserved',`${r.sourceReservedAfter+r.quantity} → ${r.sourceReservedAfter}`]);
    }
    if (r.receivedUTC) rows.push(['Signed at destination (UTC)',r.receivedUTC],
      ['Destination on hand',`${r.destinationAfter-r.quantity} → ${r.destinationAfter}`]);
    if (r.issueStatus || risk) rows.push(['Shortage alert',r.issueStatus || 'open'],['SCO issue',r.issueId || risk.issueId]);
    let action, label;
    if (r.stage === 'Reserved') { action = 'ship'; label = `Ship ${r.quantity} boxes`; }
    if (r.stage === 'Shipped') { action = 'receive'; label = `Sign for ${r.quantity} boxes`; }
    if (r.stage === 'Received' && risk && !risk.shortages.length) {
      action = 'receive'; label = 'Refresh shortage alert';
    }
    let body = rows.length ? facts(rows) : '';
    if (state.error && ['ship','receive'].includes(state.action)) body += `<p role="alert">${escape(state.error)}</p>`;
    if (action) {
      body += model.operatorOrder === r.orderId
        ? `<p><button class="primary" data-action="${action}" data-order="${escape(r.orderId)}" data-receipt="${escape(r.reservationId)}" ${state.busy?'disabled':''}>${state.busy?'Posting…':escape(label)}</button></p>`
        : `<p>Open the operator session to post this movement.</p><code>./dispatch-session.py ${escape(r.orderId)}</code>`;
    }
    return panel('Shipment and receiving',body);
  }

  // Show the order-level quantities and carrier handoff separately from the incoming transfer.
  function orderShippingPanel(r) {
    if (!r.receivedUTC) return '';
    const state = execution.get(r.orderId) || {};
    const rows = [['Order quantity',`${r.basketsOrdered} baskets`]];
    if (r.assembledUTC) {
      rows.push(['Assembled',`${r.basketsAssembled} baskets`],['Assembly complete',timeAt(r.clock,r.assemblyEndMinute)]);
      for (const item of r.materials) rows.push([item.sku,`${item.used} boxes used · ${item.remaining} left`]);
    }
    rows.push([r.shipmentId ? 'Dispatched' : 'Scheduled dispatch',timeAt(r.clock,r.shipmentId ? r.dispatchMinute : model.dispatchMinute)],
      ['Carrier cutoff',timeAt(r.clock,r.shipmentId ? r.cutoffAtDispatch : model.cutoff)]);
    if (r.shipmentId) rows.push(['SCO sales shipment',r.shipmentId]);
    let body = facts(rows);
    if (state.error && ['assemble','dispatch'].includes(state.action)) body += `<p role="alert">${escape(state.error)}</p>`;
    if (!r.shipmentId) {
      const assembled = Boolean(r.assembledUTC);
      const action = assembled ? 'dispatch' : 'assemble';
      const label = assembled ? 'Dispatch order' : `Assemble ${r.basketsOrdered} baskets`;
      body += model.operatorOrder === r.orderId
        ? `<p><button class="primary" data-action="${action}" data-order="${escape(r.orderId)}" data-receipt="${escape(r.reservationId)}" ${state.busy?'disabled':''}>${state.busy?'Posting…':escape(label)}</button></p>`
        : `<p>Open the operator session to ${action} this order.</p><code>./dispatch-session.py ${escape(r.orderId)}</code>`;
    }
    return panel('Basket assembly and order dispatch',body);
  }

  // Open receipts by their persisted IDs so refreshing or sharing a deep link preserves the selection.
  function recordsView(id) {
    const links = model.receipts.map(r=>`<article class="item"><div class="spread"><strong class="order">${escape(r.orderId)}</strong><span class="tag good">${escape(r.stage)}</span></div><p>${escape(r.fromWarehouse)} → ${escape(r.toWarehouse)} · ${escape(r.quantity)} units</p>${receiptLink(r)}</article>`).join('');
    if (!id) return heading('Execution log','Confirmed warehouse reservations and their dispatch decisions.')+`<section class="panel"><div class="panelhead"><h2>Transfer receipts</h2><span class="tag">${model.receipts.length} saved</span></div>${links||empty('No confirmed transfers yet.')}</section>`;
    const r = model.receipts.find(item=>String(item.reservationId)===id);
    if (!r) return missing('Transfer receipt not found.');
    const risk = model.risks.find(item=>item.orderId===r.orderId);
    return back('#/records','Execution log')+heading('Transfer receipt #'+r.reservationId,`${r.orderId} · Plan ${r.planId} · ${r.sku}`)+
      metrics([['Transfer quantity',r.quantity],['Additional freight',`CNY ${r.freightCNY}`],['Execution status',r.stage]])+
      `<div class="grid"><div>${orderShippingPanel(r)}${movementPanel(r,risk)}<section class="panel receipt"><div class="panelhead"><h2>Reservation details</h2><span class="tag good">Confirmed</span></div><div class="pad">${facts([['From warehouse',r.fromWarehouse],['To warehouse',r.toWarehouse],['Reserved before',r.reservedBefore],['Reserved after',r.reservedAfter],['Recorded at (UTC)',r.recordedUTC]])}</div></section>${panel('Recorded decision',`<p class="reason">${escape(r.note)}</p>`)}</div><div>${panel('Scenario timeline',`<ol class="timeline">${[[r.confirmedMinute,'Reservation confirmed'],[r.latestDepartureMinute,'Latest departure'],[r.arrivalMinute,'Expected arrival at A']].map(([t,l])=>`<li><time>${escape(timeAt(r.clock,t))}</time>${escape(l)}</li>`).join('')}</ol><p class="small">${escape(r.clock)}</p>`)}${risk?panel('Related risk order',`<p class="order">${escape(risk.orderId)}</p>${compareLink(risk)}`):''}</div></div>`;
  }

  // Keep missing and closed records recoverable through ordinary browser navigation.
  function missing(message) { return back('#/risks','Risk orders')+panel('Record unavailable',escape(message)); }

  // Resolve only known routes and use escaped data for every database-sourced label.
  function render() {
    if (!model) return;
    const [page,id] = location.hash.slice(2).split('/');
    const section = page || 'risks';
    let orderKey;
    try { orderKey=decodeURIComponent(id||''); } catch { main.innerHTML=missing('Invalid link.'); return; }
    document.querySelectorAll('nav a').forEach(a=>a.removeAttribute('aria-current'));
    document.querySelector(section==='records'?'#record-nav':'#risk-nav').setAttribute('aria-current','page');
    if (section==='risks' && orderKey==='allocation') {
      main.innerHTML=heading('Shared-stock replay','Compare whole-order allocations before and after a supplier delay.') +
        riskNavigation('risks/allocation') + '<div id="allocation-result">Loading allocation…</div>';
      loadAllocation(main.querySelector('#allocation-result'));
    } else if (section==='risks' && orderKey==='lots') {
      main.innerHTML=lotView();
      const form=main.querySelector('#lot-search');
      form.addEventListener('submit',event=>{ event.preventDefault(); findLot(form); });
      findLot(form);
    } else {
      main.innerHTML = section==='records'?recordsView(orderKey):section==='orders'?orderView(orderKey):section==='risks'?riskList():missing('Unknown page.');
    }
    document.title=`${main.querySelector('h1')?.textContent || 'Dispatch console'} · Basket Rescue`;
  }

  // Read a fresh SCO projection on load and on explicit refresh.
  async function refresh() {
    const button=main.querySelector('[data-refresh]');
    if (button) button.disabled=true;
    try {
      const response=await fetch('./data',{cache:'no-store'});
      if (!response.ok) throw Error('SCO unavailable');
      model=await response.json();
      render();
    } catch {
      model=null;
      main.innerHTML=panel('Unable to load SCO data','<p>Check that the SCO instance and gateway are running.</p><button data-refresh>Retry</button>');
    }
  }

  main.addEventListener('click',event=>{
    const button=event.target.closest('button');
    if (!button) return;
    if (button.hasAttribute('data-refresh')) refresh();
    else if (button.dataset.action) submitAction(button.dataset.order,button.dataset.action,button.dataset.receipt);
    else if (button.dataset.scenario) {
      selectedScenario=button.dataset.scenario;
      render();
      main.querySelector('.tabs [aria-pressed="true"]')?.focus();
    }
  });
  window.addEventListener('hashchange',()=>{ selectedScenario='on-time'; render(); window.scrollTo(0,0); });
  refresh();
})();
