'use strict';
// dual.solve 与穷举 oracle 对照：补量=Pareto 前沿，每种补量只回一组名单。
const test = require('node:test');
const assert = require('node:assert/strict');
const dual = require('../web/dual.js');
const solve = dual.solve || dual;
const key = e => `${e.A},${e.B}`;
const O = (id, a, b) => ({ id, date: '2026-12-11', needs: { A: a, B: b }, baskets: 1 });
const mkPool = (orders, A = 1, B = 1) =>
  ({ orders, stock: { A, B }, shortages: [{ sku: 'A' }, { sku: 'B' }], issues: [] });
// 按 id 重算补量：累计需求-库存后逐料取非负；baskets 均为 1，单/件口径一致。
function extraOf(pool, ids) {
  const by = new Map(pool.orders.map(o => [o.id, o]));
  let a = 0, b = 0;
  for (const id of ids) {
    const o = by.get(id);
    if (o) { a += o.needs.A || 0; b += o.needs.B || 0; }
  }
  return { A: Math.max(0, a - pool.stock.A), B: Math.max(0, b - pool.stock.B) };
}
// oracle：子集枚举→必保并集且至少 target 单→Pareto 过滤→同补量仅留一组。
function oracle(pool, base, opt) {
  const n = pool.orders.length, must = [...new Set([...(base.ids || []), ...(opt.pinnedIds || [])])];
  const feas = [];
  for (let m = 0; m < 1 << n; m++) {
    const ids = pool.orders.filter((_, i) => m & (1 << i)).map(o => o.id);
    if (ids.length < opt.target || must.some(id => !ids.includes(id))) continue;
    feas.push({ ids, extra: extraOf(pool, ids) });
  }
  const nd = feas.filter(c => !feas.some(d =>
    d.extra.A <= c.extra.A && d.extra.B <= c.extra.B &&
    (d.extra.A < c.extra.A || d.extra.B < c.extra.B)));
  return [...new Map(nd.map(c => [key(c.extra), c])).values()];
}
// 断言：route 自洽、含必保并集，且补量集合与 oracle 前沿完全一致。
function check(pool, base, opt) {
  const exp = oracle(pool, base, opt).map(c => key(c.extra)).sort();
  const res = solve(pool, base, opt);
  assert.equal(res.status, 'ok');
  assert.ok(Array.isArray(res.routes));
  const must = [...new Set([...(base.ids || []), ...(opt.pinnedIds || [])])];
  const ids = new Set(pool.orders.map(o => o.id)), got = new Map();
  for (const r of res.routes) {
    const k = key(r.extra);
    assert.ok(!got.has(k), `重复补量组合 ${k}`);
    got.set(k, r.extra);
    assert.ok(Array.isArray(r.ids) && new Set(r.ids).size === r.ids.length && r.ids.length >= opt.target);
    must.forEach(id => assert.ok(r.ids.includes(id), `缺少必保 ${id}`));
    r.ids.forEach(id => assert.ok(ids.has(id), `未知 id ${id}`));
    assert.deepEqual(extraOf(pool, r.ids), { A: r.extra.A, B: r.extra.B });
  }
  assert.deepEqual([...got.keys()].sort(), exp);
  return res;
}
// 用例1：3 单/库存各 1/target=2；预期 {(1,1),(2,0),(0,2)} 三组互不支配。
test('互补需求产生三组不可支配补量', () => {
  const pool = mkPool([O('o1', 2, 0), O('o2', 0, 2), O('o3', 1, 1)]);
  const res = check(pool, { ids: [] }, { target: 2, maxLoss: 0, pinnedIds: [] });
  assert.deepEqual(res.routes.map(r => key(r.extra)).sort(), ['0,2', '1,1', '2,0']);
});
// 用例2：z 单被库存完全覆盖，但总量 A=4>1、B=4>1；target=1；预期仅 (0,0)。
test('零补量组合支配其余', () => {
  const pool = mkPool([O('z', 1, 1), O('x', 3, 0), O('y', 0, 3)]);
  const res = check(pool, { ids: [] }, { target: 1, maxLoss: 0, pinnedIds: [] });
  assert.deepEqual(res.routes.map(r => key(r.extra)), ['0,0']);
});
// 用例3：base=[a,c] 与 pinned=[c,a] 重叠且乱序；预期必保并集 {a,c}，顺序不影响结果。
test('必保重叠与乱序', () => {
  const os = [O('a', 2, 0), O('b', 0, 2), O('c', 1, 1)];
  const opt = { target: 2, maxLoss: 0, pinnedIds: ['c', 'a'] };
  const r1 = check(mkPool(os), { ids: ['a', 'c'] }, opt);
  const r2 = check(mkPool([os[2], os[0], os[1]]), { ids: ['c', 'a'] }, { ...opt, pinnedIds: ['a', 'c'] });
  assert.deepEqual(r1.routes.map(r => key(r.extra)).sort(), r2.routes.map(r => key(r.extra)).sort());
});
// 用例4：固定种子随机样本，逐组与 oracle 对照；强制两料总需求>库存，含零用量单。
test('确定性随机样本对照', () => {
  let s = 20261211;
  const rnd = n => (s = (Math.imul(s, 1664525) + 1013904223) >>> 0) % n;
  for (let t = 0; t < 30;) {
    const n = 3 + rnd(4), orders = [];
    let ta = 0, tb = 0;
    for (let i = 0; i < n; i++) {
      const z = rnd(6) === 0, a = z ? 0 : rnd(3), b = z ? 0 : rnd(3);
      ta += a; tb += b;
      orders.push(O(`r${t}_${i}`, a, b));
    }
    const sa = rnd(2), sb = rnd(2);
    if (ta <= sa || tb <= sb) continue; // 总需求两料均须大于库存，否则重抽
    const ids = orders.map(o => o.id), m = rnd(3);
    const pin = ids.filter((_, i) => i < m);
    const base = ids.filter((_, i) => i < m && rnd(2) === 0);
    const target = Math.max(pin.length, 1 + rnd(Math.min(3, n)));
    check(mkPool(orders, sa, sb), { ids: base }, { target, maxLoss: 0, pinnedIds: pin });
    t++;
  }
});