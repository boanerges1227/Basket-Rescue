// 两种语言下检验路线证据、逐单联动、失效提示、只读网络边界和窄屏布局。
const {chromium}=require('playwright'),assert=require('node:assert/strict'),fs=require('node:fs');
const base=process.argv[2]||'http://127.0.0.1:53073/basket-rescue/';
(async()=>{
  const browser=await chromium.launch({channel:'chrome'});
  try{
    for(const [locale,width] of [['en',1440],['zh-CN',390]]){
      const page=await browser.newPage({locale,viewport:{width,height:1000}});
      page.setDefaultTimeout(10000);
      const errors=[];
      page.on('request',r=>{if(r.method()!=='GET')errors.push(r.method())});
      page.on('response',r=>{if(!r.ok()&&r.status()!==304)errors.push(r.url())});
      page.on('pageerror',e=>{console.error(e);errors.push(e.message)});
      const el=s=>page.locator(s),click=s=>el(s).click();
      const qty=async(s,n)=>assert.equal(await el(s).innerText(),String(n),s);
      const fits=async()=>assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),'width');
      // 下载凭据保留原始字节，供核对版本和复算名单。
      async function download(s){
        const [file]=await Promise.all([page.waitForEvent('download'),click(s)]);
        return fs.readFileSync(await file.path(),'utf8');
      }
      await page.goto(base+'#/rescue?view=coverage');
      await click('#cv-dual');
      await qty('#cv-A',128);await qty('#cv-open',165);await qty('#cv-baskets',234);
      await qty('#cv-attainable',163);await fits();
      assert.equal(await el('.duo-route').count(),2);
      assert(await el('#duo-route-0').evaluate(b=>getComputedStyle(b).backgroundColor!==getComputedStyle(b.querySelector('strong')).color));
      assert.equal(await el('[data-action=create]').count(),0);
      assert.equal(await el('.duo-inbound p:not(.cv-note)').count(),21);
      assert.equal(await el('.duo-inbound .duo-warning').count(),9);
      if(process.env.BR_SHOTS)await page.screenshot({path:process.env.BR_SHOTS+'/dual-'+locale+'.png'});
      await el('.duo-inbound summary').first().click();await fits();
      await el('.duo-inbound summary').first().click();
      await el('#cv-question').fill(locale==='en'?'Why more candy?':'姜饼不到怎么办？');
      await el('#cv-question').press('Enter');
      assert.match(await el('#cv-answer').innerText(),/75/);
      const first=JSON.parse(await download('#cv-export'));
      assert.equal(first.format,'BR18');assert.equal(first.selected,'R1');assert.equal(first.groups.loss.length,0);
      await el('#duo-route-1').press('Enter');
      assert.equal(await el('#cv-answer').innerText(),'');assert.equal(await el('#cv-stale').count(),1);
      assert.equal(await el('#duo-r-PART004').inputValue(),'1');
      assert.match(await el('#duo-impact').innerText(),/164.*231[\s\S]*CUST010/);
      await qty('#cv-gain',36);
      const raw=await download('#cv-export'),doc=JSON.parse(raw);
      assert.notEqual(doc.inputsHash,first.inputsHash);assert.equal(doc.selected,'R2');
      assert.deepEqual(doc.dual.routes[1].remaining,{PART001:1,PART004:0});
      const txt=await download('#duo-handover');
      assert(txt.includes('暂缓')&&txt.includes('Wait')&&txt.includes('6e230885'));
      if(process.env.BR_SHOTS&&locale==='en'){
        fs.writeFileSync(process.env.BR_SHOTS+'/BR18.json',raw);fs.writeFileSync(process.env.BR_SHOTS+'/handover.txt',txt);
      }
      await el('#duo-p-PART004').fill('2');await qty('#cv-projected',164);
      await el('#duo-r-PART004').fill('2');await qty('#cv-attainable',164);
      await el('#duo-m-PART004').selectOption('late');await qty('#cv-projected',163);
      await el('#duo-r-PART001').fill('75');await qty('#cv-attainable',164);
      await click('#cv-onhand');assert.match(await el('#duo-impact').innerText(),/H.*164/);
      await el('#duo-r-PART001').fill('-1');assert(await el('#cv-export').isDisabled());
      await click('#cv-dual');await click('#duo-impact summary');await click('[id^=pin-76eb37dc]');
      assert.match(await el('#duo-impact').innerText(),/232[\s\S]*CUST009/);
      await click('#cv-ask');await el('#cv-hold').selectOption({index:1});
      assert.equal(await el('#cv-answer:not(:empty)').count(),0);
      await click('#cv-dual');await el('#cv-swap').fill('1');assert.equal(await el('.duo-route').count(),0);
      await click('#cv-dual');await el('#cv-day').fill('2026-12-23');
      assert.match(await el('#cv-deficit').innerText(),/191[\s\S]*103[\s\S]*20/);
      assert.equal(await el('.duo-route').count(),0);await fits();
      await click('#cv-reset');await qty('#cv-min',5);
      assert.equal(JSON.parse(await download('#cv-export')).format,'BR17');
      assert.deepEqual(errors,[]);
      console.log('BR18_BROWSER_OK',locale,width);await page.close();
    }
  }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
