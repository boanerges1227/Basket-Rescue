// 从运行中的 SCO 读取订单和方案，使用真实 Chrome 验证指挥台交互，全程只执行读操作。
const assert = require('node:assert/strict');
const { chromium } = require('playwright');

const base = 'http://127.0.0.1:' + (process.env.BASKET_RESCUE_WEB_PORT || '52873') + '/basket-rescue/';

// 取独立服务端投影，核对当前演练库的队列、旧发运凭据及可操作的试算。
async function projection(request, params = {}) {
  const response = await request.get(base + 'data?' + new URLSearchParams({view:'command', ...params}));
  assert.equal(response.status(), 200);
  return response.json();
}

// 在保留了已发运旧单的验收卷中，寻找仍开放的试算样本并验证跨页队列。
async function queueRows(request) {
  const rows = [];
  let after = '';
  for (;;) {
    const model = await projection(request,{after});
    rows.push(...model.queue);
    if (model.queueAfter == null) return rows;
    assert.ok(Number(model.queueAfter) > Number(after),'Queue cursor must advance');
    after = String(model.queueAfter);
  }
}

// 打开保留了选单上下文的链接，避免前一张单的 DOM 被误认为加载完成。
async function selectOrder(page, order) {
  await page.goto(base + '#/command/' + encodeURIComponent(order));
  await page.getByRole('heading',{name:order,exact:true}).waitFor();
}

// 拖动和键盘都要同步移动装配块、更新整单数、运费与截单差值。
async function testWindow(page, model) {
  const order = model.selectedOrder;
  const risk = model.risks.find(row => row.orderId === order);
  const timely = risk.scenarios.find(row => row.scenario === 'on-time');
  const wait = page.getByRole('button',{name:/^Wait for supply/});
  const transfer = page.getByRole('button',{name:/^Timely transfer/});
  await selectOrder(page,order);
  const slider = page.getByRole('slider',{name:'Simulated arrival time'});
  await transfer.click();
  const actualReady = page.locator('.rc-sim-metrics strong').first();
  assert.equal(await actualReady.innerText(),timely.transfer.readyBaskets+' / '+risk.basketsOrdered);
  const arrival=Number(timely.transfer.arrivalMinutes);
  const deadline=Number(timely.latestAssemblyMinutes);
  await slider.focus();
  await slider.press('ArrowRight');
  assert.equal(Number(await slider.inputValue()),arrival+1);
  const late=deadline+10;
  await slider.fill(String(late));
  await page.locator('.rc-score').getByText('10 min late',{exact:true}).waitFor();
  assert.equal(await actualReady.innerText(),timely.wait.readyBaskets+' / '+risk.basketsOrdered);
  await wait.click();
  assert.equal(await slider.isDisabled(),true);
  const partial=risk.scenarios.find(row=>row.scenario==='partial');
  if(partial) {
    await page.getByRole('button',{name:/^Partial transfer/}).click();
    assert.equal(await actualReady.innerText(),partial.transfer.readyBaskets+' / '+risk.basketsOrdered);
  }
  await transfer.click();
  const track=await slider.boundingBox();
  const max=Number(await slider.getAttribute('max'));
  const knob=8, mouseX=m=>track.x+knob+(track.width-2*knob)*m/max;
  await page.mouse.move(mouseX(arrival),track.y+track.height/2);
  await page.mouse.down();
  await page.mouse.move(mouseX(late),track.y+track.height/2,{steps:10});
  await page.mouse.up();
  assert.ok(Math.abs(Number(await slider.inputValue())-late)<=3,'Drag did not update simulated arrival');
  await transfer.click();
  if(order==='BR-LOT-001') {
    await page.getByText('70 units · expires 2027-01-01').waitFor();
  }
  if(process.env.BASKET_COMMAND_SCREENSHOT) await page.screenshot({path:process.env.BASKET_COMMAND_SCREENSHOT});
  await page.reload();
  await page.getByRole('heading',{name:order,exact:true}).waitFor();
}

// 窄屏移动后检查横向溢出和键盘可达性；截图由调用方指定，不写入生产数据。
async function testNarrow(page, order, hasWindow) {
  await page.setViewportSize({width:390,height:844});
  await page.emulateMedia({reducedMotion:'reduce'});
  await selectOrder(page,order);
  if(hasWindow) {
    const slider=page.getByRole('slider',{name:'Simulated arrival time'});
    await slider.focus();
    const before=Number(await slider.inputValue());
    await slider.press('ArrowRight');
    assert.equal(Number(await slider.inputValue()),before+1);
  }
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),'Horizontal overflow');
  if(process.env.BASKET_COMMAND_MOBILE_SCREENSHOT) {
    await page.locator('.rc-work').scrollIntoViewIfNeeded();
    await page.screenshot({path:process.env.BASKET_COMMAND_MOBILE_SCREENSHOT});
  }
}

// 复用已安装 Chrome 和项目惯用 Playwright 包，支持干净库与已升级卷。
async function run() {
  const browser=await chromium.launch({channel:'chrome'});
  try {
    const page=await browser.newPage({locale:'en-US',viewport:{width:1440,height:960}});
    const errors=[];
    page.on('pageerror',error=>errors.push(error.message));
    const rows=await queueRows(page.request);
    assert.ok(rows.length,'Seed the review orders before running this acceptance test');
    const open=rows.filter(row=>row.openShortage && Number.isFinite(row.latestDepartureMinutes));
    const first=open.find(row=>row.orderId==='BR-LOT-001') || open[0];
    if(first) await testWindow(page,await projection(page.request,{key:first.orderId}));
    else console.log('Queue has no remaining open transfer scenario; testing receipt navigation.');
    const posted=rows.find(row=>row.receiptId);
    if(posted) {
      await selectOrder(page,posted.orderId);
      await page.getByRole('heading',{name:'Posted movements'}).waitFor();
      assert.match(await page.locator('.rc-posted .rc-panel-title a').getAttribute('href'),new RegExp('#/records/'+Number(posted.receiptId)+'$'));
      const next=page.locator('[data-next-case]');
      if(await next.count()) {
        await next.click();
        assert.ok(await page.locator('[data-lifecycle]').evaluate(el=>el===document.activeElement),'Customer action must focus its panel');
      }
    }
    await selectOrder(page,rows[0].orderId);
    await page.getByRole('combobox',{name:'Filter order queue'}).selectOption('exceptions');
    await page.waitForFunction(()=>document.querySelector('[data-queue-filter]')?.value==='exceptions' && location.hash.includes('filter=exceptions'));
    const held=await projection(page.request,{filter:'exceptions'});
    if(!held.queue.length) await page.getByRole('heading',{name:'No order selected'}).waitFor();
    else await page.locator('.rc-order').filter({hasText:held.queue[0].orderId}).waitFor();
    await testNarrow(page,(first || rows[0]).orderId,Boolean(first));
    assert.deepEqual(errors,[]);
    console.log('PASS: SCO order selection, receipt navigation, queue filters and 390px layout'+
      (first?', route comparison, mouse drag, keyboard, cutoff and reload':''));
  } finally {await browser.close();}
}
run().catch(error=>{console.error(error);process.exitCode=1;});
