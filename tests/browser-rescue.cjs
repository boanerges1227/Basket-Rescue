// Verify the bilingual rehearsal against a live gateway. The optional operator session saves and quotes a plan.
const assert = require('node:assert/strict');
const {performance} = require('node:perf_hooks');
const {spawn} = require('node:child_process');
const {createInterface} = require('node:readline');
const {once} = require('node:events');
const path = require('node:path');
const {chromium} = require('playwright');
const base = 'http://127.0.0.1:' + (process.env.BASKET_RESCUE_WEB_PORT || '52873') + '/basket-rescue/';
const text = {
  en:{title:'Multi-order rescue',budget:'Freight limit (CNY)',pin:'Protect an order',command:'View order in command center',
    affected:'View affected demand',demo:'Open multi-order rehearsal',evidence:'Receipt and allocation evidence',missing:'Missing explicit allocation'},
  'zh-CN':{title:'多单联动救援',budget:'全批运费上限（元）',pin:'必保订单',command:'查看该单指挥台',
    affected:'查看受影响的需求',demo:'打开多单救援演练',evidence:'实收与分配凭据',missing:'缺少显式分配'}
};

// Wait for both the requested constraint set and its rendered result to avoid checking a superseded response.
async function change(page,operation,params) {
  const done = page.waitForResponse(r => {
    const u = new URL(r.url());
    return u.pathname.endsWith('/rescue') && Object.entries(params).every(([k,v]) => (u.searchParams.get(k) || '') === v);
  });
  await operation();
  const response = await done;
  assert.equal(response.status(),200);
  const data = await response.json();
  await page.locator('.res-screen [data-version]').waitFor();
  return data;
}

// Check recommendation, whole-order counts, freight and eligibility against each server candidate.
async function checkPlans(page,preview) {
  for (const plan of preview.candidates) {
    const card = page.locator('[data-strategy="'+plan.strategy+'"]');
    assert.equal(await card.locator('dd').first().innerText(),plan.wholeOrders+' / '+plan.orders.length);
    assert.equal(await card.locator('dd').nth(1).innerText(),'CNY '+plan.freightCNY);
    assert.equal(await card.locator('.res-flags .rc-pass').count(),Number(plan.eligible));
    assert.equal(await card.locator('.res-flags strong').count(),Number(preview.recommended===plan.strategy));
    assert.equal(await card.locator('details[data-order]').count(),plan.orders.length);
  }
}

// Enter the same rehearsal from both screens and return to a native order in each locale and viewport.
async function verifyViewport(browser,lang,width) {
  const context = await browser.newContext({locale:lang,viewport:{width,height:900}});
  const page = await context.newPage(), strings=text[lang], errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  try {
    await page.goto(base+'#/forecast');
    await page.getByText(strings.affected,{exact:true}).click();
    await page.getByRole('link',{name:strings.demo}).click();
    await page.getByRole('heading',{name:strings.title,exact:true}).waitFor();
    await page.locator('[data-strategy="deadline"]').waitFor();
    const response = await page.request.get(base+'rescue');
    assert.equal(response.status(),200);
    const preview = await response.json();
    await checkPlans(page,preview);
    await page.locator('summary').filter({hasText:strings.evidence}).click();
    const unknown = page.locator('.res-detail').filter({has:page.locator('summary > bdi',{hasText:'BR14-UNLINKED'})}).last();
    await unknown.locator('summary').first().click();
    await unknown.getByText(strings.missing,{exact:true}).waitFor();

    // A plan is eligible at its exact freight cost and remains inspectable when the budget is one yuan lower.
    const fee = preview.candidates.find(p=>p.freightCNY > 0)?.freightCNY;
    assert.ok(fee>0,'Fixture needs a priced transfer');
    const budget = page.getByRole('spinbutton',{name:strings.budget});
    const over = await change(page,()=>budget.fill(String(fee-1)),{budget:String(fee-1)});
    assert.ok(over.candidates.some(p=>!p.eligible && p.freightCNY===fee));
    await checkPlans(page,over);
    const atLimit = await change(page,()=>budget.fill(String(fee)),{budget:String(fee)});
    assert.ok(atLimit.candidates.some(p=>p.eligible && p.freightCNY===fee));
    await checkPlans(page,atLimit);

    const protectedOrder = 'BR14-A';
    const pinned = await change(page,()=>page.getByRole('combobox',{name:strings.pin}).selectOption(protectedOrder),{pinned:protectedOrder});
    await checkPlans(page,pinned);
    const plan = pinned.candidates.find(p=>p.strategy === 'whole-orders');
    const chip = page.locator('.res-chips button').first();
    const source = await chip.getAttribute('data-stock');
    await chip.click();
    const card = page.locator('[data-strategy="whole-orders"]');
    const expected = plan.orders.filter(o=>o.components.some(c=>c.availableSources.some(s=>s.shared && JSON.stringify([s.kind,s.source,s.sku])===source))).map(o=>o.orderId).sort();
    assert.ok(expected.length>=2,'Fixture needs orders competing for the same stock');
    assert.deepEqual((await card.locator('.res-match').evaluateAll(rows=>rows.map(r=>r.dataset.order))).sort(),expected);
    const id = expected[0], order = card.locator('[data-order="'+id+'"]');
    await order.locator('summary').click();
    assert.ok(await order.locator('.res-facts').first().isVisible());
    await page.locator('[data-language="'+(lang==='en'?'zh-CN':'en')+'"]').click();
    assert.equal(await budget.count(),0);
    assert.ok(await order.evaluate(e=>e.open && e.classList.contains('res-match')));
    await page.locator('[data-language="'+lang+'"]').click();
    assert.equal(await budget.inputValue(),String(fee));
    assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),'Viewport overflow');
    await order.getByRole('link',{name:strings.command}).click();
    await page.getByRole('heading',{name:id,exact:true}).waitFor();
    await page.locator('.rc-tools a[href="#/rescue"]').click();
    await page.locator('.res-screen [data-version]').waitFor();
    assert.deepEqual(errors,[]);
  } finally {await context.close();}
}

