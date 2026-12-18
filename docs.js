(() => {
  'use strict';
  const $ = selector => document.querySelector(selector);
  const form = $('form'), status = $('[role=status]');
  let sequence = 0, path, operation;
  const zh = () => BasketI18n.lang === 'zh-CN';
  BasketI18n.add({'Warehouse API explorer':'仓库接口查询','Read-only · SCO / SC':'只读 · SCO / SC',
    'Run query':'执行查询','Loading…':'正在查询…','Query unavailable':'查询不可用',
    'SCO replay · Sample data only':'SCO 回放 · 仅限样本数据'});

  // Build a same-origin GET from the schema. 路径与查询参数分开编码，禁止任意地址。
  function endpoint() {
    let route = path;
    const query = new URLSearchParams();
    for (const parameter of operation.parameters) {
      const value = form.elements.namedItem(parameter.name).value.trim();
      if (parameter.in === 'path') {
        if (value === '.' || value === '..') throw Error();
        route = route.replace('{' + parameter.name + '}', encodeURIComponent(value));
      } else if (value) query.set(parameter.name,value);
    }
    return '.' + route + (query.size ? '?' + query : '');
  }

  // Invalidate the previous result on every edit. 输入变化时丢弃上一请求的结果。
  function reset() {
    ++sequence;
    status.textContent = $('pre').textContent = $('#answer').textContent = '';
    try { $('#url').textContent = 'GET ' + endpoint(); }
    catch { $('#url').textContent = ''; }
  }

  // Derive the decision directly from the response. 只展示本次返回的业务结论。
  function explain(data) {
    if (Array.isArray(data.rows) && data.manifest) return data.day + (zh() ? ' · 未签收发运行 ' : ' · Unconfirmed lines ') + data.rows.length;
    if (data.lot) return data.item + ' · ' + data.lot.available + ' ' + data.lot.unit + ' · ' + data.lot.expiresOn;
    if (data.orders) return data.supplier + (zh() ? ' · 待追单 ' : ' · Outstanding ') +
      data.orders.filter(row => row.status === 'outstanding').length;
    if (Array.isArray(data.totals) && data.snapshotHash) return data.day + (zh() ? ' · 欠发订单 ' : ' · Open orders ') + data.totals[2];
    if (data.candidates) return (zh() ? '推荐方案 · ' : 'Recommended · ') + (data.recommended || '—');
    return '';
  }

  // Show HTTP errors without interpreting response fields as markup. 错误和响应均以纯文本呈现。
  form.onsubmit = async event => {
    event.preventDefault();
    reset();
    const request = sequence;
    status.textContent = 'Loading…';
    try {
      const url = endpoint();
      const response = await window.readSample(url,{cache:'no-store'});
      const data = await response.json();
      if (request !== sequence) return;
      status.textContent = 'HTTP ' + response.status;
      $('pre').textContent = JSON.stringify(data,null,2);
      if (response.ok) $('#answer').textContent = explain(data);
    } catch {
      if (request === sequence) status.textContent = 'Query unavailable';
    }
  };
  form.oninput = reset;

  // Rebuild only the selected operation's form. 按接口定义生成表单和示例参数。
  function select(route, op, button) {
    path = route;
    operation = op;
    for (const b of $('#routes').children) b.setAttribute('aria-pressed',String(b === button));
    $('#title').textContent = op.summary;
    $('#fields').replaceChildren();
    for (const p of op.parameters) {
      const label = document.createElement('label'), input = document.createElement('input');
      label.textContent = p.name + (p.required ? ' *' : '');
      input.name = p.name;
      input.required = p.required;
      const seed = new URLSearchParams(location.search);
      input.value = route === '/lots/next' && seed.has(p.name) ? seed.get(p.name) : p.example || '';
      label.append(input);
      $('#fields').append(label);
    }
    form.querySelector('button').disabled = false;
    reset();
  }

  // Render an operation for each installed read endpoint. 自动发现已安装的只读接口。
  async function init() {
    const spec = await (await window.readSample('./openapi.json')).json();
    const routes = Object.entries(spec.paths).filter(([route,item]) =>
      // 允许销售和在途快照的固定文件名，不放开任意带点路径。
      (['/sales.json','/inbound.json'].includes(route) || /^\/[a-zA-Z0-9_{}\/-]+$/.test(route)) && item.get);
    routes.sort(([a],[b]) => Number(b === '/lots/next') - Number(a === '/lots/next'));
    for (const [route,{get:op}] of routes) {
      if (op['x-zh']) BasketI18n.add({[op.summary]:op['x-zh']});
      const button = document.createElement('button'), code = document.createElement('code');
      button.textContent = op.summary;
      code.textContent = 'GET ' + route;
      button.append(code);
      button.onclick = () => select(route,op,button);
      $('#routes').append(button);
    }
    $('#routes').firstElementChild.click();
  }
  init().catch(() => { status.textContent = 'Query unavailable'; });
})();
