// 在真实浏览器验证语言选择、恢复、深链接和表单草稿；测试全程只读取业务数据。
const assert = require('node:assert/strict');
const {chromium} = require('playwright');

const base = 'http://127.0.0.1:' + (process.env.BASKET_RESCUE_WEB_PORT || '52873') + '/basket-rescue/';

// 按浏览器语言首次进入；在同一控件上双向切换，确保仅改变展示文字。
async function verify(browser) {
  const context = await browser.newContext({locale:'zh-CN',viewport:{width:390,height:844}});
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  const switchTo = async lang => {
    await page.locator('[data-language="'+lang+'"]').click();
    await page.waitForFunction(l => document.documentElement.lang === l, lang);
  };
  await page.goto(base + '#/lots/PART004');
  await page.locator('.lot-grid').waitFor();
  assert.equal(await page.locator('html').getAttribute('lang'), 'zh-CN');
  assert.match(await page.locator('h1').innerText(), /[\u4e00-\u9fff]/u);
  const select = page.locator('#lot-search select');
  await select.selectOption('');
  const field = page.locator('#lot-search input[name=item]');
  await field.fill('BR-草稿-42');
  const hash = page.url();
  await switchTo('en');
  assert.equal(page.url(),hash);
  assert.equal(await field.inputValue(),'BR-草稿-42');
  assert.equal(await page.locator('h1').innerText(),'CrunchCo lot finder');
  await page.reload();
  await page.getByRole('heading',{name:'CrunchCo lot finder'}).waitFor();
  assert.equal(await page.locator('html').getAttribute('lang'),'en');

  // 同一采购回放内切换不得重置日期、当前采购单、已经展开的证据和手工修改的草稿。
  await page.goto(base+'#/forecast');
  await page.getByLabel('Review date').selectOption('2026-12-10');
  await page.waitForURL('**/*date=2026-12-10');
  await page.getByRole('region',{name:'Priority follow-ups'}).getByRole('link').first().click();
  await page.getByText('Contact supplier',{exact:true}).click();
  const draft=page.locator('.forecast-screen textarea'), orderUrl=page.url();
  const initial=await draft.inputValue();
  await switchTo('zh-CN');
  assert.notEqual(await draft.inputValue(),initial);
  assert.match(await draft.inputValue(),/[\u4e00-\u9fff]/u);
  await draft.fill('Buyer note 待确认');
  await switchTo('en');
  assert.equal(await draft.inputValue(),'Buyer note 待确认');
  assert.equal(page.url(),orderUrl);
  await page.getByRole('button',{name:'Download predictions'}).waitFor();
  assert.deepEqual(errors,[]);
  await context.close();
}

// 英文浏览器的首次展示与已选择中文的其他浏览器上下文互不影响。
async function run() {
  const browser=await chromium.launch({channel:'chrome'});
  try {
    await verify(browser);
    const page=await browser.newPage({locale:'en-US'});
    await page.goto(base+'#/warehouse');
    await page.getByRole('heading',{name:'Warehouse overview'}).waitFor();
    await page.locator('[data-language="zh-CN"]').click();
    await page.getByRole('link',{name:'批次查询',exact:true}).first().click();
    await page.locator('.lot-grid').waitFor();
    assert.equal(await page.locator('html').getAttribute('lang'),'zh-CN');
    console.log('PASS: browser language defaults, persistence, same-route switching, manual input, forecast drafts and accessible navigation');
  } finally {await browser.close();}
}
run().catch(error=>{console.error(error);process.exitCode=1;});
