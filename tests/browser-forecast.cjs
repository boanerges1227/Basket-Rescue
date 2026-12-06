// Check live forecast navigation, cutoff evidence, CSV export, supply simulation and holdout evaluation.
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const { chromium } = require('playwright');

async function verify() {
  const base = process.env.BR_FORECAST_BASE ||
    'http://127.0.0.1:' + (process.env.BASKET_RESCUE_WEB_PORT || '52873') + '/basket-rescue/';
  const browser = await chromium.launch({channel: 'chrome'});
  try {
    const page = await browser.newPage({locale:'en-US',viewport: {width: 390, height: 844}});
    await page.goto(base + '#/forecast');
    await page.getByRole('heading', {name: 'Purchase risk forecast'}).waitFor();
    await page.getByText('Rule-based ranking', {exact: false}).first().waitFor();
    assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1),
      'Mobile forecast must keep wide tables and navigation inside scroll regions');
    await page.getByLabel('Review date').selectOption('2026-12-10');
    const first = page.getByRole('region', {name: 'Priority follow-ups'}).getByRole('link').first();
    await page.waitForURL('**/*#/forecast?date=2026-12-10');
    await page.getByText(/End-of-day observation · Requested 2026-12-11/).waitFor();
    const id = await first.textContent();
    await first.click();
    await page.getByRole('heading', {name: 'Purchase order ' + id, exact: true}).waitFor();
    await page.reload();
    await page.getByRole('heading', {name: 'Purchase order ' + id, exact: true}).waitFor();
    await page.getByText('Contact supplier', {exact: true}).click();
    assert.ok((await page.getByRole('textbox', {name: 'Supplier follow-up draft'}).inputValue()).includes(id));
    await page.getByText('Simulate alternative supply', {exact: true}).click();
    const quantity = page.getByRole('spinbutton', {name: 'Alternative quantity'});
    const gap = Number(await quantity.inputValue());
    assert.ok(gap > 0);
    await quantity.fill('0');
    assert.ok((await page.locator('output').textContent()).includes('remaining: ' + gap + ' '));
    await quantity.fill(String(gap));
    assert.ok((await page.locator('output').textContent()).includes('remaining: 0 '));
    await page.getByText('Review actual receipts on 2026-12-11', {exact: true}).click();
    await page.getByRole('heading', {name: 'Due-date evidence'}).waitFor();
    await page.getByText('Backtest · model vs rules', {exact: true}).click();
    await page.getByText('Top-five hits: rules 27, model 28.', {exact: true}).waitFor();
    const pending = page.waitForEvent('download');
    await page.getByRole('button', {name: 'Download predictions'}).click();
    const file = await pending;
    assert.equal(file.suggestedFilename(), 'purchase-risk-2026-12-10.csv');
    const csv = await fs.readFile(await file.path(), 'utf8');
    assert.ok(csv.includes(id) && csv.includes('missing_at_due'));
    console.log('PASS: forecast dates, order evidence, mobile navigation, CSV, gap simulation and holdout comparison');
  } finally {
    await browser.close();
  }
}

verify().catch(error => { console.error(error); process.exitCode = 1; });
