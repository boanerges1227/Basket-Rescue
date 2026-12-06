// Exercise the native product picker, manual item entry and date boundary in a mobile browser.
// Check catalog selection, manual SKU entry and packing-date eligibility boundaries on a narrow screen.
const assert = require('node:assert/strict');
const { chromium } = require('playwright');

async function checkLotFinder() {
  const base = `http://127.0.0.1:${process.env.BASKET_RESCUE_WEB_PORT || '52873'}/basket-rescue/`;
  const browser = await chromium.launch({channel: 'chrome'});
  try {
    const page = await browser.newPage({locale:'en-US',viewport: {width: 390, height: 844}});
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    await page.goto(base + '#/lots');
    const product = page.getByRole('combobox', {name: 'Product', exact: true});
    const submit = page.getByRole('button', {name: 'Find lot', exact: true});
    const pick = page.getByRole('heading', {name: 'Next eligible lot'});
    await pick.waitFor();
    assert.equal(await product.locator('option').count(), 17);
    assert(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth));

    await product.selectOption('');
    await page.getByRole('textbox', {name: 'Item ID', exact: true}).fill('BR-UNKNOWN-ROW');
    await submit.click();
    await page.getByRole('heading', {name: 'No eligible lot'}).waitFor();

    await product.selectOption('PART004');
    await pick.waitFor();
    await page.getByLabel('Packing date').fill('2026-12-14');
    await submit.click();
    await page.getByText('2027-01-14', {exact: true}).waitFor();
    assert.equal(await page.getByRole('heading', {name: /Shelf-life check/}).count(), 0);

    await page.getByRole('link', {name: 'Risk orders', exact: true}).click();
    await page.getByRole('link', {name: 'Shared-stock replay', exact: true}).click();
    await page.getByText('Recommendation · Transfer').waitFor();
    await page.goto(base + '#/risks/lots');
    await pick.waitFor();
    assert.deepEqual(errors, []);
    console.log('PASS: mobile lot finder, custom item, dated lookup and navigation');
  } finally {
    await browser.close();
  }
}

checkLotFinder().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
