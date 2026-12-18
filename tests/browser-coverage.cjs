// 在源码、IPM 和静态站运行同一条销售齐套路径，访客只允许发起 GET。
const {chromium}=require('playwright'),assert=require('node:assert/strict'),fs=require('node:fs');
const base=process.argv[2]||'http://127.0.0.1:52971/basket-rescue/';
(async()=>{
 const browser=await chromium.launch({channel:'chrome'});
 try {
  for(const locale of ['en','zh-CN']){
   const w=locale==='en'?1440:390;
   const p=await browser.newPage({locale,viewport:{width:w,height:960}});
   p.setDefaultTimeout(8000);
   const errors=[];
   p.on('pageerror',e=>errors.push(e.message));
   p.on('request',r=>{if(r.method()!=='GET')errors.push(r.method())});
   p.on('response',r=>{if(!r.ok()&&r.status()!==304)errors.push([r.url(),r.status()])});
   const el=s=>p.locator(s), count=async(s,n)=>assert.equal(Number(await el(s).textContent()),n,s);
   const started=Date.now();
   await p.goto(base+'#/rescue?view=coverage');
   await count('#cv-min',5);
   assert.equal(await el('[data-action=create]').count(),0);
   for(const [s,n] of Object.entries({'#cv-open':113,'#cv-baskets':139,'#cv-A':104,'#cv-B':108,'#cv-C':108,'#cv-C-baskets':132,'#cv-gain':4,'#cv-loss':0}))await count(s,n);
   if(process.env.BR_SHOTS)await p.screenshot({path:process.env.BR_SHOTS+'/coverage-'+locale+'.png'});
   await el('#cv-plan-B').click();await count('#cv-gain',7);await count('#cv-loss',3);
   await el('#cv-search').fill('CUST009');
   assert.equal(await el('[data-delta=gain]').count(),1);
   assert.equal(await el('[data-delta=loss]').count(),1);
   const first=el('[data-order]').first();await first.locator('summary').click();
   const id=await first.getAttribute('data-order');
   await el('[data-language="'+(locale==='en'?'zh-CN':'en')+'"]').click();
   assert.equal(await el('#cv-search').inputValue(),'CUST009');
   assert.equal(await el('[data-order="'+id+'"][open]').count(),1);
   await el('[data-language="'+locale+'"]').click();
   await el('#cv-search').fill('');await el('#cv-plan-C').click();
   for(const [k,n] of [5,3,1,0].entries()){await el('#cv-loss-'+k).click();await count('#cv-min',n)}
   await el('#cv-loss-0').click();
   for(const [q,n] of [[4,107],[5,108],[16,113],[3,107]]){
     await el('#cv-extra').fill(String(q));await count('#cv-attainable',n);
   }
   await el('#cv-promise').fill('5');await count('#cv-outstanding',2);await count('#cv-projected',108);
   await el('#cv-ask-why').click();assert.match(await el('#cv-answer').innerText(),/5/);
   const download=p.waitForEvent('download');await el('#cv-export').click();
   const doc=JSON.parse(fs.readFileSync(await (await download).path(),'utf8'));
   assert.equal(doc.target,108);assert.equal(doc.minExtra,5);assert.equal(doc.orders.length,113);
   assert.ok((await el('.cv-page > p').last().innerText()).includes(doc.inputsHash));
   // 不同证据状态必须独立于承诺。实收问答应显示当时可齐套的真实集合。
   await el('#cv-mode').selectOption('pending');await count('#cv-unverified',3);await count('#cv-attainable',104);
   await el('#cv-mode').selectOption('late');await count('#cv-attainable',104);await count('#cv-outstanding',2);
   await el('#cv-mode').selectOption('expired');await count('#cv-attainable',104);
   await el('#cv-mode').selectOption('accepted');await count('#cv-attainable',107);
   await el('#cv-ask-partial').click();await el('#cv-answer button').first().click();
   assert.ok(doc.onHand.ids.includes(await el('[data-order][open]').getAttribute('data-order')));
   assert.equal(await el('#cv-onhand').getAttribute('aria-pressed'),'true');
   await el('#cv-ask-why').click();await el('#cv-answer button').first().click();
   assert.equal(await el('#cv-plan-C').getAttribute('aria-pressed'),'true');
   await el('#cv-search').fill('');await el('#cv-plan-C').click();
   await el('#cv-filter').selectOption('all');
   assert.deepEqual((await el('[data-order]').evaluateAll(x=>x.map(e=>e.dataset.order))).sort(),doc.orders.map(o=>o.id).sort());
   assert.equal(new Set(doc.orders.map(o=>o.id)).size,113);
   await el('[data-order]').first().locator('summary').click();
   await el('[data-order]').first().locator('input[type=checkbox]').check();
   assert.equal(await el('#cv-stale').count(),1);
   const pinned=doc.orders[0].id;
   await el('#cv-question').fill('Would B displace order '+pinned+'?');await el('#cv-ask').click();
   assert.ok((await el('#cv-answer').innerText()).includes(pinned));
   await el('[data-language="'+(locale==='en'?'zh-CN':'en')+'"]').click();
   await el('#cv-answer button').first().click();
   assert.ok((await el('#cv-answer').innerText()).includes(pinned));
   await el('[data-language="'+locale+'"]').click();
   await el('#cv-extra').fill('3.5');assert.equal(await el('#cv-ask-partial').count(),0);
   await el('#cv-reset').click();
   await el('#cv-basis').selectOption('promised');await count('#cv-open',97);
   await el('#cv-basis').selectOption('requested');
   await el('#cv-day').fill('2026-12-14');await count('#cv-open',149);
   assert.match(await el('#cv-deficit').innerText(),/63/);
   await el('#cv-day').fill('2026-12-16');assert.equal(await el('#cv-min').count(),0);
   assert.match(await el('#cv-deficit').innerText(),/PART001.*78[\s\S]*PART004.*2/);
   assert(await p.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
   await el('#cv-reset').click();await el('#cv-hold').selectOption({index:1});
   assert.equal(await el('#cv-held').count(),1);
   await el('#cv-release').click();await count('#cv-min',5);
   await p.goto(base+'#/rescue?budget=20');await el('#tab-sales').click();
   await el('#sales-coverage').click();await count('#cv-min',5);
   assert.deepEqual(errors,[]);
   const ms=Date.now()-started;assert(ms<90000);
   console.log('BR17_BROWSER_COVERAGE_OK',locale,w,ms+'ms');await p.close();
  }
 } finally {await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
