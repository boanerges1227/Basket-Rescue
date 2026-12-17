// 在真实网关或本地静态回放中核验两种语言、只读性、下载和打印。
const {chromium}=require('playwright');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const base=process.argv[2]||'http://127.0.0.1:52966/basket-rescue/';
(async()=>{
  const browser=await chromium.launch({channel:'chrome',headless:true});
  try {
    for(const locale of ['en','zh-CN']){
      const page=await browser.newPage({locale,viewport:{width:1366,height:960}});
      page.setDefaultTimeout(9000);
      const errors=[];
      page.on('pageerror',e=>{errors.push(e.message);console.log(e.stack)});
      page.on('request',r=>{if(r.method()!=='GET')errors.push(r.method())});
      const el=selector=>page.locator(selector);
      const tab=id=>el('[data-desk="'+id+'"]').click();
      const start=Date.now();
      await page.goto(base+'#/rescue?budget=20');
      await el('[data-group="gain"]').waitFor();
      assert.match(await el('[data-group="gain"]').innerText(),/BR14-B.*BR14-C/s);
      assert.match(await el('[data-group="loss"]').innerText(),/BR14-A/);
      await page.screenshot({path:'/private/tmp/br16-'+locale+'.png'});
      await el('#reverse').click();
      assert.match(await el('[data-group="gain"]').innerText(),/BR14-A/);
      await el('#reverse').click();
      const download=page.waitForEvent('download');
      await el('#export-review').click();
      const receipt=JSON.parse(fs.readFileSync(await (await download).path()));
      assert.deepEqual(receipt.groups.gain,['BR14-B','BR14-C']);
      assert.equal(receipt.budget,20);assert.equal(receipt.pending[0],'BR14-UNLINKED');
      await el('.res-controls input').fill('19');await el('#deficit').waitFor();
      assert.match(await el('#deficit').innerText(),/1/);
      await el('.res-controls input').fill('20');
      await el('[data-group="gain"]').waitFor();
      await el('.res-controls select').selectOption('BR14-A');
      await el('[data-group="both"]').filter({hasText:'BR14-A'}).waitFor();
      await el('[data-language="'+(locale==='en'?'zh-CN':'en')+'"]').click();
      assert.equal(await el('.res-controls select').inputValue(),'BR14-A');
      await el('[data-language="'+locale+'"]').click();
      const ms=Date.now()-start;assert.ok(ms<90000);
      await tab('clock');assert.match(await el('#need-result').innerText(),/07:00/);
      await el('#limit').fill('9');await el('#calculate').click();await el('#impossible').waitFor();
      await el('#limit').fill('20');await el('#calculate').click();
      await tab('supplier');await el('#record').click();
      await el('#kind').selectOption('receipt');await el('#qty').fill('6');await el('#record').click();
      assert.match(await el('#balance').innerText(),/6[\s\S]*14[\s\S]*4/);
      await el('#now').fill('61');await el('#advance').click();await el('#escalate').waitFor();
      await tab('sales');await el('#sales-list details').first().waitFor();
      assert.match(await el('#sales-summary').innerText(),/113/);
      await el('#sales-list details').first().locator('summary').click();
      await tab('risk');await el('#hold').check();await el('#review-hold').click();
      await el('#held').waitFor();
      await tab('buy');await el('#source-plan').waitFor();
      await tab('ai');await el('#ask').fill(locale==='en'?'When to call?':'何时催单');
      await el('#answer').click();assert.match(await el('#reply').innerText(),/06:30/);
      // 同一演练的十组双语问题均复核页面答案，含无证据的签收问题。
      const qa=[
        ['Which orders are covered?','哪些订单可以保住？','BR14-A'],
        ['Which orders lose coverage?','哪些订单失去覆盖？','—'],
        ['Why this plan?','为什么推荐？',locale==='en'?'Protected order · BR14-A':'必保订单 · BR14-A'],
        ['Freight cost?','运费多少？','CNY 20'],
        ['Minimum units?','最少补货量？','10'],
        ['Latest usable time?','最晚齐料时间？','07:00 UTC'],
        ['When to call?','何时催单？','06:30 UTC'],
        ['Received units?','已收多少？','6'],
        ['Early shortfall?','提前批还欠多少？','4'],
        ['Who signed for delivery?','谁已签收？',locale==='en'?'No verified evidence.':'缺少可核实的证据。']
      ];
      for(const [en,zh,result] of qa){
        await el('#ask').fill(locale==='en'?en:zh);await el('#answer').click();
        assert.equal(await el('#reply strong').innerText(),result,en);
      }
      // 离线模型不可用时仍可通过规则入口复核数值。
      await page.evaluate(()=>{window.DeskAI=null});
      await el('#intent-received').click();assert.equal(await el('#reply strong').innerText(),'6');
      await tab('shift');await el('#baseline').click();await el('#shift-note').fill('QA');
      await page.pdf({path:'/private/tmp/br16-'+locale+'.pdf',format:'A4',printBackground:true});
      const shiftFile=page.waitForEvent('download');
      await el('#shift-save').click();
      const filename=await (await shiftFile).path();
      await page.reload();await tab('shift');
      await el('#import-shift').setInputFiles(filename);
      await el('#prior').waitFor();
      assert.ok(await el('.dd-sheet').innerText().then(t=>t.includes('QA')));
      await page.setViewportSize({width:390,height:844});
      for(const id of ['compare','clock','supplier','sales','risk','buy','ai','shift']){
        await tab(id);
        assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),id);
      }
      assert.deepEqual(errors,[]);console.log('BR16_BROWSER_OK',locale,ms);
      await page.close();
    }
  } finally {await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
