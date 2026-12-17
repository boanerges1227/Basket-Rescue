(() => {
  'use strict';

  const labels = { 'on-time': 'On time', late: 'Late, complete', outstanding: 'Outstanding', future: 'Not yet due' };
  const el = (tag, text) => {
    const element = document.createElement(tag);
    if (text !== undefined) element.textContent = String(text);
    return element;
  };

  // Preserve the supplier and purchase order in the URL for sharing and browser history.
  function link(text, supplier, order) {
    const query = new URLSearchParams();
    if (supplier) query.set('supplier', supplier);
    if (order) query.set('order', order);
    const anchor = el('a', text);
    anchor.href = '#/suppliers' + (query.size ? '?' + query : '');
    return anchor;
  }

  // Use text nodes for native document values so they cannot be interpreted as HTML.
  function table(title, columns, rows) {
    const section = el('section');
    section.className = 'panel';
    const heading = el('div');
    heading.className = 'panelhead';
    heading.append(el('h2', title));
    const body = el('div');
    body.className = 'pad scroll';
    body.tabIndex = 0;
    body.setAttribute('role', 'region');
    body.setAttribute('aria-label', title);
    const grid = el('table');
    grid.className = 'data';
    const head = grid.createTHead().insertRow();
    columns.forEach(name => {
      const cell = el('th', name);
      cell.scope = 'col';
      head.append(cell);
    });
    const tbody = grid.createTBody();
    rows.forEach(values => {
      const row = tbody.insertRow();
      for (const value of values) {
        const cell = row.insertCell();
        if (value instanceof Node) cell.append(value);
        else cell.textContent = String(value);
      }
    });
    body.append(grid);
    section.append(heading, body);
    return section;
  }

  // Weight the overview by due orders and open each supplier's list with overdue purchases first.
  function overview(root, report) {
    root.append(el('h1', 'Supplier performance'));
    root.append(el('p', 'Orders due by ' + report.asOf + ' · Actual receipts through end of day · CrunchCo'));
    if (!report.suppliers.length) {
      root.append(el('p', 'The supplier snapshot has not been loaded.'));
      return;
    }
    const t = report.totals;
    const stats = el('div');
    stats.className = 'stats';
    for (const [name, value] of [['On time in full', t.onTimePct.toFixed(2) + '%'], ['Due orders', t.due],
                                 ['Still outstanding', t.outstanding]]) {
      const metric = el('div');
      metric.className = 'metric';
      metric.append(el('span', name), el('strong', value));
      stats.append(metric);
    }
    root.append(stats, table('Orders by supplier', ['Supplier', 'Due', 'On time', 'On-time rate', 'Late', 'Outstanding', 'Future'],
      report.suppliers.map(s => [link(s.supplier, s.supplier), s.due, s.onTime, s.onTimePct.toFixed(2) + '%',
                                  s.late, s.outstanding, s.future])));
  }

  // Default to short orders and allow switching to late-complete, on-time, future or all purchases.
  function orders(root, report) {
    root.append(link('← All suppliers'), el('h1', report.supplier), el('p', 'Purchase orders as of ' + report.asOf));
    const select = el('select');
    const label = el('label', 'Order status ');
    for (const value of ['outstanding', 'late', 'on-time', 'future', 'all']) {
      const option = el('option', labels[value] || 'All orders');
      option.value = value;
      select.append(option);
    }
    label.append(select);
    const results = el('div');
    function filterOrders() {
      // Redraw only the order table to preserve filter focus and the selected supplier.
      const rows = report.orders.filter(o => select.value === 'all' || select.value === o.status);
      results.replaceChildren(table(rows.length + ' orders', ['Purchase order', 'Requested date', 'Warehouse', 'Status'],
        rows.map(o => [link(o.order, report.supplier, o.order), o.requested, o.warehouse, labels[o.status]])));
    }
    select.addEventListener('change', filterOrders);
    root.append(label, results);
    filterOrders();
  }

  // Show required, received and missing quantities with receipts and pending shipments to verify completion time.
  function detail(root, report) {
    root.append(link('← ' + report.supplier, report.supplier), el('h1', 'Purchase order ' + report.order),
      el('p', [report.warehouse, 'Requested ' + report.requested, labels[report.status],
               report.completedOn ? 'Complete ' + report.completedOn : 'As of ' + report.asOf].join(' · ')));
    root.append(table('Purchase lines', ['Product', 'Required', 'Received by due date¹', 'Received by snapshot', 'Outstanding', 'Unit'],
      report.lines.map(l => [l.sku, l.required, l.byDue, l.received, l.outstanding, l.unit])));
    root.append(el('p', '¹ Actual receipts available through ' + report.asOf + '.'));
    for (const line of report.lines) {
      if (!line.receipts.length) {
        root.append(el('p', line.sku + ' · No shipment line linked to purchase line ' + line.line + '.'));
        continue;
      }
      root.append(table(line.sku + ' · shipment evidence', ['Shipment', 'Shipment line', 'Quantity', 'Actual delivery', 'ETA', 'Transport status'],
        line.receipts.map(r => [r.shipment, r.receipt, r.quantity + ' ' + line.unit, r.delivered || 'Awaiting delivery', r.eta || '—', r.status])));
      // Use the UTC time when the application observed each ETA revision to trace changes after installation.
      for (const r of line.receipts) {
        if (!r.etaObservations?.length) continue;
        const versions = el('details');
        versions.append(el('summary', 'ETA observations · ' + r.shipment));
        versions.append(table('Recorded ETA changes', ['Version', 'Observed (UTC)', 'ETA'],
          r.etaObservations.map(v => [v.version, v.observedUTC, v.eta || 'Cleared'])));
        root.append(versions);
      }
    }
  }

  // Keep each view in its own node so an earlier request cannot overwrite a later navigation.
  window.renderSuppliers = async function renderSuppliers(container, {supplier, order} = {}) {
    const root = el('div');
    root.className = 'supplier-screen';
    root.append(el('p', 'Loading supplier performance…'));
    container.replaceChildren(root);
    const params = new URLSearchParams();
    if (supplier) params.set('supplier', supplier);
    if (order) params.set('order', order);
    try {
      const response = await window.readSample('./suppliers?' + params, {cache:'no-store'});
      const report = await response.json();
      if (!response.ok) throw Error(report.error || 'Supplier data unavailable');
      root.replaceChildren();
      if (order) detail(root, report);
      else if (supplier) orders(root, report);
      else overview(root, report);
      if (root.isConnected) document.title = root.querySelector('h1').textContent + ' · Basket Rescue';
    } catch (error) {
      // Normalize platform-specific network and parsing errors for consistent localization.
      const message = error instanceof TypeError || error instanceof SyntaxError ? 'Supplier data unavailable' : error.message;
      root.replaceChildren(link('← All suppliers'), el('p', message));
    }
  };
})();
