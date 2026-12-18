// 使用两个本机身份并发提交，核对原生工单、交接、结案与访客边界。
const {chromium}=require('playwright');
const {spawn}=require('node:child_process');
const {once}=require('node:events');
const {createInterface}=require('node:readline');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const servers=[];
(async()=>{
 const browser=await chromium.launch({channel:'chrome'});
 try {
   // 临时进程只监听回环地址，每个身份使用独立浏览器上下文。
   async function session(name,lead=false) {
     const server=spawn('./dispatch-session.py',['--coverage-review','--port','0','--actor',name,...(lead?['--supervisor']:[])],{stdio:['ignore','pipe','inherit']});
     servers.push(server);
     const [link]=await Promise.race([once(createInterface({input:server.stdout}),'line'),once(server,'exit').then(()=>{throw Error('Review session failed to start')})]);
     const page=await browser.newPage({locale:'en'}), origin=new URL(link).origin;
     page.setDefaultTimeout(15000);
     const url=origin+'/basket-rescue/coverage-review';
     assert.equal((await page.request.get(url)).status(),403);
     await page.goto(link);
     const send=async data=>{
       const r=await page.request.post(url,{headers:{'X-Basket-Rescue':'dispatch',Origin:origin},data});
       return {code:r.status(),body:await r.json()};
     };
     assert.equal((await page.request.post(url,{data:{}})).status(),403);
     assert.equal((await page.request.post(origin+'/basket-rescue/rescue-decisions',{headers:{Origin:origin,'X-Basket-Rescue':'dispatch'},data:{}})).status(),403);
     return {page,send,url,name};
   }
   const a=await session('Alex'), b=await session('Bee',true);
   const snapshotHash=require('../web/sales.json').snapshotHash;
   // 随机选用基线内不消耗瓶颈物料的订单，使重复验收保持独立。
   const C=require('../web/coverage.js'), pool=C.buildPool(require('../web/sales.json'));
   const pinnedIds=pool.orders.filter(o=>!o.needs.PART001).filter(()=>Math.random()<.35).map(o=>o.id);
   const input={kind:'create',snapshotHash,basis:'requested',target:108,maxLoss:0,packDay:'2026-12-11',
     pinnedIds,heldIds:[],due:'2026-12-11T13:00Z',expectedRevision:0,requestId:randomUUID()};
   // 即使是获授权的操作员，双料场景也不能创建单料复核工单。
   await a.page.locator('#cv-dual').click();
   assert.equal(await a.page.locator('[data-action=create]').count(),0);
   const blocked=await a.send({...input,packDay:'2026-12-16',target:164,requestId:randomUUID()});
   assert.equal(blocked.body.error,'scope');
   assert(blocked.code>=400);
   await a.page.locator('#cv-reset').click();
   const [one,two]=await Promise.all([a.send(input),b.send({...input,requestId:randomUUID()})]);
   assert.equal(one.code,200,JSON.stringify(one.body));assert.equal(two.code,200);
   const id=one.body.issueId;assert.ok(id);assert.equal(id,two.body.issueId);
   assert.equal(one.body.remaining,5);assert.equal((await a.send(input)).body.receiptId,one.body.receiptId);
   const claim={kind:'claim',snapshotHash,issueId:id,expectedRevision:1,requestId:randomUUID()};
   const results=await Promise.all([a.send(claim),b.send({...claim,requestId:randomUUID()})]);
   assert.deepEqual(results.map(x=>x.code).sort(),[200,409]);
   const [winner,next]=results[0].code===200?[a,b]:[b,a];
   const first={...claim,kind:'receive',expectedRevision:2,requestId:randomUUID(),qty:3,reference:randomUUID(),lotId:'SIM-QA',expires:'2027-02-01'};
   const delivered=await winner.send(first);
   assert.equal(delivered.body.remaining,2);
   assert.deepEqual(await winner.send(first),delivered);
   assert.equal((await winner.send({...claim,kind:'handoff',expectedRevision:3,requestId:randomUUID(),to:next.name})).body.owner,next.name);
   await next.page.reload();
   const card=next.page.locator('[data-review-id="'+id+'"]');
   await card.waitFor();assert.match(await card.innerText(),/2/);
   // 中英文切换会重绘工单，同一版本中尚未提交的收货与交接内容应保持不变。
   const draft={qty:'2',reference:randomUUID(),lotId:'SIM-FINAL',expires:'2027-02-01',to:winner.name};
   for(const [name,value] of Object.entries(draft))await card.locator('[name='+name+']').fill(value);
   for(const lang of ['zh-CN','en']){
     await next.page.locator('[data-language="'+lang+'"]').click();
     for(const [name,value] of Object.entries(draft))assert.equal(await card.locator('[name='+name+']').inputValue(),value,name);
   }
   await card.locator('[data-action=receive]').click();
   await card.locator('[data-state=review]').waitFor();
   await b.page.reload();
   const approval=b.page.locator('[data-review-id="'+id+'"]');
   b.page.once('dialog',d=>d.accept());await approval.locator('[data-action=close]').click();
   await approval.locator('[data-state=closed]').waitFor();
   const tasks=(await (await b.page.request.get(b.url)).json()).tasks;
   assert.equal(tasks.filter(t=>t.issueId===id).length,1);
   assert.equal(tasks.find(t=>t.issueId===id).received,5);
   console.log('BR17_BROWSER_REVIEW_OK',id);
   // 让服务端实际完成建单，随后中断响应。另一班认领后，重试应读取新版本。
   await a.page.reload();
   await a.page.locator('#cv-target').fill('109');
   await a.page.locator('#cv-filter').selectOption('all');
   for(const pin of pinnedIds.slice(-4)){
     const box=a.page.locator('[data-order="'+pin+'"]');
     await box.locator('summary').click();
     await box.locator('input[type=checkbox]').check();
   }
   await a.page.waitForFunction(()=>document.querySelector('.cv-message')?.textContent==='');
   // 核对切换语言后显示的期限和服务端实际保存的 UTC 时间。
   const due='2026-12-11T14:37',deadline=a.page.locator('.cv-review [name=due]');
   await deadline.fill(due);
   for(const lang of ['zh-CN','en']){
     await a.page.locator('[data-language="'+lang+'"]').click();
     assert.equal(await deadline.inputValue(),due);
   }
   let saved;
   await a.page.route(a.url,async route=>{
     const response=await route.fetch();
     saved=await response.json();
     await route.abort();
   },{times:1});
   a.page.once('dialog',d=>d.accept());
   await a.page.locator('.cv-review [data-action=create]').click();
   const retry=a.page.locator('.cv-message button');
   await retry.waitFor();
   assert.equal(saved.need,7);
   assert.equal(saved.due,due+'Z');
   const advance=await b.send({...claim,issueId:saved.issueId,requestId:randomUUID()});
   assert.equal(advance.code,200);
   await retry.click();
   const restored=a.page.locator('[data-review-id="'+saved.issueId+'"]');
   await restored.locator('[data-state=active]').waitFor();
   assert.ok((await restored.innerText()).includes(b.name));
   const latest=(await (await a.page.request.get(a.url)).json()).tasks;
   assert.equal(latest.filter(t=>t.issueId===saved.issueId).length,1);
   assert.equal(latest.find(t=>t.issueId===saved.issueId).revision,2);
   console.log('BR17_BROWSER_LOST_RESPONSE_OK',saved.issueId);
 } finally {for(const s of servers)s.kill();await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
