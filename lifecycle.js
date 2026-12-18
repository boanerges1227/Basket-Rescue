(() => {
  'use strict';

  // Write all operator and shipment strings through textContent.
  function tag(name, text, className) {
    const element = document.createElement(name);
    if (text !== undefined) element.textContent = text;
    if (className) element.className = className;
    return element;
  }

  // Preserve original operator notes, names and document identifiers.
  function literal(value) {
    const node = tag('span', value);
    node.setAttribute('translate', 'no');
    return node;
  }

  // Keep labels and receipt values in separate nodes so language changes preserve the underlying evidence.
  function detailParts(...parts) {
    const result = document.createDocumentFragment();
    for (const part of parts.filter(Boolean)) {
      if (result.childNodes.length) result.append(' · ');
      result.append(part);
    }
    return result;
  }

  // Provide associated labels for accessible field names and keyboard selection and submission.
  function field(form, label, name, value = '', options = null) {
    const wrap = tag('label', label + ' ');
    const input = tag(options ? 'select' : 'input');
    input.name = name;
    input.setAttribute('aria-label', label);
    input.required = true;
    if (options) {
      options.forEach(([key, text]) => input.add(new Option(text, key)));
    } else {
      input.value = value;
      input.maxLength = name === 'reason' ? 500 : 120;
    }
    wrap.append(input);
    form.append(wrap);
    return input;
  }

  // Expose the recorded promise and leave timing unconfirmed on historical orders without one.
  function timing(value) {
    return value === '' || value == null ? 'Unconfirmed' : value ? 'On time' : 'Late / unresolved loss';
  }

  const titles = {alert:'Shortage issue opened', confirm:'Transfer reserved', ship:'Transfer shipped', receive:'Transfer received', assemble:'Baskets assembled', dispatch:'Sales order dispatched', claim:'Claim order', handoff:'Hand off order', pod:'Post customer receipt',
    replace:'Ship replacement', writeoff:'Write off discrepancy'};

  // Separate posted evidence from promises and include operator, UTC time, scenario minute and native references.
  function evidence(host, p) {
    host.append(tag('h2', 'Customer delivery & case history'));
    const facts = tag('dl', undefined, 'facts');
    const pairs = [['Owner', p.owner || 'Unassigned'], ['Delivery state', p.stage],
      ['Customer signed', p.receivedQty + ' / ' + p.orderedQty], ['Awaiting customer', p.awaitingQty],
      ['Unresolved discrepancy', p.exceptionQty], ['Written off', p.writtenOff],
      ['Dispatched by cutoff', timing(p.shippedOnTime)], ['Signed by delivery promise', timing(p.customerOnTime)]];
    pairs.forEach(([label, value]) => {
      const entry = tag('dd');
      entry.append(label === 'Owner' && p.owner ? literal(value) : String(value));
      facts.append(tag('dt', label), entry);
    });
    host.append(facts);
    if (p.receiptId) {
      const receipt = tag('a', 'Warehouse receipt #' + p.receiptId);
      receipt.href = '#/records/' + encodeURIComponent(p.receiptId);
      host.append(receipt);
    }
    if (p.decision && p.decision.reason) {
      const details = tag('details', undefined, 'item');
      // Translate system-generated reservation decisions and preserve free text from historical receipts.
      const reason = tag('p', p.decision.reason);
      if (!/^Waiting covers [\d.]+ of [\d.]+ baskets on time\. Transfer covers all /.test(p.decision.reason))
        reason.setAttribute('translate', 'no');
      details.append(tag('summary', 'Decision at reservation · plan #' + p.decision.planId),
        reason, tag('p', [p.decision.source,p.decision.capturedUTC].filter(Boolean).join(' · ')));
      for (const alt of p.decision.alternatives || []) {
        details.append(tag('p', alt.scenario + ' · wait ' + alt.wait.readyBaskets + ' baskets · transfer ' +
          alt.transfer.readyBaskets + ' baskets · CNY ' + alt.transfer.freightCNY));
      }
      host.append(details);
    }
    if (p.lines.length) {
      const list = tag('ul');
      for (const l of p.lines) {
        const row = tag('li');
        row.append(detailParts(literal(l.shipment), literal(l.sku + ' × ' + l.quantity),
          l.pod ? 'Signed ' + l.signed : 'Awaiting proof of delivery', l.pod && literal(l.pod)));
        list.append(row);
      }
      host.append(list);
    }
    if (!p.alerts?.length) host.append(tag('p','Shortage alert time · No recorded issue'));
    if (p.events.length || p.movements?.length || p.alerts?.length) {
      const list = tag('ol');
      // Keep actual UTC posting times separate from simulated elapsed minutes.
      const timeline = (p.alerts || []).concat(p.movements || [], p.events).sort((a,b) => a.utc.localeCompare(b.utc));
      for (const e of timeline) {
        const knownActor = ['Operator not recorded', 'Local IRIS session'].includes(e.actor) &&
          ['confirm','ship','receive','assemble','dispatch'].includes(e.action);
        const row = tag('li');
        row.append(detailParts(titles[e.action], e.actor && (knownActor ? e.actor : literal(e.actor)),
          e.utc ? e.utc + ' UTC' : 'Time unrecorded',
          e.action === 'handoff' && literal(e.beforeOwner + ' → ' + e.owner),
          e.minute !== undefined && ('scenario +' + e.minute + ' min'), e.outcome,
          e.quantity !== undefined && ('× ' + e.quantity), e.shipment && literal(e.shipment),
          e.reference && literal(e.reference), e.reason && literal(e.reason), e.id && literal(e.id), e.status));
        list.append(row);
      }
      host.append(tag('h3', 'Case events'), list);
    }
  }

  // Show actions for the current state and operator. SCO validates permission, quantity and version again.
  function actions(p, model) {
    if (model.operatorOrder !== p.order || ['Delivered','Closed with write-off'].includes(p.stage)) return [];
    if (!p.owner) return ['claim'];
    const result = [];
    if (model.operatorActor === p.owner) {
      result.push('handoff');
      if (p.awaitingQty) result.push('pod');
      if (p.exceptionQty && p.replacementStock) result.push('replace');
    }
    if (model.allowWriteoff && p.exceptionQty) result.push('writeoff');
    return result;
  }

  // Send integer quantities and scenario minutes. A zero signed quantity represents refused delivery.
  function numeric(form, label, name, min, max, value) {
    const input = field(form,label,name,String(value));
    input.type = 'number'; input.min = String(min); input.max = String(max); input.step = '1';
    return input;
  }

  // Restrict the shipment-line selector to pending receipts for the current order.
  function inputs(form, action, p) {
    if (action === 'claim') return;
    if (action === 'handoff') {
      field(form,'Next owner','owner');
      field(form,'Handoff reason','reason');
      return;
    }
    if (action === 'pod') {
      const pending = p.lines.filter(l => !l.pod);
      const line = field(form,'Shipment line','line','',pending.map(l => [l.id,l.id + ' · ' + l.quantity + ' baskets']));
      const outcome = field(form,'Delivery outcome','outcome','',[
        ['accepted','All accepted'],['short','Partial / short delivery'],['rejected','Refused'],['damaged','Damaged']]);
      const qty = numeric(form,'Quantity signed','quantity',0,pending[0].quantity,pending[0].quantity);
      const note = field(form,'Discrepancy note','reason');
      const update = () => {
        const max = pending.find(l => l.id === line.value).quantity;
        qty.max = max;
        if (outcome.value === 'accepted') qty.value = max;
        if (outcome.value === 'rejected') qty.value = '0';
        note.required = outcome.value !== 'accepted';
      };
      outcome.onchange = update; line.onchange = update; update();
    } else {
      const limit = action === 'replace' ? Math.min(p.exceptionQty,p.replacementStock) : p.exceptionQty;
      numeric(form,'Quantity','quantity',1,limit,limit);
      field(form,'Resolution reason','reason');
      if (action === 'replace') form.append(tag('p',p.replacementStock + ' unreserved finished baskets in the replacement bin.'));
    }
    field(form,action === 'writeoff' ? 'Approval reference' : 'Delivery reference','reference');
    numeric(form,'Scenario minute after planning start','minute',p.lastMinute,9999999,p.lastMinute);
    form.append(tag('p','Manual scenario record · ' + p.clock));
  }

  // Reuse the client request ID after transport errors so a committed event cannot be applied twice.
  window.mountLifecycle = async function mountLifecycle(root, order, model = {}) {
    const token = Symbol();
    root.lifecycleToken = token;
    async function render() {
      const response = await window.readSample('./lifecycle?' + new URLSearchParams({order}),{cache:'no-store'});
      if (!response.ok) throw Error('Unable to read order delivery history.');
      const p = await response.json();
      if (root.lifecycleToken !== token) return;
      const box = tag('section',undefined,'panel');
      const body = tag('div',undefined,'pad');
      box.append(body); root.replaceChildren(box); evidence(body,p);
      const options = actions(p,model);
      if (!options.length) return;
      const form = tag('form',undefined,'item'), labels = tag('div'),controls = tag('div');
      const choose = field(labels,'Case action','action','',options.map(op=>[op,titles[op]]));
      const button = tag('button','Post case action'),status = tag('p');
      button.type = 'submit'; status.setAttribute('role','status');
      function change() { controls.replaceChildren(); inputs(controls,choose.value,p); }
      choose.onchange = change; change();
      form.append(labels,controls,button,status); body.append(form);
      let previous = '', requestId = '';
      form.onsubmit = async event => {
        event.preventDefault(); button.disabled = true;
        const payload = Object.fromEntries(new FormData(form));
        payload.expectedVersion = p.version;
        ['minute','quantity'].forEach(k => { if (k in payload) payload[k] = Number(payload[k]); });
        if (['writeoff','replace'].includes(payload.action)) payload.line = p.order + '-1';
        const canonical = JSON.stringify(payload);
        if (previous !== canonical) { requestId = crypto.randomUUID(); previous = canonical; }
        payload.requestId = requestId;
        try {
          const answer = await window.readSample('./actions/' + encodeURIComponent(order) + '/lifecycle',{method:'POST',
            headers:{'Content-Type':'application/json','X-Basket-Rescue':'dispatch'},body:JSON.stringify(payload)});
          const result = await answer.json();
          if (!answer.ok || result.error) throw Error(result.error || 'Action not accepted.');
          // 指挥台只刷新一次，避免提前显示的新表单被下一次队列刷新覆盖。
          const updated=new CustomEvent('basket-lifecycle-updated',{bubbles:true,cancelable:true,detail:{order}});
          if (root.dispatchEvent(updated)) await render();
        } catch (err) { status.textContent = err.message; button.disabled = false; }
      };
    }
    try { await render(); } catch (err) { if (root.lifecycleToken === token) root.replaceChildren(tag('p',err.message)); }
  };
})();