// Save in the authorized rehearsal session, reopen the snapshot and verify the same order before quoting.
async function verifyDecision(browser,start) {
  const page = await browser.newPage({locale:'en'});
  try {
    await page.goto(start);
    await page.waitForURL('**/basket-rescue/#/orders/**');
    const route = new URL(page.url());
    const order = decodeURIComponent(route.hash.slice('#/orders/'.length).split('?')[0]);
    const session = route.origin + route.pathname;
    await page.goto(session+'#/rescue?pinned='+encodeURIComponent(order));
    const card = page.locator('[data-strategy="whole-orders"]');
    await card.getByRole('button',{name:'Save this plan'}).click();
    await page.waitForURL(/#\/rescue\/[0-9a-f]{64}$/);
    const id = page.url().split('/').at(-1);
    await page.reload();
    await page.getByText('Saved strategy',{exact:true}).waitFor();
    await page.getByRole('heading',{name:'Shipments and customer receipts'}).waitFor();
    const row = card.locator('[data-order="'+order+'"]');
    await row.locator('summary').click();
    await row.getByRole('button',{name:'Open verified order quote'}).click();
    await page.waitForURL(u=>u.hash==='#/orders/'+order+'?decision='+id);
    await page.getByRole('heading',{name:order,exact:true}).waitFor();
    await page.getByRole('button',{name:'Calculate live quote'}).waitFor();
    // Inspect the decision bound to a native quote and leave inventory confirmation to the transaction tests.
    const quoteRequest = page.waitForRequest(r=>r.method()==='POST' && new URL(r.url()).pathname.endsWith('/quote'));
    await page.getByRole('button',{name:'Calculate live quote'}).click();
    assert.equal((await quoteRequest).headers()['x-basket-decision'],id);
    await page.getByRole('button',{name:/Confirm reservation/}).waitFor();
  } finally {await page.close();}
}

// Start the requested operator session and pass its single-use link directly to the test browser.
async function operatorTest(browser) {
  const bridge = spawn('./dispatch-session.py',[process.env.BASKET_RESCUE_BROWSER_OPERATOR,'--port','0','--actor','Browser QA'],
    {cwd:path.join(__dirname,'..'),stdio:['ignore','pipe','inherit']});
  const lines = createInterface({input:bridge.stdout});
  try {
    const first = await Promise.race([
      once(lines,'line').then(([line])=>line),
      once(bridge,'exit').then(([code])=>{throw Error('Operator session exited: '+code);})
    ]);
    const start = new URL(first);
    assert.equal(start.hostname,'127.0.0.1');
    await verifyDecision(browser,first);
  } finally {lines.close();bridge.kill();}
}

// Measure navigation through paint after warming up. Report the nearest-rank P95 of 30 runs.
async function benchmark(browser) {
  const page=await browser.newPage({viewport:{width:1280,height:900},locale:'en'});
  try {
    const response=await page.request.get(base+'rescue?benchmark=1');
    assert.equal(response.status(),200);
    const data=await response.json();
    assert.equal(data.spec.orders.length,10);
    assert.equal(data.spec.network.routes.length+1,3);
    const times=[];
    await page.goto(base+'#/rescue?benchmark=1');
    await page.locator('.res-screen [data-version]').waitFor();
    for(let i=0;i<30;i++) {
      const started=performance.now();
      await page.reload();
      await page.locator('[data-strategy="whole-orders"] [data-order]').last().waitFor();
      await page.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve))));
      times.push(performance.now()-started);
    }
    times.sort((a,b)=>a-b);
    const p95=times[Math.ceil(.95*times.length)-1];
    console.log('Browser benchmark: 10 orders, 3 lanes, n=30, P95='+p95.toFixed(1)+' ms, median='+times[14].toFixed(1)+' ms');
    assert.ok(p95<=2000,'End-to-end P95 exceeds 2 seconds');
  } finally {await page.close();}
}

// Use a separate browser context for every locale and viewport to isolate language cookies.
async function run() {
  const browser = await chromium.launch({channel:'chrome'});
  try {
    for(const width of [1280,390]) for(const language of ['en','zh-CN']) await verifyViewport(browser,language,width);
    console.log('PASS: forecast and command entry, budgets, pinned order, source contention, evidence and bilingual order navigation at 1280/390 px');
    if(process.env.BASKET_RESCUE_BROWSER_OPERATOR) {
      await operatorTest(browser);
      console.log('PASS: saved decision replay, check and decision-bound native quotation');
    }
    await benchmark(browser);
  } finally {await browser.close();}
}
run().catch(error=>{console.error(error);process.exitCode=1;});
