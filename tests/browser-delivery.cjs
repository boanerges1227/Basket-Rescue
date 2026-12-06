// Exercise reservation, dispatch, short delivery, replacement and final receipt on an isolated rehearsal database.
const assert = require('node:assert/strict');
const {spawn} = require('node:child_process');
const {once} = require('node:events');
const {createInterface} = require('node:readline');
const {chromium} = require('playwright');

// Read the order version and receipts from the public gateway after each operator action.
async function verifyDelivery() {
  const order = 'BR-LOT-001';
  const base = 'http://127.0.0.1:' + process.env.BASKET_RESCUE_WEB_PORT + '/basket-rescue/';
  const details = async () => (await fetch(base + 'lifecycle?order=' + order)).json();
  const initial = await details();
  assert.equal(initial.version, 0, 'Use a fresh exercise order');
  assert.equal(initial.shipmentId, '', 'The exercise order already has a shipment');
  const child = spawn('./dispatch-session.py',[order,'--port','0','--actor','Warehouse QA']);
  const output = createInterface({input:child.stdout});
  let browser;
  try {
    const [start] = await once(output,'line');
    browser = await chromium.launch({channel:'chrome'});
    const page = await browser.newPage({locale:'en-US',viewport:{width:1440,height:960}});
    const errors = [];
    page.on('pageerror', err => errors.push(err.message));
    await page.goto(start);
    const operator = new URL(page.url()).origin + '/basket-rescue/';
    const command = operator + '#/command/' + order;
    const btn = name => page.getByRole('button',{name,exact:true}).click();
    await page.goto(command);
    await btn('Post case action');
    await page.getByLabel('Case action').selectOption('handoff');
    assert.equal((await details()).owner, 'Warehouse QA');
    await page.goto(operator + '#/orders/' + order);
    await btn('Calculate live quote');
    await btn('Confirm reservation · 40 units');
    await page.getByRole('link',{name:/View receipt #/}).first().click();
    for (const action of ['Ship 40 units','Sign for 40 units','Assemble 273 baskets','Dispatch order']) await btn(action);
    await page.getByText(/^BR-OUT-/).first().waitFor();
    await page.goto(command);
    let state = await details();
    assert.equal(state.stage,'Awaiting customer');
    assert.equal(state.decision.alternatives.length,3);
    const queue = await (await fetch(base+'data?view=command')).json();
    assert.equal(queue.queue.find(r=>r.orderId===order).stage,'Awaiting customer');
    const post = async (action, fields) => {
      await page.getByLabel('Case action').selectOption(action);
      for (const [label,value] of fields) {
        const control=page.getByLabel(label,{exact:true});
        if (label==='Delivery outcome') await page.getByRole('combobox',{name:label,exact:true}).selectOption(value);
        else await control.fill(String(value));
      }
      const reply=page.waitForResponse(r=>r.url().endsWith('/lifecycle') && r.request().method()==='POST');
      await btn('Post case action');
      const response=await reply;
      assert.ok(response.ok(),JSON.stringify(await response.json()));
      // Wait for the event-driven queue refresh before filling the next form.
      await page.waitForFunction(v=>document.querySelectorAll('.rc-console').length &&
        Array.from(document.querySelectorAll('li')).some(el=>el.textContent.includes(v)), fields.find(x=>x[0]==='Delivery reference')[1]);
      return details();
    };
    state=await post('pod',[['Delivery outcome','short'],['Quantity signed',260],['Discrepancy note','13 missing'],
      ['Delivery reference','QA-POD-260'],['Scenario minute after planning start',230]]);
    assert.equal(state.exceptionQty,13);
    const exceptionList=await (await fetch(base+'data?view=command&filter=exceptions')).json();
    assert.ok(exceptionList.queue.some(r=>r.orderId===order));
    state=await post('replace',[['Quantity',13],['Resolution reason','Complete the order'],['Delivery reference','QA-REPLACE-13'],
      ['Scenario minute after planning start',235]]);
    assert.equal(state.lines.length,2);
    state=await post('pod',[['Delivery outcome','accepted'],['Delivery reference','QA-POD-13'],
      ['Scenario minute after planning start',245]]);
    assert.equal(state.stage,'Delivered'); assert.equal(state.receivedQty,273);
    assert.equal(state.shippedOnTime,1); assert.equal(state.customerOnTime,0);
    // Verify the original alert, warehouse operator and outstanding quantity against the posted projection.
    assert.equal(state.exceptionQty,0); assert.equal(state.awaitingQty,0);
    assert.ok(state.alerts.some(e=>e.id && e.utc && e.status==='closed'));
    assert.deepEqual(state.movements.map(e=>e.action),['confirm','ship','receive','assemble','dispatch']);
    assert.ok(state.movements.every(e=>e.actor==='Warehouse QA' && e.utc));
    assert.notEqual(state.lines[0].shipment,state.lines[1].shipment);
    assert.deepEqual(errors,[]);
    console.log('PASS: browser order '+order+', shipment '+state.shipmentId+', replacement '+state.lines[1].shipment+', signed 260 + 13, dispatch on time, customer late.');
  } finally {
    child.kill();
    if (browser) await browser.close();
  }
}
verifyDelivery().catch(err=>{console.error(err);process.exitCode=1;});
