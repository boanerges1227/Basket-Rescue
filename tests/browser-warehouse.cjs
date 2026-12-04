// 在真实原生 BI 页面验收仓库看板。账号和密码由运行者传入，测试不创建用户或修改业务数据。
const assert = require('node:assert/strict');
const { chromium } = require('playwright');

// 已授权的门户用户登录后，核对四个部件、54 条批次明细及其通往业务工作台的链接。
async function verifyWarehouse() {
  const { BR_BI_USER: user, BR_BI_PASSWORD: password } = process.env;
  assert(user && password, 'Provide BR_BI_USER and BR_BI_PASSWORD for a BI viewer');
  const origin = 'http://127.0.0.1:' + (process.env.BASKET_RESCUE_WEB_PORT || '52873');
  const dashboard = origin + '/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=Basket%20Rescue/Warehouse.dashboard';
  const browser = await chromium.launch({ channel: 'chrome' });
  try {
    const page = await browser.newPage({ locale:'en-US', viewport: { width: 1280, height: 760 } });
    await page.goto(dashboard);
    await page.locator('input[type=password]').fill(password);
    await page.locator('input[type=text]').first().fill(user);
    await page.locator('input[type=password]').press('Enter');
    const shortLots = page.getByRole('cell', { name: '54', exact: true });
    await shortLots.waitFor();
    await page.getByRole('rowheader', { name: 'SUP-0006', exact: true }).waitFor();
    await page.getByRole('columnheader', { name: 'Shipped by cutoff', exact: true }).waitFor();
    // 从业务工作台取得同一实例的去重计数，逐项对照实时原生看板。
    const summary = await page.request.get(origin + '/basket-rescue/data?view=warehouse');
    assert.equal(summary.status(), 200);
    const state = await summary.json();
    const kpiTable = page.getByRole('columnheader', { name: 'Open shortage orders', exact: true }).locator('xpath=ancestor::table[1]');
    const kpiCells = await kpiTable.locator('tr').last().getByRole('cell').allTextContents();
    assert(kpiCells.every(value => /^\d+$/.test(value.trim())), "KPI cells must contain numeric values");
    assert.deepEqual(kpiCells.map(Number), [state.openOrders, state.savedOrders]);
    await shortLots.click();
    await page.getByRole('button', { name: 'Show selected lots' }).click();
    const lot = page.getByRole('cell', { name: 'd205327a-20e4-4eb7-a7a7-1fb601614e7a', exact: true });
    await lot.waitFor();
    const row = lot.locator('xpath=ancestor::tr[1]');
    for (const value of ['PART004', 'LOC-WARE-001', '2027-01-01 11:05:00', '70.00', 'short-life']) {
      assert.equal(await row.getByRole('cell', { name: value, exact: true }).count(), 1);
    }
    assert.equal(await page.getByRole('cell', { name: 'short-life', exact: true }).count(), 54);
    // 在原生看板内切换语言后，用相同的计数和批号核对中文 KPI、明细和返回工作台的语言。
    await page.goto(dashboard);
    await page.getByRole('button',{name:'中文',exact:true}).click();
    const chineseDashboard = dashboard.replace('Warehouse.dashboard','Warehouse-zh-CN.dashboard');
    await page.waitForURL(chineseDashboard);
    await page.getByRole('rowheader',{name:'临期（21 天内）',exact:true}).waitFor();
    const chineseKpi = page.getByRole('columnheader',{name:'未结缺料订单',exact:true}).locator('xpath=ancestor::table[1]');
    assert.deepEqual((await chineseKpi.locator('tr').last().getByRole('cell').allTextContents()).map(Number),kpiCells.map(Number));
    await page.getByRole('cell',{name:'54',exact:true}).click();
    await page.getByRole('button',{name:'查看选中批次'}).click();
    await page.getByRole('columnheader',{name:'批次编号',exact:true}).waitFor();
    await lot.waitFor();
    assert.equal(await page.getByRole('cell',{name:'临期（21 天内）',exact:true}).count(),54);
    await page.goto(chineseDashboard);
    await page.getByRole('button',{name:'查询 PART004 批次'}).click();
    await page.locator('.lot-grid').waitFor();
    if (await page.locator('html').getAttribute('lang') !== 'zh-CN') throw Error('Chinese BI link lost the language preference');
    await page.goto(chineseDashboard);
    await page.getByRole('button',{name:'English',exact:true}).click();
    await page.waitForURL(dashboard);
    // 每个操作按钮都必须抵达对应的业务路由；包括批次 SKU 和发运凭据。
    for (const [name, path] of [
      ['Find PART004 lot', 'lots/PART004'], ['Purchase orders and receipts', 'suppliers'],
      ['LOC-WARE-001 alert history', 'warehouse'], ['Open risk orders', 'risks'], ['Shipment receipts', 'records'],
    ]) {
      await page.goto(dashboard);
      await page.getByRole('button', { name, exact: true }).click();
      await page.waitForURL(u => u.origin === origin && u.pathname === '/basket-rescue/' && u.hash === '#/' + path);
    }
    console.log('PASS: English and Chinese native BI, KPI counts, 54-row drilldown, boundary lot and language-aware action links');
  } finally {
    await browser.close();
  }
}

verifyWarehouse().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
