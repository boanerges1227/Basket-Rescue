(function dispatchConsole() {
  'use strict';
  const main = document.querySelector('#workspace');
  let model;
  const execution = new Map();
  let selectedScenario = 'on-time';
  const escape = value => String(value ?? '').replace(/[&<>"']/g, ch => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[ch]));
  const key = encodeURIComponent;
  // Use short labels for built-in components and retain the original SKU for other items.
  const literal = value => `<span translate="no">${escape(value)}</span>`;
  const skuNames = new Map([['BR-CHOCOLATE','chocolate'],['BR-TEA','tea'],['BR-RIBBON','ribbon'],['BR-LOT-PART004','lot part004']]);
  const skuLabel = id => skuNames.has(id) ? `<span>${skuNames.get(id)}</span>` : literal(id);
  const metrics = pairs => `<div class="stats">${pairs.map(([k,v])=>`<div class="metric"><span>${escape(k)}</span><strong>${escape(v)}</strong></div>`).join('')}</div>`;
  // Keep native identifiers and operator input unchanged while translating field and status labels.
  const facts = pairs => `<dl class="kv">${pairs.map(([k,v,verbatim])=>`<dt>${escape(k)}</dt><dd${verbatim ? ' translate="no"' : ''}>${escape(v)}</dd>`).join('')}</dl>`;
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
  // Share navigation between shortages, stock allocation and official lots.
  function riskNavigation(active) {
    const sections = [['risks','Shortage alerts'],['risks/allocation','Shared-stock replay']];
    return `<nav class="subnav" aria-label="Warehouse tools">${sections.map(([route,label]) =>
      `<a href="#/${route}" ${route === active ? 'aria-current="page"' : ''}>${label}</a>`).join('')}</nav>`;
  }

  // Render each open issue against the quantities frozen when the sales order was imported.
  function riskList() {
    const queue = model.risks.map(r => `<article class="item"><div class="spread"><a class="order" translate="no" href="#/orders/${key(r.orderId)}">${escape(r.orderId)}</a><span class="tag warn">Open · Severity ${escape(r.severity)}</span></div>
      ${r.shortages.map(g=>`<p>${literal(g.warehouse)} · <span>Short</span> <strong>${escape(g.missing)} units</strong> of ${skuLabel(g.sku)}</p><progress aria-label="Available units out of required units" value="${Number(g.available)}" max="${Number(g.required)}"></progress><small class="quiet">${escape(g.available)} available / ${escape(g.required)} required</small>`).join('')}
      <div class="taskline"><span class="small">${escape(r.basketsOrdered)} baskets ordered</span>${compareLink(r)}</div></article>`).join('');
    const stock = model.stock;
    const stockPanel = stock ? panel('Source warehouse stock', `<h3>${literal(stock.warehouse)} · ${skuLabel(stock.sku)}</h3><p class="small">Current SCO inventory</p>${facts([['On hand',stock.onHand],['Reserved',stock.reserved],['Available to transfer',stock.onHand-stock.reserved]])}`) : '';
    return heading('Risk orders','Holiday basket orders with an open component shortage.') + riskNavigation('risks') +
      metrics([['Open risk orders',model.openOrders],['Baskets on this page',model.risks.reduce((n,r)=>n+r.basketsOrdered,0)],['Orders shipped by cutoff',model.savedOrders]]) +
      `<div class="grid"><section class="panel"><div class="panelhead"><h2>Shortage alerts</h2><span class="tag">${model.openOrders} open</span></div>${queue||empty('No open shortage alerts.')}</section><div>${stockPanel}${panel('Execution log',model.receiptCount?`<a href="#/records">Browse ${model.receiptCount} saved transfer receipt${model.receiptCount===1?'':'s'} →</a>`:'No transfers have been confirmed.')}</div></div>`;
  }

  // Render server-side strategy results, retaining the exact order and component allocations.
  // Render orders in allocation order with whole-order outcomes and component sources.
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
        `<tr><td translate="no">${escape(part.sku)}</td><td>${escape(part.required)}</td><td>${escape(part.fromLocal)}</td><td>${escape(part.fromSupplier)}</td><td>${escape(part.fromTransfer)}</td><td>${escape(part.allocated)}</td></tr>`).join('');
      return `<details class="item"><summary><strong translate="no">${escape(order.orderId)}</strong> · <span>${escape(order.baskets)} baskets</span> · <span> ${order.fulfilled ? 'Covered' : 'At risk'}</span></summary>
        <p><span>Priority ${escape(order.priority)}</span> · <span>latest assembly +${escape(order.latestAssemblyMinute)} min</span> · <span>${escape(order.reason)}</span></p>
        <div class="scroll"><table class="data"><thead><tr><th>Component</th><th>Required</th><th>Local</th><th>Inbound</th><th>Transfer</th><th>Allocated</th></tr></thead><tbody>${parts}</tbody></table></div></details>`;
    }).join('');
    return `<section class="panel"><div class="panelhead"><h2>Strategy comparison</h2></div><div class="tabs">
      <button data-arrival="before" aria-pressed="${original}">Original ETA · +${escape(replay.expectedMinute)} min</button>
      <button data-arrival="after" aria-pressed="${!original}">Delayed ETA · +${escape(replay.revisedMinute)} min</button></div>
      <div class="scroll">${scorecard}</div><div class="pad"><strong>Recommendation · ${winner}</strong></div></section>
      <section class="panel"><div class="panelhead"><h2>Order allocation with transfer</h2></div>${detail}</section>
      ${panel('Supplier event',facts([['Scenario',replay.scenarioId,true],['Version',replay.version],['Event ID',replay.eventId,true],['History',replay.recorded?'Recorded':'Preview']]))}`;
  }

  // Update only the active view when a request finishes after a navigation or refresh.
  // Update only the requesting DOM node so a stale response cannot replace a newer view.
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

  const lotReasons = {
    'expired':'Already expired', 'short-life':'21 days or less remaining',
    'reserved':'Fully reserved', 'no-stock':'No stock on hand',
    'unit-mismatch':'Reservation unit differs', 'invalid-date':'Invalid expiration date',
    'invalid-reservation':'Invalid reservation'
  };

  // Show the selection and exclusions from the same dated query. Keep lot identifiers traceable.
  // Show eligible lots and exclusions together with their original identifiers.
  function lotDecision(result) {
    const lot = result.lot;
    const pick = lot ? panel('Next eligible lot',
      `<p class="pick-qty"><strong>${escape(lot.available)}</strong> ${escape(lot.unit)}</p>` +
      facts([['Expires',lot.expiresOn],['Warehouse',lot.warehouse,true],['Lot ID',lot.lotId,true]]))
      : panel('No eligible lot',`<p>No stocked lot qualifies for ${escape(result.item)} on ${escape(result.asOf)}.</p>`);
    const skipped = result.skipped || [];
    const rows = skipped.map(entry => `<tr><td>${escape(entry.expiresOn || '—')}<small class="id" translate="no">${escape(entry.lotId)}</small></td>
      <td>${escape(entry.available)} ${escape(entry.unit)}</td><td>${escape(lotReasons[entry.reason] || entry.reason)}</td></tr>`).join('');
    return `<div class="lot-grid"><div>${pick}</div><section class="panel"><div class="panelhead"><h2>Skipped lots</h2><span class="tag">${skipped.length}</span></div>
      ${rows ? '<div class="scroll"><table class="data"><thead><tr><th>Expiry / lot ID</th><th>Free stock</th><th>Reason</th></tr></thead><tbody>'+rows+'</tbody></table></div>' : empty('No lots were skipped.')}
      </section></div>`;
  }

  // Keep lookup choices across navigation; stale requests may only update their original form.
  // Resolve a catalog item or custom SKU while discarding superseded search results.
  let catalog = [];
  let lotSelection = {item:'PART004',asOf:'2026-12-11',custom:false};
  function productOptions() {
    const options = catalog.length ? catalog : [{item:'PART004',name:'Gingerbread Cookies'}];
    return options.map(p => `<option value="${escape(p.item)}" ${!lotSelection.custom && p.item===lotSelection.item?'selected':''}>${escape(p.name)} (${escape(p.item)})</option>`).join('') +
      `<option value="" ${lotSelection.custom?'selected':''}>Enter another item ID…</option>`;
  }

  // Show the latest isolated warehouse balances against the fixed packing date.
  // Use the packing date to compare the warehouse's eligible balance with the outstanding order quantity.
  function shelfOrderCard(order, link) {
    if (!order) return '';
    const receipt = model.receipts.find(r=>r.orderId===order.orderId);
    return panel('Shelf-life check · '+order.orderId,
      `<p class="small"><span>Packing date ${escape(order.asOf)}</span> · ${literal(order.warehouse)}. <span>Current balances in copied CrunchCo lots, including simulated transfers.</span></p>`+
      facts([['On hand',order.onHand],['Excluded from packing',order.excluded],['Eligible for packing',order.eligible],['Order requires',order.required],['Already consumed',order.consumed],['Still short',order.shortfall]])+
      (link ? `<p>${receipt ? receiptLink(receipt) : `<a class="btn primary" href="#/orders/${key(order.orderId)}">Compare rescue plans →</a>`}</p>` : ''));
  }

  // Populate the official product selector from the response to the first lookup.
  // Build the picker from the server catalog and accept manually entered item IDs.
  async function findLot(form) {
    const select = form.elements.product;
    const item = select.value || form.elements.namedItem('item').value.trim();
    const asOf = form.elements.asOf.value;
    lotSelection = {item,asOf,custom:!select.value};
    const stamp = String(Number(form.dataset.request || 0)+1);
    form.dataset.request = stamp;
    const output = main.querySelector('[data-lot-result]');
    const url = './lots/next?' + new URLSearchParams({item,asOf});
    output.textContent = 'Checking eligible lots…';
    try {
      const response = await fetch(url,{cache:'no-store'});
      const result = await response.json();
      if (!form.isConnected || form.dataset.request !== stamp) return;
      if (!response.ok) throw Error(result.error || 'Lookup failed.');
      catalog = result.catalog || [];
      select.innerHTML = productOptions();
      output.innerHTML = `<p class="small">Packing date ${escape(result.asOf)} · Stock must expire after <strong>${escape(result.cutoff)}</strong>. <a href="${escape(url)}" target="_blank" rel="noopener">View API response ↗</a></p>` +
        lotDecision(result) + (model.shelfOrder?.item===item && model.shelfOrder.asOf===asOf ? shelfOrderCard(model.shelfOrder,true) : '');
    } catch (error) {
      if (form.dataset.request===stamp) output.textContent = error.message;
    }
  }

  // Open on the warehouse pick decision with navigation to the linked order and receipt.
  // Show the picking decision and links to the underlying order or receipt.
  function lotView() {
    return heading('CrunchCo lot finder','Choose a product to find the earliest stocked lot with more than 21 days of shelf life.') +
      `<section class="panel"><div class="pad"><form id="lot-search" class="lookup">
      <label>Product<select name="product" aria-label="Product">${productOptions()}</select></label>
      <label data-custom-item ${lotSelection.custom?'':'hidden'}>Item ID<input name="item" maxlength="100" value="${escape(lotSelection.custom ? lotSelection.item : '')}" ${lotSelection.custom?'required':''}></label>
      <label>Packing date<input type="date" name="asOf" value="${escape(lotSelection.asOf)}" required></label><button class="primary">Find lot</button></form>
      <p class="small">Official CrunchCo inventory snapshot · December 11, 2026</p></div></section><div aria-live="polite" data-lot-result></div>`;
  }

  // Keep the commercial unit of the original order when displaying warehouse actions.
  // The official gingerbread item uses individual units and the original synthetic orders use boxes.
  function movementUnit(orderId) {
    return model.shelfOrder?.orderId===orderId ? 'units' : 'boxes';
  }

  // Surface the actual FEFO debits saved in the assembly transaction.
  // Show expiry sequence and remaining quantities from the picks saved at assembly.
  function batchTrace(receipt) {
    if (!receipt.sourceLotId) return '';
    const source = facts([['Transferred lot',receipt.sourceLotId,true],['Transfer lot expiry',receipt.sourceLotExpiresAt]]);
    const picks = receipt.lotPicks || [];
    const rows = picks.map(p => `<tr><td>${escape(p.expiresAt)}<small class="id" translate="no">${escape(p.lotId)}</small></td><td>${escape(p.quantity)}</td><td>${escape(p.remaining)}</td></tr>`).join('');
    return panel('Lot trace', source + (rows ? `<h3 class="trace-title">Assembly picks · earliest expiry first</h3><div class="scroll"><table class="data">
      <thead><tr><th scope="col">Expiry / picked lot</th><th scope="col">Used</th><th scope="col">Left</th></tr></thead><tbody>${rows}</tbody></table></div>` : ''));
  }

  // Compare two strategies using the server's results for the selected hypothetical route.
  function orderView(id) {
    const r = model.risks.find(item=>item.orderId===id);
    const unit = movementUnit(id);
    const receipt = model.receipts.find(item=>item.orderId===id);
    if (decisionContext() && !/^[a-f0-9]{64}$/.test(decisionContext())) return missing('Invalid link.');
    if (!r && receipt) return back('#/risks','Risk orders') + heading(id,'Transfer execution') +
      (model.shelfOrder?.orderId===id ? shelfOrderCard(model.shelfOrder,false) : '') + panel('Saved transfer',`<p>${escape(receipt.stage)} · ${receipt.assembledUTC ? escape(receipt.basketsAssembled)+' baskets' : escape(receipt.quantity)+' transfer units'}</p>${receiptLink(receipt)}`);
    if (!r) return missing('Open risk order not found.');
    const s = r.scenarios.find(item=>item.scenario===selectedScenario) || r.scenarios[0];
    const intro = back('#/risks','Risk orders') + heading(r.orderId,'Order plan comparison · '+r.basketsOrdered+' baskets');
    const alert = panel('Open shortage',r.shortages.map(g=>`<p>${literal(g.warehouse)} <span>needs</span> <strong>${escape(g.missing)} more units</strong> of ${skuLabel(g.sku)}.</p>`).join('')+`<small class="id">SCO issue ${escape(r.issueId)}</small>`);
    const shelf = model.shelfOrder?.orderId===id ? shelfOrderCard(model.shelfOrder,false) : '';
    const record = executionPanel(r, s, receipt);
    if (!s) return intro+alert+panel('Plan comparison','No dispatch scenario is configured for this order.')+record;
    const scenarioTitle = route => {
      const timing = route.transfer.arrivalMinutes <= route.latestAssemblyMinutes ? 'timely' : 'late';
      return `${route.transfer.freeAtB} ${unit} · ${timing}`;
    };
    const clock = r.clock || model.clock;
    const arrive = timeAt(clock,s.transfer.arrivalMinutes);
    const reason = {
      'rescues-order':`Transfer ${s.transfer.proposedBoxes} ${unit}. Arrival at ${arrive} covers the whole order for CNY ${s.transfer.freightCNY} in additional freight.`,
      'insufficient-quantity':`Wait. A transfer would prepare ${s.transfer.readyBaskets} of ${r.basketsOrdered} baskets; the order requires full delivery.`,
      'late-transfer':`Wait. Arrival at ${arrive} misses the ${timeAt(clock,s.latestAssemblyMinutes)} assembly deadline.`,
      'wait-sufficient':'Wait for the supplier. The whole order can be delivered on time.'
    }[s.reason] ?? s.reason;
    const comparisons = [['Baskets ready by deadline',s.wait.readyBaskets,s.transfer.readyBaskets],['Whole orders on time',s.wait.onTimeOrders,s.transfer.onTimeOrders],['Additional freight',`CNY ${s.wait.freightCNY}`,`CNY ${s.transfer.freightCNY}`],['Supply arrival',timeAt(clock,model.supplierArrival),arrive]];
    return intro + `<div class="grid"><div><section class="panel"><div class="panelhead"><div><h2>Dispatch scenarios</h2><p class="small">Compare options from the original planning snapshot.</p></div></div><div class="tabs" aria-label="Transfer scenarios">${r.scenarios.map(a=>`<button data-scenario="${escape(a.scenario)}" aria-pressed="${a===s}">${escape(scenarioTitle(a))}</button>`).join('')}</div><div class="scroll"><table class="data"><thead><tr><th>Measure</th><th>Wait for supply</th><th>Transfer from B</th></tr></thead><tbody>${comparisons.map(([k,a,b])=>`<tr><td>${escape(k)}</td><td>${escape(a)}</td><td><strong>${escape(b)}</strong></td></tr>`).join('')}</tbody></table></div><div class="pad"><div class="note"><strong>Recommendation</strong><br>${escape(reason)}</div></div></section>
    ${panel('Dispatch window',facts([['Latest assembly start',timeAt(clock,s.latestAssemblyMinutes)],['Carrier cutoff',timeAt(clock,model.cutoff)],['Scenario clock',clock]]))}</div><div>${shelf}${alert}${record}</div></div>`;
  }

  // Tie quote and confirmation to the selected snapshot so a different decision gets a fresh quote.
  function decisionContext() {
    return location.hash.startsWith('#/orders/') ? new URLSearchParams(location.hash.split('?')[1] || '').get('decision') || '' : '';
  }

  // Cache independent quotes separately from batch decisions and read posted receipts from SCO.
  function executionKey(order) {
    const decision = decisionContext();
    return decision ? order + '/' + decision : order;
  }

  // Keep historical scenarios separate from the live quote that can reserve stock.
  function executionPanel(order, scenario, storedReceipt) {
    const unit = movementUnit(order.orderId);
    const clock = order.clock || model.clock;
    const state = execution.get(executionKey(order.orderId)) || {};
    const receipt = storedReceipt || state.receipt;
    let body;
    if (receipt) {
      body = `<p><span class="tag good">${escape(receipt.stage)}</span></p><p>${escape(receipt.quantity)} units from ${escape(receipt.fromWarehouse)}.</p>${receiptLink(receipt)}`;
    } else if (!scenario || scenario.scenario !== 'on-time') {
      body = empty('Select the timely transfer scenario to request a live quote.');
    } else if (model.operatorOrder !== order.orderId) {
      body = `<p>Start a local operator session for this order and open its printed link.</p><code>./dispatch-session.py ${escape(order.orderId)}${decisionContext() ? ' --decision ' + escape(decisionContext()) : ''}</code>`;
    } else {
      const q = state.quote;
      const quoted = q?.status === 'quoted';
      const action = quoted ? 'confirm' : 'quote';
      const label = quoted ? `Confirm reservation · ${q.quantity} ${unit}` : q ? 'Recalculate quote' : 'Calculate live quote';
      body = `<p>${escape(order.source)} · Confirmation at ${escape(timeAt(clock,order.confirmMinute))} on the scenario clock.</p>`;
      if (quoted) {
        body += facts([['Plan',q.planId],['Available now at quote',q.available],['Quantity to reserve',q.quantity],['Freight',`CNY ${q.freightCNY}`],['Latest departure',timeAt(clock,q.latestDepartureMinute)]]);
      } else if (q?.status === 'requote' && q.reason === 'decision-changed') {
        return panel('Transfer execution','<p role="status">The saved rescue inputs changed.</p><a class="btn" href="#/rescue">Recalculate plans</a>');
      } else if (q?.status === 'requote') {
        const why = {'stock-changed':'The inventory used for this quote has changed.', 'cutoff-missed':'The departure deadline passed.', 'plan-changed':'The transfer plan changed.', 'route-changed':'The route changed.'};
        body += `<p role="status">${escape(why[q.reason] || 'The quote expired.')} ${q.available != null ? escape(q.available)+' '+unit+' available. ' : ''}Recalculate before confirming.</p>`;
      } else if (q?.status === 'wait') {
        body += `<p role="status">Wait. ${escape(q.available)} ${unit} available. A transfer would not improve on-time whole orders.</p>`;
      }
      if (state.error) body += `<p role="alert">${escape(state.error)}</p>`;
      body += `<p><button class="primary" data-action="${action}" data-order="${escape(order.orderId)}" ${state.busy?'disabled':''}>${state.busy?'Checking SCO…':escape(label)}</button></p>`;
    }
    return panel('Transfer execution',body);
  }

  // Retain the plan on transport errors so retries use the same idempotent confirmation.
  async function submitAction(order, action, receiptId) {
    const state = execution.get(executionKey(order)) || {};
    if (state.busy || model.operatorOrder !== order) return;
    const plan = state.quote?.planId;
    const id = ['ship','receive','assemble','dispatch'].includes(action) ? receiptId : plan;
    if (action !== 'quote' && !id) return;
    execution.set(executionKey(order),state);
    state.action = action;
    state.busy = true;
    state.error = '';
    render();
    try {
      const path = `./actions/${key(order)}/${action}` + (action !== 'quote' ? '/' + key(id) : '');
      const headers = {'X-Basket-Rescue':'dispatch'};
      if ((action==='quote' || action==='confirm') && decisionContext()) headers['X-Basket-Decision'] = decisionContext();
      const response = await fetch(path,{method:'POST',headers});
      const result = await response.json();
      if (!response.ok) {
        if (result.status === 'requote') state.quote = result;
        else state.error = result.error || 'SCO could not complete this action.';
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
    const state = execution.get(executionKey(r.orderId)) || {};
    const rows = [];
    if (r.shippedUTC) {
      rows.push(['Shipped (UTC)',r.shippedUTC],['Source on hand',`${r.sourceAfter+r.quantity} → ${r.sourceAfter}`],
        ['Source reserved',`${r.sourceReservedAfter+r.quantity} → ${r.sourceReservedAfter}`]);
    }
    if (r.receivedUTC) rows.push(['Signed at destination (UTC)',r.receivedUTC],
      [r.sourceLotId ? 'Receiving lot on hand' : 'Destination on hand',`${r.destinationAfter-r.quantity} → ${r.destinationAfter}`]);
    if (r.issueStatus || risk) rows.push(['Shortage alert',r.issueStatus || 'open'],['SCO issue',r.issueId || risk.issueId]);
    let action, label;
    if (r.stage === 'Reserved') { action = 'ship'; label = `Ship ${r.quantity} ${movementUnit(r.orderId)}`; }
    if (r.stage === 'Shipped') { action = 'receive'; label = `Sign for ${r.quantity} ${movementUnit(r.orderId)}`; }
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
    const state = execution.get(executionKey(r.orderId)) || {};
    const rows = [['Order quantity',`${r.basketsOrdered} baskets`]];
    if (r.assembledUTC) {
      rows.push(['Assembled',`${r.basketsAssembled} baskets`],['Assembly complete',timeAt(r.clock,r.assemblyEndMinute)]);
      for (const item of r.materials) rows.push([item.sku,`${item.used} ${movementUnit(r.orderId)} used · ${item.remaining} left`]);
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
    const links = model.receipts.map(r=>`<article class="item"><div class="spread"><strong class="order" translate="no">${escape(r.orderId)}</strong><span class="tag good">${escape(r.stage)}</span></div><p>${escape(r.fromWarehouse)} → ${escape(r.toWarehouse)} · ${escape(r.quantity)} units</p>${receiptLink(r)}</article>`).join('');
    if (!id) return heading('Execution log','Confirmed warehouse reservations and their dispatch decisions.')+`<section class="panel"><div class="panelhead"><h2>Transfer receipts</h2><span class="tag">${model.receiptCount} saved</span></div>${links||empty('No confirmed transfers yet.')}</section>`;
    const r = model.receipts.find(item=>String(item.reservationId)===id);
    if (!r) return missing('Transfer receipt not found.');
    const risk = model.risks.find(item=>item.orderId===r.orderId);
    return back('#/records','Execution log')+heading('Transfer receipt #'+r.reservationId,`${r.orderId} · Plan ${r.planId} · ${r.sku}`)+
      metrics([['Transfer quantity',r.quantity],['Additional freight',`CNY ${r.freightCNY}`],['Execution status',r.stage]])+
      `<div class="grid"><div>${orderShippingPanel(r)}${batchTrace(r)}${movementPanel(r,risk)}<section class="panel receipt"><div class="panelhead"><h2>Reservation details</h2><span class="tag good">Confirmed</span></div><div class="pad">${facts([['From warehouse',r.fromWarehouse,true],['To warehouse',r.toWarehouse,true],['Reserved before',r.reservedBefore],['Reserved after',r.reservedAfter],['Recorded at (UTC)',r.recordedUTC]])}</div></section>${panel('Recorded decision',`<p class="reason">${escape(r.note)}</p>`)}</div><div>${panel('Scenario timeline',`<ol class="timeline">${[[r.confirmedMinute,'Reservation confirmed'],[r.latestDepartureMinute,'Latest departure'],[r.arrivalMinute,'Expected arrival at A']].map(([t,l])=>`<li><time>${escape(timeAt(r.clock,t))}</time>${escape(l)}</li>`).join('')}</ol><p class="small">${escape(r.clock)}</p>`)}${risk?panel('Related risk order',`<p class="order" translate="no">${escape(risk.orderId)}</p>${compareLink(risk)}`):''}</div></div>`;
  }

  // Keep missing and closed records recoverable through ordinary browser navigation.
  function missing(message) { return back('#/risks','Risk orders')+panel('Record unavailable',escape(message)); }

  // Scope shift records to the selected live or replay stream. Leave the review denominator empty until reviewed.
  function humidityHistory(weather, expandHistory = false) {
    const metrics = weather.metrics || {};
    const events = (weather.history || []).map(episode => {
      // Translate system recovery messages while retaining operator names, assignees and notes.
      const log = (episode.events || []).map(event => {
        const note = event.actor === 'SCO' && event.action === 'recovered'
          ? `<span>${escape(event.note)}</span>` : literal(event.note);
        return `<li>${escape(event.utc)} · <span>${escape(event.action)}</span> · ${literal(event.actor)} ${note}</li>`;
      }).join('');
      return `<p><strong translate="no">${escape(episode.issueId)}</strong></p><ul>${log}</ul>`;
    }).join('');
    const bays = (weather.bays || []).map(bay => facts([
      ['Bay', bay.bay, true], ['Instrument', bay.instrument, true], ['Indoor RH', bay.rh + '%'], ['Observation (UTC)', bay.observedUTC],
      ['Paired outdoor RH', bay.paired ? bay.outdoorRH + '%' : 'No paired observation'],
      ['Calibration basis', bay.calibrationBasis || 'No site calibration recorded', Boolean(bay.calibrationBasis)]
    ])).join('');
    return '<details class="item"' + (expandHistory ? ' open' : '') + '><summary>Issue history and shift handover</summary>' +
      facts([['Episodes', metrics.episodes || 0], ['Reviewed', metrics.reviewed || 0],
             ['False alarm rate', metrics.reviewed ? metrics.falseAlarmRatePct + '%' : 'Awaiting review'],
             ['Mean time to acknowledge', metrics.acknowledged ? metrics.meanAckSeconds + ' s' : 'Awaiting acknowledgement']]) +
      events + '</details><details class="item"><summary>Indoor bay readings</summary>' +
      (bays || empty('No indoor instrument readings recorded.')) + '</details>';
  }

  // Show the four review actions with the same evidence a reviewer can open from each card.
  function morningBrief(weather) {
    const brief = model.morning || {};
    const followUp = brief.followUp;
    const purchaseUrl = followUp?.order
      ? '#/suppliers?' + new URLSearchParams({supplier:followUp.supplier, order:followUp.order})
      : '#/suppliers';
    const lot = brief.pick?.lot;
    const live = weather.mode === 'live';
    const humidity = weather.rh === '' || weather.rh == null ? '—' : weather.rh + '% RH';
    const actions = [
      {id:'purchase', title:'Purchase follow-up', signal:followUp?.order ? literal(followUp.supplier) : '<span>No outstanding purchases</span>',
        detail:followUp?.order ? '<span>Oldest requested date</span> ' + literal(followUp.requested) : '',
        href:purchaseUrl, label:followUp?.order ? 'Open purchase order' : 'View supplier performance'},
      {id:'lot', title:'Pick shippable stock', signal:lot ? literal(lot.available) + ' <span>shippable units</span>' : '<span>No eligible lot</span>',
        detail:literal(brief.pick?.item || 'PART004') + (lot ? ' · <span>Expires</span> ' + literal(lot.expiresOn) : ''),
        href:'#/lots/PART004', label:'Inspect gingerbread lots'},
      {id:'humidity', title:'Check outdoor humidity', signal:literal(humidity),
        detail:'<span>' + (live ? 'Live outdoor observation' : 'Outdoor weather replay') +
          '</span> · <span>' + (weather.active ? 'Active Issue' : 'No active Issue') + '</span>',
        href:'#/warehouse' + (live ? '/live' : '') + '?focus=humidity', label:'Review humidity evidence'},
      {id:'rescue', title:'Protect store orders', signal:'<span>Compare shared stock</span>',
        detail:'<span>Set a freight limit and select a protected order.</span>',
        href:'#/rescue', label:'Open multi-order rehearsal'}
    ];
    return '<section class="morning-brief">' +
      heading('Sam’s morning brief','CrunchCo Distribution Center · LOC-WARE-001 · Harrisburg, PA') +
      '<dl class="morning-clocks"><div><dt>Official CrunchCo snapshot</dt><dd>' + literal(brief.snapshotDate || '—') +
      '</dd></div><div><dt>Rescue rehearsal clock (UTC)</dt><dd>' + literal(brief.rehearsalClockUTC || '—') +
      '</dd></div></dl><div class="morning-actions">' +
      actions.map(({id,title,signal,detail,href,label}) =>
        `<article class="panel morning-action" data-morning-action="${id}">
           <h2>${title}</h2><p class="morning-signal">${signal}</p>
           <p class="morning-detail">${detail}</p><a class="btn" href="${escape(href)}">${label}</a>
         </article>`).join('') + '</div></section>';
  }

  // Keep the targeted Issue history in the warehouse view and focus it on deep links.
  function warehouseView(weather, focus) {
    const due = model.suppliers.reduce((total,row) => total + row.due,0);
    const onTime = model.suppliers.reduce((total,row) => total + row.onTime,0);
    const percent = due ? (100 * onTime / due).toFixed(2) + '%' : '—';
    const humidity = weather.rh === '' || weather.rh == null ? 'No observation' : weather.rh + '% RH';
    const issue = weather.issueId
      ? `<a class="btn" href="/api/SC/scdata/v1/issues/${key(weather.issueId)}">Open SCO issue (sign-in)</a> `
      : '';
    return morningBrief(weather) + '<div class="warehouse-grid"><div>' +
      panel('Warehouse snapshot',metrics([['Lots expiring in 0–21 days',model.shortLife],['Orders received in full by due date',percent]]) +
        '<a class="btn" href="#/suppliers">Review suppliers and purchase orders</a> <a class="btn" data-native-warehouse href="/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=Basket%20Rescue/Warehouse.dashboard">Native BI dashboard (sign-in)</a>') +
      panel('Basket orders · simulated dispatch clock',metrics([['Open shortage orders',model.openOrders],['Orders shipped by cutoff',model.savedOrders]]) +
        '<a class="btn" href="#/risks">Open shortage orders</a> <a class="btn" href="#/records">Shipment receipts</a>') +
      '</div><section class="panel" id="warehouse-humidity" tabindex="-1" aria-labelledby="warehouse-humidity-title"><div class="panelhead"><h2 id="warehouse-humidity-title">Outdoor humidity</h2></div><div class="pad">' +
      facts([['Source',weather.source || weather.mode],['Data status',weather.dataStatus],['Last observation (UTC)',weather.observedUTC],
        ['Relative humidity',humidity],['Alert opened (UTC)',weather.startedUTC],['Alert duration (hours)',weather.durationHours],
        ['Active issue',weather.issueId || 'None']]) + '<p>' + escape(weather.advice) + '</p>' + issue +
      '<a class="btn" href="#/warehouse/live">Live weather</a> <a class="btn" href="#/warehouse">Replay</a>' + humidityHistory(weather,focus) +
      '</div></section></div>';
  }

  // Resolve only known routes and use escaped data for every database-sourced label.
  function render() {
    if (!model) return;
    const [page,id] = location.hash.slice(2).split('?')[0].split('/');
    const section = page || 'command';
    let orderKey;
    try { orderKey=decodeURIComponent(id||''); } catch { main.innerHTML=missing('Invalid link.'); return; }
    document.querySelectorAll('nav a').forEach(a=>a.removeAttribute('aria-current'));
    const showLots = section==='lots' || (section==='risks' && orderKey==='lots');
    const currentTab = document.querySelector(['command','rescue'].includes(section)?'#command-nav':section==='forecast'?'#forecast-nav':showLots?'#lot-nav':['warehouse','suppliers'].includes(section)?'#warehouse-nav':section==='records'?'#record-nav':'#risk-nav');
    currentTab.setAttribute('aria-current','page');
    // On narrow screens scroll only the navigation strip to reveal the active tab.
    const nav = currentTab.parentElement;
    const bounds = nav.getBoundingClientRect();
    const active = currentTab.getBoundingClientRect();
    if (active.left < bounds.left) nav.scrollLeft += active.left - bounds.left;
    else if (active.right > bounds.right) nav.scrollLeft += active.right - bounds.right;
    document.body.classList.toggle('command-view',section==='command');
    if (['command','forecast','rescue'].includes(section)) {
      const container=document.createElement('section');
      main.replaceChildren(container);
      if (section==='command') window.renderCommand(container,model,orderKey);
      else if (section==='rescue') window.renderRescue(container,model,orderKey,new URLSearchParams(location.hash.split('?')[1] || ''));
      else window.renderForecast(container,new URLSearchParams(location.hash.split('?')[1] || ''));
    } else if (section==='warehouse') {
      const query = new URLSearchParams(location.hash.split('?')[1] || '');
      const focus = query.get('focus') === 'humidity';
      main.innerHTML = warehouseView(model.weather,focus);
      if (focus) {
        const panel = main.querySelector('#warehouse-humidity');
        panel.scrollIntoView({block:'start'});
        panel.focus({preventScroll:true});
      }
    } else if (section==='suppliers') {
      const context=new URLSearchParams(location.hash.split('?')[1] || '');
      const container=document.createElement('section');
      main.replaceChildren(container);
      window.renderSuppliers(container,{supplier:context.get('supplier') || '',order:context.get('order') || ''});
    } else if (section==='risks' && orderKey==='allocation') {
      main.innerHTML=heading('Shared-stock replay','Compare whole-order allocations before and after a supplier delay.') +
        riskNavigation('risks/allocation') + '<div id="allocation-result">Loading allocation…</div>';
      loadAllocation(main.querySelector('#allocation-result'));
    } else if (showLots) {
      if (section==='lots' && /^PART\d{3}$/.test(orderKey)) lotSelection={item:orderKey,asOf:'2026-12-11',custom:false};
      main.innerHTML=lotView();
      const form=main.querySelector('#lot-search');
      form.addEventListener('submit',event=>{ event.preventDefault(); findLot(form); });
      form.elements.product.addEventListener('change',()=>{
        const custom = !form.elements.product.value;
        form.querySelector('[data-custom-item]').hidden = !custom;
        form.elements.namedItem('item').required = custom;
        if (custom) {
          form.dataset.request = String(Number(form.dataset.request || 0)+1);
          main.querySelector('[data-lot-result]').textContent = '';
          form.elements.namedItem('item').focus();
        } else if (form.reportValidity()) findLot(form);
      });
      findLot(form);
    } else {
      main.innerHTML = section==='records'?recordsView(orderKey):section==='orders'?orderView(orderKey):section==='risks'?riskList():missing('Unknown page.');
    }
    // Link historical receipts and order details back to the same case for signature or handoff.
    if ((section==='orders' || section==='records') && orderKey) {
      const activeOrder = section==='orders' ? orderKey : model.receipts.find(r=>String(r.reservationId)===orderKey)?.orderId;
      if (section==='orders' && decisionContext()) main.insertAdjacentHTML('afterbegin',back('#/rescue/'+key(decisionContext()),'Saved rescue decision'));
      if (activeOrder) main.insertAdjacentHTML('afterbegin',back('#/command/'+key(activeOrder),'Order command center'));
    }
    if (model.nextCursor && ['records','risks'].includes(section) && !orderKey) {
      main.insertAdjacentHTML('beforeend', `<a class="btn" href="#/${section}?after=${key(model.nextCursor)}">Next 25 →</a>`);
    }
    document.title=`${main.querySelector('h1')?.textContent || 'Dispatch console'} · Basket Rescue`;
  }

  // Read a fresh SCO projection on load and on explicit refresh.
  let refreshSequence = 0;
  // Discard superseded page projections when the user navigates or goes back.
  async function refresh() {
    const sequence = ++refreshSequence;
    const [route, search] = location.hash.slice(2).split('?');
    const [section, id] = route.split('/');
    const view = (!section || section==='command') ? 'command' : section==='warehouse' ? 'warehouse' : section==='orders' ? 'orders' : section==='records' ? (id?'receipt':'records') : section==='risks' && !id ? 'risks' : 'home';
    const query = new URLSearchParams({view, after:new URLSearchParams(search).get('after') || ''});

    if (view==='command') query.set('filter',new URLSearchParams(search).get('filter') || 'all');
    const button=main.querySelector('[data-refresh]');
    if (button) button.disabled=true;
    try {
      query.set('key', decodeURIComponent(id || ''));
      const response=await fetch('./data?' + query,{cache:'no-store'});
      if (!response.ok) throw Error('SCO unavailable');
      const result=await response.json();
      if (sequence!==refreshSequence) return;
      model=result;
      render();
    } catch {
      if (sequence!==refreshSequence) return;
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
  // Refresh the current queue filter after signature or handoff to keep counts aligned with receipts.
  document.addEventListener('basket-lifecycle-updated',refresh);
  window.addEventListener('hashchange',()=>{ selectedScenario='on-time'; refresh(); window.scrollTo(0,0); });
  refresh();
})();
