// 使用独立会话验证采购日志写入权限、版本与刷新恢复，不读写其他项目的凭据。
const {chromium}=require('playwright');
const {spawn}=require('node:child_process');
const {once}=require('node:events');
const {createInterface}=require('node:readline');
const assert=require('node:assert/strict');
(async()=>{
  const browser=await chromium.launch({channel:'chrome'});
  const server=spawn('./dispatch-session.py',['BR14-B','--port','0','--actor','QA'],{stdio:['ignore','pipe','inherit']});
  try {
    const [link]=await once(createInterface({input:server.stdout}),'line');
    const page=await browser.newPage({locale:'en'});
    const base=new URL(link).origin+'/basket-rescue/';
    const url=base+'supplier-journal';
    assert.equal((await page.request.get(url)).status(),403);
    await page.goto(link);
    await page.waitForURL('**/basket-rescue/#/orders/**');
    await page.goto(base+'#/rescue?budget=20');
    await page.locator('#tab-supplier').click();
    await page.locator('#record').waitFor();
    const data=await (await page.request.get(url)).json();
    const key='QA-'+Date.now();
    await page.locator('#reference').fill(key);
    const response=page.waitForResponse(r=>r.url()===url&&r.request().method()==='POST');
    await page.locator('#record').click();
    assert.equal((await response).status(),200);
    await page.reload();
    await page.locator('#tab-ai').click();
    await page.locator('#intent-gap').click();
    assert.match(await page.locator('#reply').innerText(),/10/);
    await page.locator('#tab-supplier').click();
    await page.getByText(key,{exact:false}).waitFor();
    const newer=await (await page.request.get(url)).json();
    assert.equal(newer.revision,data.revision+1);
    assert.equal(newer.events.at(-1).actor,'QA');
    assert.equal((await page.request.post(url,{data:{}})).status(),403);
    console.log('BR16_OPERATOR_JOURNAL_OK');
  } finally {server.kill();await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
