// 发运后检查历史快照失效、原选择、真实签收凭据与独立销售对账入口。
const {chromium}=require('playwright');
const assert=require('node:assert/strict');
const fs=require('node:fs');
(async()=>{
  const browser=await chromium.launch({channel:'chrome'});
  const page=await browser.newPage({locale:'en'});
  page.setDefaultTimeout(4500);
  const race=JSON.parse(fs.readFileSync(process.argv[2]));
  const base='http://127.0.0.1:'+process.env.BASKET_RESCUE_WEB_PORT+'/basket-rescue/';
  try{
    await page.goto(base+'#/rescue/'+race.decision);
    await page.locator('#stale').waitFor();
    const file=page.waitForEvent('download');await page.locator('#export-review').click();
    const data=JSON.parse(fs.readFileSync(await (await file).path()));
    assert.equal(data.current,false);
    assert.ok(data.strategy);
    assert.ok(data.actual.find(x=>x.order===race.winner).lines.some(x=>x.pod));
    await page.goto(base+'#/rescue');await page.locator('#tab-sales').click();
    await page.locator('#sales-summary').waitFor();
    console.log('BR16_STALE_SIGNED_OK');
  } finally {await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
