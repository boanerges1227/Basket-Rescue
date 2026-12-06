(() => {
  'use strict';

  const esc = value => String(value ?? '').replace(/[&<>"']/g, ch => ({'&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;'}[ch]));
  const id = encodeURIComponent;
  const finite = value => value !== null && value !== '' && Number.isFinite(Number(value));
  // Preserve native identifiers and operator names even when they match an interface label.
  const literal = value => '<bdi translate="no">' + esc(value) + '</bdi>';
  const seenShipments = new Map();
  const two = value => String(value).padStart(2, '0');

  // Compute times from the scenario clock and relative minutes independently of the host time zone.
  function clockAt(clock, minute) {
    const start = /\s(\d{2}):(\d{2})/.exec(clock || '');
    if (!start || !finite(minute)) return '—';
    const absolute = Number(start[1]) * 60 + Number(start[2]) + Math.round(Number(minute));
    const days = Math.floor(absolute / 1440);
    const within = ((absolute % 1440) + 1440) % 1440;
    return two(Math.floor(within / 60)) + ':' + two(within % 60) + (days ? ' (' + (days > 0 ? '+' : '') + days + 'd)' : '');
  }

  // Persist the selected order, server filter and page cursor in a shareable URL.
  function orderURL(order, filter, after) {
    const params = new URLSearchParams();
    if (filter && filter !== 'all') params.set('filter', filter);
    if (after !== null && after !== undefined && after !== '' && Number(after) !== 0) params.set('after', after);
    return '#/command' + (order ? '/' + id(order) : '') + (params.size ? '?' + params : '');
  }

  // Use the same metrics on the dashboard and simulation and preserve zero values.
  function metric(label, value, unit = '') {
    return '<div class="rc-count"><span>' + esc(label) + '</span><strong>' + esc(value) +
      (unit ? ' <small>' + esc(unit) + '</small>' : '') + '</strong></div>';
  }

  // Show one queue entry per order with the clock and owner from its scenario or fulfillment record.
  function queuePanel(model, order, filter, after) {
    const filters = [['all', 'All'], ['open','Open risk'], ['unassigned','Unassigned'], ['exceptions','Exceptions']];
    const rows = model.queue || [];
    const list = rows.map(row => {
      const latest = row.latestDepartureMinutes;
      const missing = (row.openShortage === 0 ? [] : row.shortages || []).map(g => g.missing + ' × ' + (g.sku || '—')).join(' · ');
      return '<li><a class="rc-order" href="' + esc(orderURL(row.orderId,filter,after)) + '"' +
        (row.orderId === order ? ' aria-current="true"' : '') + '><span class="rc-row-top"><i aria-hidden="true"></i>' +
        '<strong translate="no">' + esc(row.orderId) + '</strong><span aria-hidden="true">›</span></span>' +
        '<span class="rc-order-state">' + (missing ? literal(missing) : esc(row.stage || 'Open')) + '</span>' +
        '<span class="rc-order-owner">' + (row.owner ? literal(row.owner) : '<span>Unassigned</span>') + (finite(latest) ?
          ' · <span>' + esc(latest >= 0 ? latest + ' min to act' : -latest + ' min past action time') + '</span>' : '') + '</span></a></li>';
    }).join('');
    const pager = [[model.queueBefore,'← Previous'],[model.queueAfter,'Next →']].filter(([v]) => finite(v)).map(([v,text]) =>
      '<a href="' + esc(orderURL(order,filter,v)) + '">' + text + '</a>').join('');
    return '<aside class="rc-panel rc-queue"><div class="rc-panel-title"><h2>Order queue</h2></div>' +
      '<label class="rc-filter">Show <select data-queue-filter aria-label="Filter order queue">' +
      filters.map(([v,label]) => '<option value="' + v + '"' + (v === filter ? ' selected' : '') + '>' + label + '</option>').join('') +
      '</select></label><ul>' + list + '</ul>' + (!rows.length ? '<p class="rc-muted">No orders match this view.</p>' : '') +
      (pager ? '<div class="rc-pages">' + pager + '</div>' : '') + '</aside>';
  }

  // Use one packing date for eligible and boundary lots and link remaining quantities to the original lot search.
  function evidencePanel(shelf, risk, receipt) {
    let body = '';
    if (shelf) {
      const percent = shelf.onHand > 0 ? Math.round(100 * shelf.eligible / shelf.onHand) : 0;
      const boundary = (shelf.lots || []).filter(lot => lot.reason === 'short-life').slice(-1)[0];
      body += '<div class="rc-evidence-card"><div class="rc-label">Packing stock · ' + literal(shelf.item) +
        '</div><div class="rc-evidence-big">' + esc(shelf.eligible) + ' <small>/ ' + esc(shelf.onHand) + ' units</small></div>' +
        '<progress class="rc-stock-bar" value="' + esc(percent) + '" max="100" aria-label="Eligible stock"></progress>' +
        '<p>Eligible for packing on ' + esc(shelf.asOf) + '.</p><dl class="rc-kv"><dt>Excluded</dt><dd>' + esc(shelf.excluded) +
        ' units</dd><dt>Still short</dt><dd>' + esc(shelf.shortfall) + ' units</dd></dl>';
      if (boundary) body += '<p class="rc-boundary">' + esc(boundary.onHand) + ' units · expires ' +
        esc(String(boundary.expiresAt).slice(0,10)) + '<br>Excluded at the 21-day shelf-life threshold.</p>';
      body += '<a href="#/lots/' + id(shelf.item) + '">Inspect lot decision <span aria-hidden="true">↗</span></a></div>';
    } else if (risk) {
      body += (risk.shortages || []).map(g => '<div class="rc-evidence-card"><div class="rc-label">' + literal(g.sku) +
        '</div><div class="rc-evidence-big">' + esc(g.missing) + ' <small>units short</small></div><p>' +
        esc(g.available) + ' available of ' + esc(g.required) + ' required at ' + esc(g.warehouse) + '.</p></div>').join('');
    }
    if (receipt) body += '<div class="rc-evidence-card"><div class="rc-label">Posted transfer</div><strong>' + esc(receipt.stage) +
      ' · ' + esc(receipt.quantity) + ' units</strong><p>' + literal(receipt.shipmentId || receipt.toWarehouse) +
      '</p><a href="#/records/' + id(receipt.reservationId) + '">View receipt #' + esc(receipt.reservationId) + ' ↗</a></div>';
    if (risk?.issueId) body += '<div class="rc-evidence-card"><div class="rc-label">Native shortage issue</div><a href="/api/SC/scdata/v1/issues/' +
      id(risk.issueId) + '">' + literal(risk.issueId) + ' ↗</a></div>';
    return '<aside class="rc-panel rc-evidence"><div class="rc-panel-title"><h2>Evidence</h2></div>' + (body || '<p class="rc-muted">No linked evidence.</p>') + '</aside>';
  }

  // Use the native supply, transfer and whole-order constraints while varying just the simulated arrival minute.
  function simulate(data, route, wait, arrival) {
    const {risk, model} = data;
    const by = Number(route.latestAssemblyMinutes);
    const parts = risk.shortages || [];
    let ready = Number(risk.basketsOrdered);
    const inbound = model.supplierArrival <= by ? Number(model.supplierQuantity) : 0;
    const extra = inbound + (!wait && arrival <= by ? Number(route.transfer.proposedBoxes) : 0);
    for (const part of parts) {
      const perBasket = Number(part.required) / Number(risk.basketsOrdered);
      const available = Number(part.available) + (part.sku === model.component ? extra : 0);
      if (perBasket > 0) ready = Math.min(ready,Math.floor(available / perBasket));
    }
    if (by < 0) ready = 0;
    const outcome = wait ? route.wait : route.transfer;
    if (wait || arrival === Number(route.transfer.arrivalMinutes)) ready = Number(outcome.readyBaskets);
    return {ready, freight:Number(outcome.freightCNY), move:wait ? Number(model.supplierQuantity) : Number(route.transfer.proposedBoxes),
      arrival, finish:arrival + Number(model.assemblyMinutes), slack:by - arrival};
  }

  // Draw transit, assembly and carrier cutoff on a common time scale with markers for planned milestones.
  function chart(data, route, result, wait, limit) {
    const {model, clock} = data;
    const x = minute => 74 + 566 * Math.max(0, Math.min(limit, minute)) / limit;
    const finish = x(result.finish), arrive = x(result.arrival), cutoff = x(model.cutoff);
    const stride = limit > 240 ? 60 : 30;
    const ticks = [];
    for (let minute = 0; minute <= limit; minute += stride) {
      ticks.push('<line class="rc-gridline" x1="' + x(minute) + '" y1="34" x2="' + x(minute) + '" y2="144"/>' +
        (minute % (stride * 2) === 0 ? '<text class="rc-tick" x="' + x(minute) + '" y="166" text-anchor="middle">' +
        esc(clockAt(clock,minute)) + '</text>' : ''));
    }
    return '<svg class="rc-chart" viewBox="0 0 676 174" role="img" aria-label="' +
      esc('Arrival ' + clockAt(clock,result.arrival) + ', assembly finishes ' + clockAt(clock,result.finish) + ', carrier cutoff ' + clockAt(clock,model.cutoff)) + '">' +
      ticks.join('') + '<line class="rc-lane" x1="74" y1="68" x2="640" y2="68"/><line class="rc-lane" x1="74" y1="113" x2="640" y2="113"/>' +
      '<text x="0" y="72">' + (wait ? 'Inbound' : 'Transit') + '</text><text x="0" y="117">Assembly</text>' +
      '<path class="rc-transit" d="M74 68 H' + arrive + '"/><circle class="rc-pin" cx="' + arrive + '" cy="68" r="5"/>' +
      '<path class="rc-join" d="M' + arrive + ' 74 V105"/><rect class="rc-block' + (result.slack < 0 ? ' late':'') +
      '" x="' + arrive + '" y="103" width="' + Math.max(1,finish - arrive) + '" height="20" rx="3"/>' +
      '<line class="rc-cutoff" x1="' + cutoff + '" y1="34" x2="' + cutoff + '" y2="144"/>' +
      '<text class="rc-cutoff-label" x="' + cutoff + '" y="23" text-anchor="middle">Cutoff ' + esc(clockAt(clock,model.cutoff)) +
      '</text></svg>';
  }

  // Display SCO posting timestamps separately from planned arrivals.
  function postedTimeline(receipt, clock, justShipped) {
    if (!receipt) return '';
    const events = [['Reserved',receipt.recordedUTC],['Transfer shipped',receipt.shippedUTC],['Signed at destination',receipt.receivedUTC],
      ['Assembled',receipt.assembledUTC],['Sales shipment',receipt.dispatchedUTC]].filter(([,v]) => v);
    return '<section class="rc-panel rc-posted"><div class="rc-panel-title"><h2>Posted movements</h2><a href="#/records/' + id(receipt.reservationId) +
      '">Receipt #' + esc(receipt.reservationId) + ' ↗</a></div><ol>' + events.map(([name,v]) =>
        '<li><strong>' + name + '</strong><time>' + esc(v) + ' UTC</time></li>').join('') +
      '</ol>' + (receipt.shippedUTC ? '<div class="rc-recorded-route' + (justShipped?' rc-flash':'') + '"><b>' +
      literal(receipt.fromWarehouse) + '</b><span aria-hidden="true"></span><b>' + literal(receipt.toWarehouse) + '</b></div>' : '') +
      (receipt.shipmentId ? '<p>Sales shipment <b>' + literal(receipt.shipmentId) + '</b> · ' + esc(receipt.basketsAssembled) +
        ' baskets · dispatch ' + esc(clockAt(clock,receipt.dispatchMinute)) + ' / cutoff ' + esc(clockAt(clock,receipt.cutoffAtDispatch)) + '</p>' : '') + '</section>';
  }

  // Switch the baseline by route and use a native range control for both keyboard and pointer interaction.
  function mountSimulator(target, data) {
    const {risk,model,clock} = data;
    const routes = risk?.scenarios || [];
    if (!routes.length) {
      target.innerHTML = '<div class="rc-panel-title"><h2>Dispatch window</h2></div><p class="rc-muted">' +
        (data.receipt ? 'The transfer has been posted. Open its receipt for the recorded decision and movement history.' :
          'No transfer scenario is configured for this order.') + '</p>';
      return;
    }
    const normal = routes.find(r => r.scenario === 'on-time') || routes[0];
    const choices = [{key:'wait',title:'Wait for supply',route:normal,wait:true},
      ...routes.map(r => ({key:r.scenario,title:({'on-time':'Timely transfer',late:'Late transfer',partial:'Partial transfer'})[r.scenario] || r.scenario,route:r,wait:false}))];
    const winning = choices.find(c => !c.wait && c.route === normal);
    const choiceOrder = [choices[0], winning, ...choices.filter(c => c !== winning && !c.wait)];
    const longest = Math.max(Number(model.cutoff),Number(model.supplierArrival),...routes.map(r => Number(r.transfer.arrivalMinutes)));
    const maxArrival = Math.ceil((longest + 15)/30)*30;
    const end = Math.ceil((maxArrival + Number(model.assemblyMinutes))/30)*30;
    let selected = winning;
    let arrival = Number(selected.route.transfer.arrivalMinutes);
    target.innerHTML = '<div class="rc-panel-title"><div><div class="rc-label">Scenario comparison</div><h2>Dispatch window</h2></div>' +
      '<span class="rc-sim-label">Simulation</span></div><div class="rc-sim-body"><div class="rc-choices" role="group" aria-label="Rescue plans">' +
      choiceOrder.map(c => '<button type="button" data-plan="' + esc(c.key) + '"><strong>' + esc(c.title) + '</strong><small>' +
        esc(c.wait ? c.route.wait.readyBaskets : c.route.transfer.readyBaskets) + ' baskets · ¥' +
        esc(c.wait ? c.route.wait.freightCNY : c.route.transfer.freightCNY) + '</small></button>').join('') +
      '</div><div data-route></div><div data-plot></div><label class="rc-slider">Arrival time <output data-arrive></output>' +
      '<input type="range" min="0" max="' + maxArrival + '" step="1" aria-label="Simulated arrival time"></label>' +
      '<div class="rc-score" aria-live="polite"></div><div class="rc-sim-metrics"></div></div>';
    const slider = target.querySelector('input');
    // Update the chart, outcome and cost from one arrival value, including any unfilled quantity.
    function update() {
      const route = selected.route;
      const result = simulate(data,route,selected.wait,arrival);
      for (const btn of target.querySelectorAll('[data-plan]')) btn.setAttribute('aria-pressed',String(btn.dataset.plan === selected.key));
      target.querySelector('[data-route]').innerHTML = '<div class="rc-route"><span class="rc-origin">' + (selected.wait ? 'Supplier' : literal(model.fromWarehouse)) +
        '</span><span class="rc-route-line" aria-hidden="true"></span><span>' + literal(model.toWarehouse) + '</span></div>';
      target.querySelector('[data-plot]').innerHTML = chart(data,route,result,selected.wait,end);
      slider.disabled = selected.wait;
      slider.value = arrival;
      slider.setAttribute('aria-valuetext',clockAt(clock,arrival));
      target.querySelector('[data-arrive]').textContent = clockAt(clock,arrival);
      const margin = result.slack < 0 ? -result.slack + ' min late' : result.slack === 0 ? 'At the deadline' : result.slack + ' min to spare';
      const incomplete = result.ready < Number(risk.basketsOrdered);
      target.querySelector('.rc-score').innerHTML = '<b class="' + (result.slack<0 || incomplete ? 'rc-warn' : 'rc-pass') + '">' + esc(margin) +
        '</b><span>Assembly ends ' + esc(clockAt(clock,result.finish)) + (incomplete ? ' · order short at cutoff' : ' · whole order ready') + '</span>';
      target.querySelector('.rc-sim-metrics').innerHTML = metric('Baskets by deadline',result.ready,'/ ' + risk.basketsOrdered) +
        metric('Extra freight',result.freight,'CNY') + metric(selected.wait?'Supplier quantity':'Proposed transfer',result.move,'units');
    }
    target.querySelector('.rc-choices').addEventListener('click',event => {
      const btn = event.target.closest('[data-plan]');
      if (!btn) return;
      selected = choices.find(c => c.key === btn.dataset.plan);
      arrival = Number(selected.wait ? model.supplierArrival : selected.route.transfer.arrivalMinutes);
      update();
    });
    slider.addEventListener('input',() => {arrival = Number(slider.value); update();});
    update();
  }

  // Route shipped orders to customer receipt and completed orders to their recorded evidence.
  function nextAction(order, current, receipt) {
    const stage = current?.stage;
    let message, control;
    if (receipt?.shipmentId) {
      const text = stage === 'Exception' ? ['Resolve the outstanding delivery discrepancy.', 'Review exception'] :
        (stage === 'Delivered' || stage === 'Closed with write-off') ? ['Review customer evidence and the final outcome.', 'Review outcome'] :
        ['Record the customer’s accepted quantity or delivery discrepancy.', 'Customer delivery'];
      message = text[0];
      control = '<button class="rc-go" type="button" data-next-case>' + text[1] + ' ↓</button>';
    } else if (receipt) {
      message = receipt.stage + ' · inspect the posted record or continue fulfillment.';
      control = '<a class="rc-go" href="#/records/' + id(receipt.reservationId) + '">Open receipt →</a>';
    } else {
      message = 'Compare a live quote and reserve the transfer in the operator session.';
      control = '<a class="rc-go" href="#/orders/' + id(order) + '">Open order →</a>';
    }
    return '<div class="rc-next"><div><strong>Next action</strong><p>' + esc(message) + '</p></div>' + control + '</div>';
  }

  // Render the read-only simulation and lifecycle controls using the supplied projection and operator context.
  window.renderCommand = function renderCommand(root, model, orderKey) {
    const order = orderKey || model.selectedOrder || model.queue?.[0]?.orderId || '';
    const search = new URLSearchParams(location.hash.split('?')[1] || '');
    const filter = model.queueFilter || search.get('filter') || 'all';
    const after = search.get('after') || '';
    const current = (model.queue || []).find(row => row.orderId === order);
    const risk = (model.risks || []).find(row => row.orderId === order);
    const receipt = (model.receipts || []).find(row => row.orderId === order);
    const shelf = model.shelfOrder?.orderId === order ? model.shelfOrder : null;
    const clock = risk?.clock || receipt?.clock || current?.clock || model.clock;
    const data = {risk,model,clock,receipt};
    const valid = Boolean(risk || receipt || current);
    // Animate a shipment only on transition within this session, keeping historical receipts static on revisit.
    const justShipped = seenShipments.has(order) && !seenShipments.get(order) && Boolean(receipt?.shippedUTC);
    if (valid) seenShipments.set(order, Boolean(receipt?.shippedUTC));
    root.innerHTML = '<div class="rc-console"><div class="rc-heading"><div><h1>Rescue command</h1><p>Order decisions and dispatch deadlines</p></div>' +
      '<div class="rc-tools"><a href="#/rescue">Multi-order rescue</a><a href="#/forecast">Purchase risk forecast <span aria-hidden="true">↗</span></a><button type="button" data-refresh>↻ Refresh</button></div></div>' +
      '<div class="rc-summary">' + metric('Open shortage orders',model.openOrders ?? '—') +
      metric('Shipped by cutoff',model.savedOrders ?? '—') + metric('Customer signed on time',model.customerOnTime ?? '—') +
      metric('Delivery exceptions',model.exceptionOrders ?? '—') + '</div><div class="rc-board">' + queuePanel(model,order,filter,after) + (valid ?
      '<div class="rc-work"><section class="rc-order-head"><div class="rc-order-name"><span class="rc-label">Selected order</span><h2 translate="no">' + esc(order) +
      '</h2></div><div class="rc-current-stage">' + esc(current?.stage || receipt?.stage || 'Open shortage') + '</div><div class="rc-context">' +
      '<span>Scenario clock <b>' + esc(clock) + '</b></span>' + (finite(current?.latestDepartureMinutes) ? '<span>Act by <b>' +
      esc(clockAt(clock,current.latestDepartureMinutes)) + '</b></span>' : '') + '</div></section>' +
      '<section class="rc-panel rc-simulator"></section>' + postedTimeline(receipt,clock,justShipped) +
      nextAction(order,current,receipt) +
      '</div>' + evidencePanel(shelf,risk,receipt) :
      '<section class="rc-panel rc-empty"><h2>' + (order?'Order unavailable':'No order selected') + '</h2><p>Select an order from the queue or change its filter.</p></section>') +
      '</div>' + (valid ? '<div class="rc-lifecycle" data-lifecycle></div>' : '') + '</div>';
    if (!orderKey && valid) history.replaceState(null,'',orderURL(order,filter,after));
    root.querySelector('[data-queue-filter]').addEventListener('change',event => {location.hash = orderURL('',event.target.value,'');});
    if (valid) {
      root.querySelector('[data-next-case]')?.addEventListener('click',() => {
        const section = root.querySelector('[data-lifecycle]');
        section.tabIndex = -1;
        section.focus({preventScroll:true});
        section.scrollIntoView({block:'start'});
      });
      mountSimulator(root.querySelector('.rc-simulator'),data);
      if (typeof window.mountLifecycle === 'function') window.mountLifecycle(root.querySelector('[data-lifecycle]'),order,model);
    }
    document.title = (valid ? order + ' · ' : '') + 'Rescue command · Basket Rescue';
  };
})();
