// Verify native BI using caller-supplied credentials and read-only warehouse data.
const assert = require('node:assert/strict');
const { chromium } = require('playwright');

// Sign in to the portal and check the four widgets, 54 lots and links to the workspace.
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
    // Compare each native widget with the deduplicated counts from the same workspace instance.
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
    // Switch dashboard language and verify Chinese KPI labels, lot detail, counts and workspace return language.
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
    // Check every action route, including the lot SKU and shipment receipt links.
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
