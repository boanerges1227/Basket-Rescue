// Show server-computed allocations and keep snapshot saving, freshness checks and native quotations explicit.
(() => {
  'use strict';

  const strategies = {deadline:'Earliest deadline first', 'whole-orders':'Lowest shared-stock share first'};
  const kinds = {reserved:'Order reservation', local:'Destination stock', supplier:'Purchase supply', transfer:'Transfer stock'};
  const eligibility = {empty:'No verified outstanding orders',eligible:'Eligible', budget:'Over freight budget', pinned:'Protected order incomplete',
    'pinned-budget':'Over budget and protected order incomplete'};
  const issues = {'missing-allocation':'Missing explicit allocation', 'missing-purchase-line':'Purchase line missing',
    'missing-component':'Order component missing', 'warehouse-mismatch':'Warehouse mismatch', 'unit-mismatch':'Unit mismatch',
    'sku-mismatch':'SKU mismatch','unverified-recipe':'Order recipe needs verification',
    'unobserved-eta':'ETA change lacks an observation','missing-timing':'Order deadline missing','mixed-inbound-eta':'Open shipments have different arrival times', 'over-supply':'Allocations exceed supply', 'receipt-mismatch':'Receipt mismatch',
    'missing-order':'Sales order missing', 'inactive-allocation':'Inactive allocation', 'over-demand':'Allocation exceeds demand'};
  window.BasketI18n.add({
    'Multi-order rescue':'多单联动救援','Explore a separate SCO rehearsal with explicit purchase-to-order allocations.':'另有一组 SCO 演练数据，可查看采购行到销售订单的显式分配。',
    'Open multi-order rehearsal':'打开多单救援演练','Saved rescue decision':'已保存的救援决策',
    'The saved rescue inputs changed.':'已保存决策的输入已变更。',
    'SCO rehearsal':'SCO 演练','Ten-order benchmark':'十单性能演练','Observed (UTC)':'观测时间（UTC）',
    'Previous ETA':'原预计到货','Revised ETA':'修订到货','Purchase impact':'采购延误影响','Receipt and allocation evidence':'实收与分配凭据',
    'Received stock':'已收库存','Still in transit':'在途数量','Unshipped supply':'尚未发运','Purchase line':'采购行',
    'Sales line':'销售行','Order component':'订单组件','Allocation version':'分配版本','Allocated quantity':'分配量','Linked':'已关联','Verify link':'关联待核实',
    'Missing explicit allocation':'缺少显式分配','Purchase line missing':'采购行缺失','Order component missing':'订单组件缺失','Warehouse mismatch':'目的仓不符',
    'Unit mismatch':'单位不符','SKU mismatch':'物料不符','Allocations exceed supply':'分配量超出供给','Receipt mismatch':'实收记录不符',
    'Sales order missing':'销售单缺失','Inactive allocation':'分配已失效','Allocation exceeds demand':'分配量超出订单需求',
    'Freight limit (CNY)':'全批运费上限（元）','No limit':'不限','Protect an order':'必保订单','No protected order':'不指定',
    'Shared supply':'共享库存','Select a source to highlight competing orders.':'点选一笔来源库存，查看争用它的订单。',
    'Earliest deadline first':'最晚行动时间优先','Lowest shared-stock share first':'共享库存占比低的整单优先',
    'Eligible':'可选','Over freight budget':'超出运费上限','Protected order incomplete':'必保订单无法齐套',
    'Over budget and protected order incomplete':'超出运费上限，且必保订单无法齐套','Whole orders on time':'预计准时整单',
    'Ready for assembly':'预计齐套','Latest assembly start':'最晚开始装配','Order complete':'整单齐套','Component shortage':'物料不足',
    'Deadline passed':'已过行动时限','Allocated sources':'分配来源','Order reservation':'本单已预留','Destination stock':'目的仓现货',
    'Purchase supply':'采购到货','Transfer stock':'调拨库存','On-hand quantity':'在库数量',
    'Batch freight':'全批运费','Save this plan':'保存此方案','Saving decision…':'正在保存决策…','Saved strategy':'已选方案',
    'Inputs changed. Run the comparison again.':'试算输入已变更，请重新对比。','Recalculate plans':'重新试算','New comparison':'重新试算方案',
    'Rescue data unavailable.':'暂时无法读取救援数据。','Decision could not be saved.':'决策保存失败。',
    'Open verified order quote':'复核并打开逐单报价','View order in command center':'查看该单指挥台','No verified outstanding orders':'没有已核实的待交订单',
    'Shipment line quantity':'发运行数量','Order recipe needs verification':'订单配方待核实','Eligible stock':'可用库存','Receipt reconciliation':'收货对账','ETA change lacks an observation':'缺少 ETA 变更观测','Order deadline missing':'缺少订单行动时限','Open shipments have different arrival times':'在途单据的预计到货时间不同','Purchase event':'采购事件','Recommended':'推荐方案','Lot':'批次','Expiry':'到期日期','Arrival':'到仓','Reference':'凭据编号','Saved by':'保存人','Saved at (UTC)':'保存时间（UTC）',
    'Unable to verify this order.':'无法复核该订单。',
    'Use an order session to save a decision.':'请启动一张演练订单的操作员会话以保存方案。','Operator order':'操作员订单',
    'Waiting for allocation…':'正在试算分配…','Input version':'输入版本','Shipments and customer receipts':'实际发运与客户签收',
    'No shipment recorded.':'尚无发运凭据。','No customer receipt recorded.':'尚无客户签收凭据。','Shipment quantity':'实际发运数量',
    'Customer receipt':'客户签收凭据','Customer accepted':'客户实签','Recorded source':'记录来源','Open warehouse receipt':'打开仓库凭据',
    'Scenario minutes from planning start':'相对计划起点的分钟数','Stock snapshot':'库存快照',
    'Competing orders':'争用订单','None allocated':'未分配','Decision number':'决策编号','Quantity received':'实收数量',

    'No eligible strategy under these constraints.':'当前约束下没有可选方案。','Stock availability timestamp':'库存更新时间',
    'Recorded at (UTC)':'记录时间（UTC）','Inventory record':'库存记录','SCO warehouse receipt':'SCO 仓库凭据',
    'No purchase evidence for this benchmark.':'性能演练使用合成订单。',
    'Benchmark runs are read-only.':'性能演练仅供试算。'
  });

  // Write document values through textContent and preserve identifiers across language changes.
  function el(tag, text, css) {
    const node = document.createElement(tag);
    if (text != null) node.textContent = text;
    if (css) node.className = css;
    return node;
  }
  function ref(value) {
    const b = el('bdi',value == null || value === '' ? '—' : String(value));
    b.translate = false;
    return b;
  }
  function link(label,href) {
    const a = el('a',label);
    a.href = href;
    return a;
  }
  function button(label,handler) {
    const b = el('button',label);
    b.type = 'button';
    b.addEventListener('click',handler);
    return b;
  }
  function field(label,input) {
    const f = el('label');
    f.append(el('span',label), input);
    return f;
  }

  // Keep translatable labels separate from native identifiers, timestamps and monetary amounts.
  function facts(pairs) {
    const dl = el('dl',null,'res-facts');
    for (const [key,value] of pairs) {
      const dd = el('dd');
      dd.append(value instanceof Node ? value : ref(value));
      dl.append(el('dt',key),dd);
    }
    return dl;
  }
  function fold(label) {
    const details = el('details',null,'res-detail');
    details.append(el('summary',label));
    return details;
  }
  function panel(label) {
    const section = el('section',null,'res-panel');
    section.append(el('h2',label));
    return section;
  }

  // Separate received and in-transit quantities and retain evidence keys for unverified allocations.
  function impactPanel(impact) {
    const section = panel('Purchase impact');
    if (!impact?.purchaseLineId) {
      section.append(el('p','No purchase evidence for this benchmark.'));
      return section;
    }
    section.append(facts([['Recorded source',el('span',impact.source)],['Observed (UTC)',impact.observedUTC],
      ['Purchase event',impact.eventId],['Purchase line',impact.purchaseLineId],['Previous ETA',impact.previousETA],['Revised ETA',impact.revisedETA],
      ['Received stock',impact.receivedUnits],['Still in transit',impact.inTransitUnits],['Unshipped supply',impact.unshippedUnits]]));
    const evidence = fold('Receipt and allocation evidence');
    for (const row of impact.lines || []) {
      const detail = fold();
      detail.firstChild.append(ref(row.orderId),' · ',el('span',row.status === 'linked' ? 'Linked' : 'Verify link'));
      if (row.reason) detail.append(el('p',issues[row.reason] || row.reason,'rc-warn'));
      detail.append(facts([['Purchase line',row.purchaseLineId],['Sales line',row.salesLineId],['Order component',row.componentId],
        ['SKU',row.sku],['Warehouse',row.destination],['Unit',el('span',row.unit)],['Allocated quantity',row.quantity],['Allocation version',row.version]]));
      evidence.append(detail);
    }
    if (impact.reconciliationReason) evidence.append(facts([['Receipt reconciliation',el('span',issues[impact.reconciliationReason] || impact.reconciliationReason)]]));
    // Count a shipment quantity as received only when its actual arrival is recorded.
    for (const r of impact.receipts || []) evidence.append(facts([['Shipment',r.shipmentId],['Shipment line',r.shipmentLineId],
      ['Shipment line quantity',r.quantity],['Quantity received',r.receivedUTC ? r.quantity : 0],['Recorded at (UTC)',r.receivedUTC]]));
    const stock = fold('Stock snapshot');
    for (const s of impact.stock || []) stock.append(facts([['Inventory record',s.inventoryId],['Warehouse',s.warehouse],['SKU',s.sku],
      ['On-hand quantity',s.onHand],['Reserved',s.reserved],['Eligible stock',s.eligibleFree],['Lot',s.lot],['Expiry',s.expiry],['Stock availability timestamp',s.updated]]));
    evidence.append(stock);
    section.append(evidence);
    return section;
  }

  // Treat multiple lanes from the same warehouse and SKU as one contested balance, excluding exclusive supply.
  function supplyKey(s) {
    return JSON.stringify([s.kind,s.source,s.sku]);
  }
  function sourcesFor(order) {
    return order.components.flatMap(p => p.availableSources || []).filter(s => s.shared);
  }

  // Show only actual allocations and list each incomplete order's shortage and deadline.
  function orderDetail(row, check) {
    const details = fold();
    details.dataset.order = row.orderId;
    const status = row.fulfilled ? 'Order complete' : row.reasonCode === 'deadline' ? 'Deadline passed' : 'Component shortage';
    details.firstChild.append(ref(row.orderId), el('span',status,row.fulfilled ? 'rc-pass' : 'rc-warn'));
    details.append(facts([['Ready for assembly',row.readyMinute],['Latest assembly start',row.latestAssemblyMinute]]));
    for (const part of row.components) {
      const block = el('div',null,'res-part');
      block.append(ref(part.sku),facts([['Required',part.required],['Missing',part.shortage]]));
      const sources = part.sources || [];
      if (sources.length) {
        const list = el('ul');
        for (const s of sources) {
          const li = el('li');
          li.append(el('span',kinds[s.kind]),' · ',ref(s.source),' × ',ref(s.units));
          if (s.routeId) li.append(' · ',ref(s.routeId));
          li.append(' · ',el('span','Arrival'),' +',ref(s.arrivalMinute));
          list.append(li);
        }
        block.append(el('strong','Allocated sources'),list);
      } else block.append(el('small','None allocated'));
      details.append(block);
    }
    details.append(link('View order in command center','#/command/' + encodeURIComponent(row.orderId)));
    if (check && row.fulfilled) details.append(' ',button('Open verified order quote',e => check(row.orderId,e.currentTarget)));
    return details;
  }

  // Verify selection and input freshness on the server before handing a frozen order to native quotation.
  async function handoff(id,order,b,status) {
    b.disabled = true;
    status.replaceChildren();
    try {
      const endpoint = './rescue-decisions/' + encodeURIComponent(id) + '/check?' + new URLSearchParams({order});
      const response = await window.readSample(endpoint,{cache:'no-store'});
      if (!response.ok && response.status !== 409) throw Error();
      const result = await response.json();
      if (!b.isConnected) return;
      if (result.current === true) location.hash = '#/orders/' + encodeURIComponent(order) + '?' + new URLSearchParams({decision:id});
      else status.append(el('span','Inputs changed. Run the comparison again.'),' ',link('Recalculate plans','#/rescue'));
    } catch {
      status.textContent = 'Unable to verify this order.';
    } finally {b.disabled = false;}
  }

  // Read actual shipments, accepted quantities and receipt sources independently of the frozen estimates.
  function actualPanel(actual) {
    const section = panel('Shipments and customer receipts');
    for (const r of actual || []) {
      const item = fold();
      item.firstChild.append(ref(r.order));
      if (r.receiptId) item.append(link('Open warehouse receipt','#/records/' + encodeURIComponent(r.receiptId)));
      if (!r.lines?.length) item.append(el('p','No shipment recorded.'));
      for (const line of r.lines || []) {
        item.append(facts([['Shipment',line.shipment],['Shipment line',line.id],['SKU',line.sku],['Shipment quantity',line.quantity]]));
        if (line.pod) item.append(facts([['Customer receipt',line.pod],['Customer accepted',line.signed]]));
      }
      if (!r.lines?.some(line => line.pod)) item.append(el('p','No customer receipt recorded.'));
      for (const record of [...(r.movements || []),...(r.events || [])].filter(e => ['dispatch','pod','replace'].includes(e.action))) {
        item.append(facts([['Recorded source',el('span',record.source)],['Recorded at (UTC)',record.utc],['Reference',record.reference || record.shipment || record.id]]));
      }
      section.append(item);
    }
    return section;
  }

  // Keep constraints focused during rapid edits and accept only the latest result before saving.
  window.renderRescue = async function renderRescue(host,model,decisionId,query) {
    const root = el('section',null,'rc-console res-screen');
    host.replaceChildren(root);
    // 官方快照独立于 BR14 预算和执行状态，履约演练清空后仍能试算。
    if (!decisionId && query.get('view')==='coverage') return window.showCoverage(root,model);
    const heading = el('div',null,'rc-heading'), title = el('div');
    title.append(el('h1',decisionId ? 'Saved rescue decision' : 'Multi-order rescue'));
    heading.append(title,link('Kit coverage','#/rescue?view=coverage'),link('Command center','#/command'));
    const form = el('form',null,'res-controls');
    const budget = el('input'), pin = el('select');
    budget.type = 'number'; budget.min = '0'; budget.max = '999999999'; budget.step = '1'; budget.placeholder = 'No limit';
    budget.value = query.get('budget') || ''; pin.add(new Option('No protected order',''));
    form.append(field('Freight limit (CNY)',budget),field('Protect an order',pin));
    const status = el('p',null,'res-status'); status.setAttribute('role','status');
    const results = el('div'); root.append(heading,form,status,results);
    const benchmark = query.get('benchmark') === '1';
    const params = {budget:budget.value,pinned:query.get('pinned') || ''};
    let sequence = 0, timer;

    // Give public viewers the exact command to start an authorized session for a rehearsal order.
    function operatorHint(orders) {
      const block = el('div',null,'res-operator'), select = el('select'), code = el('code');
      for (const id of orders) select.add(new Option(id,id));
      const update = () => {code.textContent = './dispatch-session.py ' + select.value;};
      select.onchange = update; update();
      block.append(el('p','Use an order session to save a decision.'),field('Operator order',select),code);
      return block;
    }

    // Submit the displayed version and constraints, leaving a retry or recalculation path on failure.
    async function save(preview,strategy,b) {
      b.disabled = true;
      status.textContent = 'Saving decision…';
      const version = sequence;
      try {
        const payload = {version:preview.version,budget:params.budget === '' ? null : Number(params.budget),pinned:params.pinned,strategy};
        const response = await window.readSample('./rescue-decisions',{method:'POST',headers:{'Content-Type':'application/json','X-Basket-Rescue':'dispatch'},body:JSON.stringify(payload)});
        if (!root.isConnected || version !== sequence) return;
        if (response.status === 409) {
          results.replaceChildren();
          status.replaceChildren(el('span','Inputs changed. Run the comparison again.'),' ',button('Recalculate plans',refresh));
          return;
        }
        if (!response.ok) throw Error();
        const receipt = await response.json();
        if (!receipt.id) throw Error();
        location.hash = '#/rescue/' + encodeURIComponent(receipt.id);
      } catch {status.textContent = 'Decision could not be saved.';}
      finally {b.disabled = false;}
    }

    // Compare both strategies for the same orders and allow saving only eligible candidates.
    function paint(preview,decision) {
      const plans = preview.candidates;
      const orders = plans[0]?.orders.map(o => o.orderId) || [];
      pin.replaceChildren(new Option('No protected order',''),...orders.map(id=>new Option(id,id)));
      pin.value = decision ? decision.pinned ?? preview.pinned ?? plans[0]?.pinnedOrderId ?? '' : params.pinned;
      if (decision) {
        budget.value = decision.budget ?? preview.budget ?? plans[0]?.budgetCNY ?? '';
        budget.disabled = pin.disabled = true;
      }
      title.querySelector('p')?.remove();
      const version = el('p');
      version.append(el('span',benchmark ? 'Ten-order benchmark' : 'SCO rehearsal'),' · ',el('span','Input version'),' ',ref(preview.version));
      if (decision) version.append(' · ',el('span','Decision number'),' ',ref(decision.id));
      title.append(version);
      // 展示同一快照的差异与决策台，不在这里写入业务状态。
      results.replaceChildren(window.RescueDesk(preview,decision,model,refresh),impactPanel(preview.impact));
      if (decision) results.append(facts([['Saved by',decision.actor],['Saved at (UTC)',decision.savedUTC]]), link('New comparison','#/rescue'));
      const stock = panel('Shared supply'), chips = el('div',null,'res-chips');
      const pools = new Map(), highlighted = [];
      for (const plan of plans) for (const row of plan.orders) for (const s of sourcesFor(row)) pools.set(supplyKey(s),s);
      stock.append(el('p','Select a source to highlight competing orders.'),chips);
      const picked = el('output'); stock.append(picked);
      const board = el('div',null,'res-grid');
      const authorized = !benchmark && orders.includes(model.operatorOrder);
      for (const plan of plans) {
        const card = panel(strategies[plan.strategy] || plan.strategy);
        card.dataset.strategy = plan.strategy;
        const flags = el('p',null,'res-flags');
        flags.append(el('span',eligibility[plan.reasonCode] || (plan.eligible ? 'Eligible' : plan.reason),plan.eligible ? 'rc-pass' : 'rc-warn'));
        if (plan.strategy === preview.recommended) flags.append(el('strong','Recommended'));
        if (plan.strategy === decision?.strategy) flags.append(el('strong','Saved strategy'));
        card.append(flags,facts([['Whole orders on time',plan.wholeOrders+' / '+plan.orders.length],['Batch freight','CNY '+plan.freightCNY]]));
        for (const row of plan.orders) {
          const check = decision && decision.strategy === plan.strategy ? (order,b)=>handoff(decision.id,order,b,status) : null;
          const detail = orderDetail(row,check);
          if (row.orderId === plan.pinnedOrderId && !row.fulfilled) detail.open = true;
          highlighted.push({detail,order:row.orderId,keys:new Set(sourcesFor(row).map(supplyKey))});
          card.append(detail);
        }
        if (authorized && plan.eligible && !decision) card.append(button('Save this plan',e=>save(preview,plan.strategy,e.currentTarget)));
        board.append(card);
      }
      let selected = '';
      for (const [key,s] of pools) {
        const chip = button('',() => {
          selected = selected === key ? '' : key;
          for (const item of chips.children) item.setAttribute('aria-pressed',String(item.dataset.stock === selected));
          const orders = new Set();
          for (const {detail,order,keys} of highlighted) {
            const matches = keys.has(selected);
            detail.classList.toggle('res-match',matches);
            if (matches) orders.add(order);
          }
          picked.replaceChildren();
          if (selected) picked.append(el('span','Competing orders'),' · ',ref([...orders].join(', ')));
        });
        chip.dataset.stock = key; chip.setAttribute('aria-pressed','false');
        chip.append(el('span',kinds[s.kind]),' · ',ref(s.source),' · ',ref(s.sku),' × ',ref(s.units));
        chips.append(chip);
      }
      if (pools.size) results.append(stock);
      results.append(el('p','Scenario minutes from planning start','small'),board);
      if (!preview.recommended) results.append(el('p','No eligible strategy under these constraints.','rc-warn'));
      if (decision) results.append(actualPanel(decision.actual));
      else if (benchmark) results.append(el('p','Benchmark runs are read-only.'));
      else if (!authorized && orders.length) results.append(operatorHint(orders));
      results.dataset.version = String(preview.version);
    }

    // Render live and frozen plans consistently and keep an in-page retry after errors.
    async function refresh() {
      const token = ++sequence;
      delete results.dataset.version;
      results.replaceChildren();
      if (!budget.validity.valid) {budget.reportValidity(); status.textContent = ''; return;}
      status.textContent = 'Waiting for allocation…';
      try {
        const q = new URLSearchParams();
        if (benchmark) q.set('benchmark','1');
        if (params.budget !== '') q.set('budget',params.budget);
        if (params.pinned) q.set('pinned',params.pinned);
        const path = decisionId ? './rescue-decisions/' + encodeURIComponent(decisionId) : './rescue?' + q;
        const response = await window.readSample(path,{cache:'no-store'});
        if (!response.ok) throw Error();
        const data = await response.json();
        if (!root.isConnected || token !== sequence) return;
        paint(decisionId ? data.preview : data,decisionId ? data : null);
        status.replaceChildren();
      } catch {
        if (token === sequence && root.isConnected) status.replaceChildren(el('span','Rescue data unavailable.'),' ',button('Retry',refresh));
      }
    }
    // Clear stale results immediately and debounce rapid changes to the freight limit.
    function change() {
      clearTimeout(timer);
      ++sequence;
      params.budget = budget.value; params.pinned = pin.value;
      const active = new URLSearchParams();
      if (benchmark) active.set('benchmark','1');
      if (params.budget !== '') active.set('budget',params.budget);
      if (params.pinned) active.set('pinned',params.pinned);
      history.replaceState(history.state,'','#/rescue' + (active.size ? '?' + active : ''));
      results.replaceChildren(); delete results.dataset.version;
      status.textContent = 'Waiting for allocation…';
      timer = setTimeout(refresh,120);
    }
    budget.addEventListener('input',change); pin.addEventListener('change',change);
    form.onsubmit = e=>{e.preventDefault();clearTimeout(timer);refresh();};
    await refresh();
  };
})();
