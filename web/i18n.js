// 页面按原始业务数据渲染。切换语言只更新现有文字节点，保留焦点、表单草稿、筛选与滑块。
(() => {
  'use strict';
  const preference = 'basket-rescue-language';
  const supported = ['zh-CN', 'en'];
  const labels = new Map();
  const patterns = [];
  const originals = new WeakMap();
  const attributes = ['aria-label', 'aria-description', 'aria-valuetext', 'placeholder', 'title', 'alt'];
  const excluded = 'script,style,code,pre,[translate="no"],[contenteditable="true"]';

  // Cookie 让同一主机下的只读看板和不同端口的操作员会话共享语言；禁用存储时仍可切换。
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
  // 原生看板回到工作台时携带界面语言，识别后恢复简洁的业务深链接。
  const entry = new URL(location.href);
  const linkedLanguage = entry.searchParams.get('lang');
  if (supported.includes(linkedLanguage)) {
    lang = linkedLanguage;
    savePreference(lang);
    entry.searchParams.delete('lang');
    history.replaceState(history.state,'', entry);
  }

  // 整句优先于模板，最后分别处理时间轴中独立的字段，保留原始编号、数值与空格。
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

  // 外层留白有时用于分隔链接或数量，翻译时仅替换中间的可见文字。
  function text(value) {
    if (lang === 'en' || typeof value !== 'string' || !/[a-z]/i.test(value)) return value;
    const key = value.trim();
    return value.replace(key, () => chinese(key));
  }

  // 按节点和属性分别保存原文；业务异步写入新内容时重新取源，确保往返切换无损。
  function update(node, field, current, write) {
    let record = originals.get(node);
    if (!record) { record = new Map(); originals.set(node, record); }
    const previous = record.get(field);
    const source = previous && previous.output === current ? previous.source : current;
    const output = text(source);
    record.set(field, {source, output});
    if (output !== current) write(output);
  }

  // 只改展示文字和辅助名称，不触碰表单值、URL、事件绑定与原生记录。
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

  // 刷新整个语言层，包括导航的选中项、屏幕阅读器语言以及窗口标题。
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

  // 每个界面登记自己领域的固定术语和带变量句式，共用语言选择及还原逻辑。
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

  // 记录本机偏好；即使浏览器禁用持久存储，本页仍能立即切换。
  function savePreference(next) {
    try { localStorage.setItem(preference,next); } catch {}
    try { document.cookie = preference + '=' + next + '; Path=/basket-rescue/; Max-Age=31536000; SameSite=Strict'; } catch {}
  }
  // 切换只更改展示语言，不会重复触发订单操作。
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
