// Update existing labels when switching languages so controls retain focus, drafts, filters and slider values.
(() => {
  'use strict';
  const preference = 'basket-rescue-language';
  const supported = ['zh-CN', 'en'];
  const labels = new Map();
  const patterns = [];
  const originals = new WeakMap();
  const attributes = ['aria-label', 'aria-description', 'aria-valuetext', 'placeholder', 'title', 'alt'];
  const excluded = 'script,style,code,pre,[translate="no"],[contenteditable="true"]';

  // Share language across ports on the same host using a cookie and allow switching when storage is disabled.
  function preferredLanguage() {
    let saved;
    try {
      const cookie = document.cookie.split('; ').find(item => item.startsWith(preference + '='));
      saved = cookie?.slice(preference.length + 1);
    } catch {}
    if (!supported.includes(saved)) {
      try { saved = localStorage.getItem(preference); } catch {}
    }
    if (supported.includes(saved)) return saved;
    for (const entry of navigator.languages || [navigator.language]) {
      if (/^zh(?:-|$)/i.test(entry)) return 'zh-CN';
      if (/^en(?:-|$)/i.test(entry)) return 'en';
    }
    return 'en';
  }
  let lang = preferredLanguage();
  // Restore the language carried by a native dashboard link and then shorten the business URL.
  const entry = new URL(location.href);
  const linkedLanguage = entry.searchParams.get('lang');
  if (supported.includes(linkedLanguage)) {
    lang = linkedLanguage;
    savePreference(lang);
    entry.searchParams.delete('lang');
    history.replaceState(history.state,'', entry);
  }

  // Prefer complete phrases, then templates and timeline fields, preserving identifiers, numbers and whitespace.
  function chinese(source) {
    if (labels.has(source)) return labels.get(source);
    for (const [expression, format] of patterns) {
      const match = expression.exec(source);
      if (match) return typeof format === 'function' ? format(...match) : source.replace(expression, format);
    }
    if (source.includes(' · ')) return source.split(' · ').map(chinese).join(' · ');
    if (source.startsWith('← ')) return '← ' + chinese(source.slice(2));
    if (source.endsWith(' →')) return chinese(source.slice(0,-2)) + ' →';
    return source;
  }

  // Translate visible text inside its surrounding whitespace to preserve spacing next to links and quantities.
  function text(value) {
    if (lang === 'en' || typeof value !== 'string' || !/[a-z]/i.test(value)) return value;
    const key = value.trim();
    return value.replace(key, () => chinese(key));
  }

  // Track original node and attribute values and rebase them when asynchronous business updates arrive.
  function update(node, field, current, write) {
    let record = originals.get(node);
    if (!record) { record = new Map(); originals.set(node, record); }
    const previous = record.get(field);
    const source = previous && previous.output === current ? previous.source : current;
    const output = text(source);
    record.set(field, {source, output});
    if (output !== current) write(output);
  }

  // Translate labels and accessible names while preserving form values, URLs, event handlers and records.
  function translateTree(node) {
    if (node.nodeType === Node.TEXT_NODE) {
      if (node.parentElement && !node.parentElement.closest(excluded + ',textarea') && node.data.trim())
        update(node, 'text', node.data, v => {node.data = v;});
      return;
    }
    if (node.nodeType !== Node.ELEMENT_NODE || node.closest(excluded)) return;
    if (node.hasAttribute('data-native-warehouse')) {
      const file = lang === 'zh-CN' ? 'Warehouse-zh-CN' : 'Warehouse';
      node.setAttribute('href','/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=Basket%20Rescue/' + file + '.dashboard');
    }
    for (const attr of attributes) {
      if (node.hasAttribute(attr)) update(node, attr, node.getAttribute(attr), v => node.setAttribute(attr, v));
    }
    for (const child of node.childNodes) translateTree(child);
  }

  const observer = new MutationObserver(changes => {
    for (const change of changes) {
      if (change.type === 'childList') {
        for (const node of change.addedNodes) if (node.isConnected) translateTree(node);
      } else if (change.type === 'attributes') {
        const node = change.target, field = change.attributeName;
        if (node.hasAttribute(field) && !node.closest(excluded))
          update(node, field, node.getAttribute(field), v => node.setAttribute(field,v));
      } else if (change.target.isConnected) translateTree(change.target);
    }
  });

  // Refresh navigation, document language, accessible labels and window title.
  function paint() {
    document.documentElement.lang = lang;
    for (const button of document.querySelectorAll('[data-language]'))
      button.setAttribute('aria-pressed', String(button.dataset.language === lang));
    translateTree(document.documentElement);
    const current = document.querySelector('.bar nav [aria-current]');
    if (current) {
      const nav = current.parentElement, item = current.getBoundingClientRect(), bounds = nav.getBoundingClientRect();
      if (item.left < bounds.left) nav.scrollLeft += item.left - bounds.left;
      else if (item.right > bounds.right) nav.scrollLeft += item.right - bounds.right;
    }
  }

  // Register domain labels and variable expressions with the shared translation and restoration mechanism.
  function add(dictionary, templates = []) {
    for (const [en, zh] of Object.entries(dictionary)) labels.set(en, zh);
    patterns.push(...templates);
  }
  window.BasketI18n = {add, text, get lang() { return lang; }};
  add({
    'Command center':'救援指挥台', 'Forecast':'采购预测', 'Warehouse':'仓库', 'Lot finder':'批次查询',
    'Risk orders':'风险订单', 'Execution log':'执行日志', 'Language':'语言',
    'Main navigation':'主导航', 'Dispatch console':'调度工作台', 'Loading orders…':'正在加载订单…',
    'Start link expired.':'启动链接已过期。', 'Use the local session address.':'请使用本地会话地址。'
  });

  // Persist the local preference when storage is available and always apply it in the current tab.
  function savePreference(next) {
    try { localStorage.setItem(preference,next); } catch {}
    try { document.cookie = preference + '=' + next + '; Path=/basket-rescue/; Max-Age=31536000; SameSite=Strict'; } catch {}
  }
  // Switching the display language must never repeat an order action.
  function switchLanguage(next) {
    if (!supported.includes(next)) return;
    savePreference(next);
    if (lang === next) return;
    lang = next;
    paint();
    document.dispatchEvent(new CustomEvent('basket-language-change',{detail:{lang}}));
  }

  document.querySelector('[data-language-picker]').addEventListener('click', event => {
    const button = event.target.closest('[data-language]');
    if (button) switchLanguage(button.dataset.language);
  });
  observer.observe(document.documentElement, {subtree:true, childList:true, characterData:true,
    attributes:true, attributeFilter:attributes});
  document.addEventListener('DOMContentLoaded', paint, {once:true});
  paint();
})();
