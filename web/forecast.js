(() => {
  'use strict';
  let replay;
  const make = (tag, value, style) => {
    const element = document.createElement(tag);
    if (value !== undefined) element.textContent = value;
    if (style) element.className = style;
    return element;
  };
  const pct = n => (n * 100).toFixed(1) + '%';
  const featureNames = {
    missingShare: 'Average missing share per line', supplierLateRate: 'Supplier late history',
    openLineShare: 'Share of lines still open', orderAgeDays: 'Days since placement'
  };

  // 语言变化时只更新尚未修改的默认草稿，保留用户手工填写的内容和输入焦点。
  function localizeDraft(draft, lang) {
    const previous = draft.dataset.defaultText;
    const next = lang === 'zh-CN' ? draft.dataset.chinese : draft.dataset.english;
    if (previous === undefined || draft.value === previous) draft.value = next;
    draft.dataset.defaultText = next;
  }
  document.addEventListener('basket-language-change', event => {
    const draft = document.querySelector('.forecast-screen textarea[data-english]');
    if (draft) localizeDraft(draft, event.detail.lang);
  });

  // 每个风险快照有独立深链，历史回放、浏览器后退和分享引用相同时点。
  function url(day, id) {
    const args = new URLSearchParams({date: day.asOf});
    if (id) args.set('order', id);
    return '#/forecast?' + args;
  }

  function link(text, href) {
    const a = make('a', text);
    a.href = href;
    return a;
  }

  // 宽表格在单独的可聚焦容器内滚动，让窄屏全部列可读。
  function grid(title, headers, rows) {
    const section = make('section', undefined, 'panel');
    const head = make('div', undefined, 'panelhead');
    head.append(make('h2', title));
    const box = make('div', undefined, 'pad scroll');
    box.tabIndex = 0;
    box.setAttribute('role', 'region');
    box.setAttribute('aria-label', title);
    const table = make('table', undefined, 'data');
    const tr = table.createTHead().insertRow();
    for (const h of headers) {
      const th = make('th', h);
      th.scope = 'col';
      tr.append(th);
    }
    const body = table.createTBody();
    for (const vals of rows) {
      const row = body.insertRow();
      for (const v of vals) {
        const cell = row.insertCell();
        if (v instanceof Node) cell.append(v);
        else cell.textContent = v;
      }
    }
    box.append(table);
    section.append(head, box);
    return section;
  }

  function details(title) {
    const el = make('details', undefined, 'item');
    el.append(make('summary', title));
    return el;
  }

  // CSV 逐采购行记录观察时点、预测和后续实收缺口，并标明尚未到期的空标签。
  function download(day, report) {
    const fields = ['as_of', 'due', 'order', 'supplier', 'warehouse', 'line', 'sku', 'unit',
      'required', 'received_at_cutoff', 'missing_at_cutoff', 'missing_at_due', 'order_missed_due',
      'rank', 'active_method', 'rule_score', 'candidate_probability', 'candidate_version', 'trained_through'];
    const rows = [fields];
    day.orders.forEach((o, i) => {
      for (const line of o.lines) {
        rows.push([day.asOf, day.due, o.order, o.supplier, o.warehouse, line.line, line.sku, line.unit,
          line.required, line.received, line.missing, o.dueMissing === null ? '' : (o.dueMissing[line.line] || 0),
          o.late === null ? '' : Number(o.late), i+1, day.rankedBy, o.ruleScore, o.modelScore ?? '',
          o.modelScore === null ? '' : report.version, day.trainedThrough || '']);
      }
    });
    const csv = rows.map(r => r.map(x => '"' + String(x).replaceAll('"', '""') + '"').join(',')).join('\r\n');
    const blob = URL.createObjectURL(new Blob([csv], {type: 'text/csv;charset=utf-8'}));
    const anchor = link('Download predictions', blob);
    anchor.download = 'purchase-risk-' + day.asOf + '.csv';
    anchor.click();
    setTimeout(() => URL.revokeObjectURL(blob), 1000);
  }

  function band(o) {
    return o.ruleScore >= 0.60 ? 'High' : o.ruleScore >= 0.45 ? 'Elevated' : 'Watch';
  }

  // 留出期的实际收货只在用户查看复盘时展示，预测卡始终使用前一日可见数据。
  function showResult(root, day, o) {
    if (o.late === null) {
      root.append(make('p', 'Outcome pending · Requested date falls after the data snapshot.'));
      return;
    }
    const review = details('Review actual receipts on ' + day.due);
    review.append(make('p', o.late ? 'Order still short at the requested date.' : 'All lines received by the requested date.'));
    review.append(grid('Due-date evidence', ['SKU', 'Missing at forecast cutoff', 'Missing at requested date', 'Unit'],
      o.lines.map(l => [l.sku, l.missing, o.dueMissing[l.line] || 0, l.unit])));
    root.append(review);
  }

  // 无官方供需分配键时明确告知未关联；替代到货试算只在所选采购行上计算补量。
  function actions(root, o, day) {
    const contact = details('Contact supplier');
    const draft = make('textarea');
    draft.rows = 5;
    draft.setAttribute('aria-label', 'Supplier follow-up draft');
    draft.dataset.english = 'To ' + o.supplier + '\nPlease confirm delivery to ' + o.warehouse + ' for purchase order ' + o.order +
      ' by ' + day.due + '. Outstanding as of ' + day.asOf + ': ' +
      o.lines.map(l => l.sku + ' ' + l.missing + ' ' + l.unit).join(', ') + '.';
    draft.dataset.chinese = o.supplier + '，您好！\n请确认采购单 ' + o.order + ' 能否在 ' + day.due +
      ' 前（含当日）送达 ' + o.warehouse + '。截至 ' + day.asOf + '，待收货品为' +
      o.lines.map(l => l.sku + ' ' + l.missing + ' ' + (l.unit === 'Each' ? '件' : l.unit)).join('、') + '。';
    localizeDraft(draft, document.documentElement.lang);
    const copy = make('button', 'Copy draft');
    copy.type = 'button';
    copy.onclick = async () => {
      try {
        await navigator.clipboard.writeText(draft.value);
        copy.textContent = 'Draft copied';
      } catch {
        draft.focus();
        draft.select();
      }
    };
    contact.append(make('p', 'Copy this draft to your supplier communication channel.'), draft, copy);

    const impact = details('View affected demand');
    impact.append(make('p', o.warehouse + ' · ' + o.lines.map(l => l.sku).join(', ') +
      '. This snapshot has no purchase-line allocation to a sales order.'),
      link('Inspect lot availability for ' + o.lines[0].sku, '#/lots/' + encodeURIComponent(o.lines[0].sku)));

    const alternative = details('Simulate alternative supply');
    const choose = make('select'), qty = make('input'), result = make('output');
    choose.setAttribute('aria-label', 'Purchase line to cover');
    for (const [i, l] of o.lines.entries()) {
      const option = make('option', l.sku + ' · ' + l.line);
      option.value = i;
      choose.append(option);
    }
    qty.type = 'number';
    qty.min = '0';
    qty.step = 'any';
    qty.setAttribute('aria-label', 'Alternative quantity');
    result.setAttribute('aria-live', 'polite');
    function calculate() {
      // 未实收的替代到货仅改变假设余额，不影响采购记录或销售库存。
      const line = o.lines[Number(choose.value)], addition = qty.valueAsNumber;
      if (!Number.isFinite(addition) || addition < 0) {
        result.textContent = 'Enter a nonnegative quantity.';
        return;
      }
      const remaining = Math.max(0, line.missing - addition);
      const openLines = o.lines.length - (remaining === 0 ? 1 : 0);
      result.textContent = line.sku + ' remaining: ' + remaining + ' ' + line.unit + ' · Open purchase lines: ' + openLines;
    }
    choose.onchange = () => {
      qty.value = o.lines[Number(choose.value)].missing;
      calculate();
    };
    qty.oninput = calculate;
    choose.onchange();
    alternative.append(make('p', 'Assume the selected line arrives by its requested date.'), choose, qty, result);
    root.append(contact, impact, alternative);
  }

  // 基线解释直接列出实际排序中贡献最大的两项；模型参数通过独立回测评估。
  function evidence(root, o, day) {
    const section = make('section', undefined, 'panel');
    const head = make('div', undefined, 'panelhead');
    head.append(make('h2', 'Purchase order ' + o.order));
    const body = make('div', undefined, 'pad');
    body.append(make('p', o.supplier + ' · ' + o.warehouse + ' · Requested ' + day.due));
    const history = o.supplierHistory;
    const reasons = [
      {value: 0.5*o.features[1], text: history.late + ' of ' + history.due + ' prior due orders missed the requested day; pooled supplier rate ' + pct(o.features[1]) + '.'},
      {value: 0.4*o.features[0], text: pct(o.features[0]) + ' average shortfall per purchase line at the previous close.'},
      {value: 0.1*Math.min(o.features[3]/14, 1), text: o.features[3] + ' days since the order was placed.'}
    ];
    body.append(make('h3', 'Why follow up?'));
    const list = make('ul');
    if (day.rankedBy === 'model') {
      for (const f of o.modelFactors) list.append(make('li', featureNames[f.name] + ' · ' + f.direction + ' risk relative to the training average.'));
    } else {
      for (const factor of reasons.sort((a,b) => b.value-a.value).slice(0,2)) list.append(make('li', factor.text));
    }
    const skuTable = grid('Missing at close · ' + day.asOf, ['SKU', 'Required', 'Quantity received', 'Missing', 'Unit'],
      o.lines.map(l => [l.sku, l.required, l.received, l.missing, l.unit]));
    body.append(list, skuTable, link('Open purchase and shipment records', '#/suppliers?' +
      new URLSearchParams({supplier: o.supplier, order: o.order})));
    actions(body, o, day);
    showResult(body, day, o);
    section.append(head, body);
    root.append(section);
  }

  // 回测同时提供命中数、漏报数及概率校准，让读者可以复核上线门槛。
  function comparison(report) {
    const b = report.backtest, gate = report.releaseChecks;
    const section = details('Backtest · model vs rules');
    section.append(make('p', report.holdoutFrom + ' to ' + report.snapshot + ' · ' + b.orders +
      ' candidates · ' + b.late + ' missed due · at most ' + report.dailyBudget + ' follow-ups/day.'),
      make('p', report.artifact ? 'Candidate ' + report.version + ' · trained through ' + report.artifact.through +
        ' on ' + report.artifact.n + ' eligible orders. Brier score ' + (b.brier?.toFixed(3) ?? 'unavailable') + '.' :
        'Candidate unavailable: training requires 30 observations and both outcomes.'),
      grid('Daily replay', ['Requested day', 'Candidates', 'Chases', 'Actual late', 'Rule hits', 'Rule misses', 'Model hits', 'Model misses'],
        b.daily.map(d => [d.due, d.orders, d.selected, d.late, d.baseline.hits, d.baseline.misses, d.model?.hits ?? '—', d.model?.misses ?? '—'])),
      grid('Probability calibration', ['Model probability bin', 'Orders', 'Mean predicted', 'Actually late'],
        b.calibration.map(v => [pct(v.range[0]) + '–' + pct(v.range[1]), v.n, pct(v.predicted), pct(v.observed)])),
      make('p', 'Top-five hits: rules ' + b.ruleHits + ', model ' + (b.modelHits ?? 'unavailable') + '.'),
      make('p', 'Promotion checks · sample size ' + (gate.sample ? 'pass' : 'fail') +
        ' · extra hits ' + (gate.moreHits ? 'pass' : 'fail') + ' · stable halves ' + (gate.stableHalves ? 'pass' : 'fail') +
        ' · calibration ' + (gate.calibration ? 'pass' : 'fail')));
    return section;
  }

  // 日期和订单保存在 URL；初次打开时看最后一次有效观测所预测的下一天，支持离线回放。
  window.renderForecast = async function renderForecast(container, query = new URLSearchParams()) {
    const root = make('section', undefined, 'forecast-screen');
    container.replaceChildren(root);
    root.append(make('h1', 'Purchase risk forecast'));
    try {
      if (!replay) {
        const response = await fetch('./forecast-data');
        if (!response.ok) throw new Error('Forecast data is unavailable.');
        replay = await response.json();
      }
      const requested = query.get('date');
      const day = requested ? replay.days.find(d => d.asOf === requested) : replay.days.at(-1);
      if (!day) throw new Error('This observation date is unavailable.');
      const bar = make('div', undefined, 'taskline'), dateLabel = make('label', 'Review date ');
      const select = make('select');
      for (const d of replay.days) {
        const op = make('option', d.asOf);
        op.value = d.asOf;
        op.selected = d.asOf === day.asOf;
        select.append(op);
      }
      select.onchange = () => {location.hash = url({asOf: select.value}).slice(1);};
      dateLabel.append(select);
      const save = make('button', 'Download predictions');
      save.type = 'button';
      save.title = 'Download CSV with English field names for data processing.';
      save.onclick = () => download(day, replay);
      bar.append(dateLabel, save);
      root.append(bar, make('p', 'End-of-day observation · Requested ' + day.due + ' · ' +
        day.orders.length + ' outstanding orders · ' + (day.rankedBy === 'rule' ? 'Rule-based ranking' : replay.version)));
      const columns = make('div', undefined, 'forecast-columns');
      const queue = make('div', undefined, 'forecast-queue');
      const detail = make('div', undefined, 'forecast-detail');
      columns.append(queue, detail);
      root.append(columns);
      const shortlist = day.orders.slice(0, replay.dailyBudget);
      const toRow = (o, offset) => [offset + 1, link(o.order, url(day, o.order)), o.supplier,
        o.lines.map(l => l.sku).join(', '), make('span', day.rankedBy === 'rule' ? band(o) : pct(o.modelScore), 'forecast-risk ' + band(o).toLowerCase())];
      queue.append(grid('Priority follow-ups', ['Rank', 'Purchase order', 'Supplier', 'Short items', 'Risk'],
        shortlist.map((o,i) => toRow(o,i))));
      if (day.orders.length > shortlist.length) {
        const rest = details('Remaining candidates (' + (day.orders.length - shortlist.length) + ')');
        rest.append(grid('Other purchases', ['Rank', 'Purchase order', 'Supplier', 'Short items', 'Risk'],
          day.orders.slice(shortlist.length).map((o,i) => toRow(o,i+shortlist.length))));
        queue.append(rest);
      }
      const id = query.get('order');
      const selected = id ? day.orders.find(o => o.order === id) : shortlist[0];
      if (selected) evidence(detail, selected, day);
      else detail.append(make('p', id ? 'This purchase order is outside the selected snapshot.' : 'No eligible orders.'));
      root.append(comparison(replay));
      if (root.isConnected) document.title = 'Purchase risk forecast · Basket Rescue';
    } catch (error) {
      // 网络中断或无效 JSON 使用稳定文案，便于本地化错误提示。
      const message = error instanceof TypeError || error instanceof SyntaxError ? 'Forecast data is unavailable.' : error.message;
      root.append(make('p', message), link('Open latest forecast', '#/forecast'));
    }
  };
})();
