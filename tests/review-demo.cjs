// Exercise the deployed demo with a guest browser. 使用全新浏览器上下文核验只读演练。
const {chromium} = require('playwright');
const assert = require('node:assert/strict');
const base = process.argv[2] || 'http://127.0.0.1:52960/';
(async () => {
  const browser = await chromium.launch({channel:'chrome',headless:true});
  try {
    const page = await browser.newPage({locale:'en-US', viewport:{width:1360,height:900}});
    const errors = [];
    page.on('pageerror',e=>errors.push(e.message));
    page.on('request',r=>{if(r.method()!=='GET')errors.push(r.method());});
    const visit=async suffix=>{await page.goto(base+suffix,{waitUntil:'domcontentloaded'});};
    const see=async text=>page.getByText(text,{exact:true}).first().waitFor({timeout:20000});
    if (!process.env.BR_DOCS_ONLY) {
      await visit('#/command/BR-LOT-001');
      const slider=page.getByRole('slider');
      await slider.waitFor({timeout:20000});
      const start=await slider.inputValue();
      await slider.press('ArrowRight');
      assert.notEqual(await slider.inputValue(),start);
      await visit('#/suppliers');
      await see('79.40%');
      await page.getByRole('link',{name:'SUP-0003'}).click();
      await see('8 orders');
      await page.locator('tbody a').first().click();
      await see('Purchase lines');
      await visit('#/lots/PART004');
      await see('93');
      await see('70 Each');
      await page.locator('input[type=date]').fill('2026-12-10');
      await page.locator('#lot-search button').click();
      await see('70');
      await visit('#/forecast');
      await see('Download predictions');
      console.log('PASS: supplier OTIF, 8 outstanding, PO lines, 21-day boundary and forecast');
    }
    await visit(process.env.BR_DOCS_PATH || 'docs.html');
    await page.getByRole('button',{name:'Run query'}).click();
    await see('HTTP 200');
    // 静态样例不提供需要已保存决策编号的两个查询。
    const routeCount=await page.locator('#routes button').count();
    assert.equal(routeCount, process.env.BR_DOCS_PATH==='docs'?11:9);
    console.log('GET controls',routeCount);
    assert.equal(JSON.parse(await page.locator('pre').innerText()).lot.available,93);
    await page.locator('#routes button').filter({hasText:'/sales.json'}).click();
    await page.getByRole('button',{name:'Run query'}).click();
    await see('2026-12-11 · Open orders 113');
    await page.locator('#routes button').filter({hasText:'/inbound.json'}).click();
    await page.getByRole('button',{name:'Run query'}).click();
    await see('2026-12-11 · Unconfirmed lines 21');
    await page.locator('#routes button').filter({hasText:'/suppliers'}).click();
    await page.getByRole('button',{name:'Run query'}).click();
    await see('SUP-0003 · Outstanding 8');
    await page.locator('input[name=supplier]').fill('SUP-0001');
    assert.equal(await page.locator('pre').innerText(),'');
    await page.getByRole('button',{name:'中文'}).click();
    await page.getByRole('button',{name:'执行查询'}).click();
    await see('SUP-0001 · 待追单 4');
    await page.setViewportSize({width:390,height:844});
    assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
    console.log('PASS: OpenAPI interactive lot lookup, supplier switch, stale result clearing, Chinese mobile layout');
    if (process.env.BR_DOCS_ONLY) return;
    await page.getByRole('button',{name:'English'}).click();
    await visit('#/rescue');
    await see('Recommended');
    await page.locator('.res-controls input').fill('19');
    await see('No eligible strategy under these constraints.');
    await page.locator('.res-controls input').fill('20');
    await see('Recommended');
    await page.locator('[data-strategy="whole-orders"] strong').filter({hasText:'Recommended'}).waitFor();
    await page.locator('.res-controls select').selectOption('BR14-A');
    await see('Recommended');
    await page.locator('[data-strategy="deadline"] strong').filter({hasText:'Recommended'}).waitFor();
    // 公开快照可逐单试算，但不能创建本机复核任务。
    await visit('#/rescue?view=coverage');
    await page.locator('#cv-min').waitFor();
    assert.deepEqual(await page.locator('#cv-A, #cv-B, #cv-C').allTextContents(),['104','108','108']);
    assert.equal(await page.locator('[data-action=create]').count(),0);
    assert.deepEqual(errors,[]);
    console.log('PASS: freight threshold, protected order, no browser errors or write requests');
  } finally { await browser.close(); }
})().catch(e=>{console.error(e);process.exitCode=1;});
