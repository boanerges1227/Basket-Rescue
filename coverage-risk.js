// 官方销售快照的只读情景。演练凭据和承诺不进入原库存、BR14 日志或实际发运记录。
(() => {
  'use strict';
  const node=typeof module!=='undefined';
  const C=node?require('./coverage.js'):window.Coverage;
  const D=node?require('./dual.js'):window.DualCoverage;
  const rules=node?require('./desk-rules.js'):window.RescueRules;
  const ai=node?require('./desk-ai.js'):window.DeskAI;
  const DAY=86400000;
  const named=value=>typeof value==='string' && value.length>0 && value.trim()===value;
  const quantity=n=>Number.isSafeInteger(n) && n>0;
  const valid=date=>typeof date==='string' && /^\d{4}-\d{2}-\d{2}$/.test(date)
    && Number.isFinite(Date.parse(date)) && new Date(date).toISOString().slice(0,10)===date;
  const available=(expires,day)=>Date.parse(expires)>Date.parse(day)+21*DAY;
  const shortages=pool=>Object.fromEntries(pool.shortages.map(c=>[c.sku,c.gap]));

  // 不能让不安全的整数因浮点舍入变成另一笔有效供货。
  function total(a,b) {
    if(!Number.isSafeInteger(a+b)) throw Error('quantity');
    return a+b;
  }

  // 官方 UUID 大小写等价，外部业务批号仍区分大小写。
  const lotKey=id=>typeof id==='string'&&/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(id)?id.toLowerCase():id;

  // 使用固定字段顺序构造凭据键。相同凭据的数值、效期或核验状态改变时按冲突处理。
  function eventKey(e) {
    const {source,line,id,kind,quantity,date,lotId,sku,expires,verified}=e;
    // 凭据键和核验使用一致的单位大小写规则，原始证据保留录入时的写法。
    const unit=typeof e.unit==='string'?e.unit.toUpperCase():e.unit;
    return JSON.stringify({source,line,id,kind,quantity,date,lotId:lotKey(lotId),sku,expires,unit,verified});
  }

  // 先核实来源和计量单位。承诺可缺批次信息，实收必须另有新批号和有效的到仓、效期日期。
  function classifyEvent(e,pool,inventory) {
    if(!['promise','receipt'].includes(e.kind)||![e.source,e.line,e.id,e.sku].every(named)
      ||!Object.hasOwn(pool.demand,e.sku)||!quantity(e.quantity)||(e.verified!==undefined&&e.verified!==true)
      ||(e.unit!==undefined&&(!named(e.unit)||e.unit.toUpperCase()!=='EACH'))
      ||!valid(e.date)||e.date<pool.day) return 'unverified';
    if(e.kind==='receipt'&&(!named(e.lotId)||inventory.has(lotKey(e.lotId))||!valid(e.expires))) return 'unverified';
    if(e.date>pool.packDay) return 'late';
    if(e.expires) {
      if(!valid(e.expires)) return 'unverified';
      if(!available(e.expires,pool.packDay)) return 'expired';
    }
    return e.kind==='receipt'?'received':'promised';
  }

  // 分两遍处理，确保冲突不会因为事件顺序不同而留下第一条虚假的可用库存。
  function reconcile(pool,events) {
    const inventory=new Set(pool.lots.map(l=>lotKey(l.id))), seen=new Set(), claims=new Map();
    const rows=events.map(e=>({...e,status:'unverified'}));
    const lineKey=e=>JSON.stringify([e.source,e.line,e.sku]);
    // 同一承诺行、收货凭据或收货批次均不允许重复占用。
    function claim(key,e) {
      const id=JSON.stringify(key), prior=claims.get(id);
      if(prior) prior.status=e.status='conflict';
      else claims.set(id,e);
    }
    for(const e of rows){
      const key=eventKey(e);
      if(seen.has(key)){e.status='duplicate';continue}
      seen.add(key);
      e.status=classifyEvent(e,pool,inventory);
      if(![e.source,e.line,e.id].every(named)) continue;
      if(e.kind==='promise') claim(['promise',e.source,e.line],e);
      if(e.kind==='receipt'){
        claim(['receipt',e.source,e.line,e.id],e);
        if(named(e.lotId)) claim(['lot',lotKey(e.lotId)],e);
      }
    }
    const delivered=new Map(), bySku=new Map();
    for(const {sku} of pool.components) bySku.set(sku,{promised:0,received:0,unverified:0,outstanding:0});
    for(const e of rows){
      const sums=bySku.get(e.sku);
      if(!sums||!quantity(e.quantity)) continue;
      if(e.status==='unverified') sums.unverified=total(sums.unverified,e.quantity);
      if(e.status==='received') sums.received=total(sums.received,e.quantity);
      // 已知迟到或跨过效期门槛的批次也要冲销承诺，否则它会凭空回到预计列。
      if(e.kind==='receipt'&&['received','expired','late'].includes(e.status)){
        const key=lineKey(e);
        delivered.set(key,total(delivered.get(key)||0,e.quantity));
      }
    }
    for(const e of rows) if(e.status==='promised'){
      const sums=bySku.get(e.sku);
      sums.promised=total(sums.promised,e.quantity);
      sums.outstanding=total(sums.outstanding,Math.max(0,e.quantity-(delivered.get(lineKey(e))||0)));
    }
    return {rows,bySku};
  }

  // 从业务日未隔离的合格库存出发。先扣效期，再扣隔离，确保同一批次最多扣一次。
  function changes(original,pool,events=[]) {
    const eligible=new Set(original.lots.filter(l=>l.eligible).map(l=>l.id));
    const expiredLots=[],heldLots=[];
    for(const lot of pool.lots){
      if(!eligible.has(lot.id)||!lot.qty||lot.eligible) continue;
      if(!available(lot.expires.slice(0,10),pool.packDay)) expiredLots.push(lot);
      else if(lot.held) heldLots.push(lot);
    }
    const sum=(lots,sku)=>lots.reduce((n,l)=>l.sku===sku?n+l.qty:n,0);
    const {rows,bySku}=reconcile(pool,events);
    const components=pool.components.map(c=>({...c,addedDemand:c.demand-(original.demand[c.sku]||0),
      expired:sum(expiredLots,c.sku),held:sum(heldLots,c.sku),...bySku.get(c.sku)}));
    return {components,events:rows,expiredLots,heldLots,
      addedOrders:pool.openOrders-original.openOrders,addedBaskets:pool.openBaskets-original.openBaskets};
  }

  // 在排单指纹上追加模拟供货凭据。仅用于使旧解释失效，不能代替服务端的复核。
  function fingerprint(frontier,events) {
    const keys=events.map(e=>JSON.stringify([eventKey(e),e.status])).sort();
    const data=JSON.stringify([frontier.inputsHash,frontier.status,keys]);
    let hash=0xcbf29ce484222325n;
    for(let i=0;i<data.length;i++) hash=BigInt.asUintN(64,(hash^BigInt(data.charCodeAt(i)))*0x100000001b3n);
    return hash.toString(16).padStart(16,'0');
  }

  // 包装日重新建池，原始销售快照保持不变。周一对照从同一业务日出发，不提前包装或补货。
  function stress(snapshot,query={},events=[]) {
    const {basis='requested',packDay=snapshot.day,heldIds=[],pinnedIds=[],maxLoss=0}=query;
    const original=C.buildPool(snapshot,basis);
    const pool=packDay===snapshot.day&&!heldIds.length?original:C.buildPool(snapshot,basis,packDay,heldIds);
    const constraints={pinnedIds:Array.isArray(pinnedIds)?[...pinnedIds]:null,maxLoss,
      target:query.target===undefined?pool.openOrders:query.target};
    const base=C.allocate(pool),frontier=C.frontier(pool,base,constraints);
    const evidence=changes(original,pool,events);
    const sku=pool.shortages.length===1?pool.shortages[0].sku:null;
    const {received=0,outstanding=0,promised=0,unverified=0}=evidence.components.find(c=>c.sku===sku)||{};
    // 不同物料绝不相加。多个瓶颈保留供需明细，停止单料反推和按实收推算整单数。
    const ok=frontier.status==='ok';
    const plan=pool.shortages.length===1&&!pool.issues.length?C.allocate(pool,C.byUsage(pool)):null;
    const swap={plan,...(plan?rules.diff(base.rows,plan.rows):{gain:[],loss:[]})};
    const fit=n=>ok?C.attainable(pool,base,constraints,n):null;
    const onHand=fit(received), projected=outstanding?fit(total(received,outstanding)):onHand;
    const remaining=ok?Math.max(0,frontier.minExtra-received):null;
    const below=ok&&frontier.minExtra>0?fit(frontier.minExtra-1)?.count??null:null;
    const day=new Date(snapshot.day);
    day.setUTCDate(day.getUTCDate()+((8-day.getUTCDay())%7||7));
    const next=day.toISOString().slice(0,10);
    const wait=next===packDay?pool:C.buildPool(snapshot,basis,next,heldIds);
    const monday={packDay:next,openOrders:wait.openOrders,openBaskets:wait.openBaskets,
      shortageBySku:shortages(wait),issues:wait.issues,...changes(original,wait)};
    // 单料接口保留原语义，双料回放同时使用每种组件各自的合格记录。
    const dual=pool.shortages.length===2?D.evaluate(pool,base,constraints,evidence):null;
    return {pool,base,dual,frontier,swap,received,outstanding,promised,unverified,remaining,below,onHand,projected,
      shortageBySku:shortages(pool),evidence,monday,query:{basis,packDay,heldIds:pool.heldIds,...constraints},
      inputsHash:fingerprint(frontier,evidence.events)};
  }

  // 解释只取本次计算结果和能打开的原始订单、批次，不调用预测、查询或写入接口。
  function answer(intent,result,locale='en',selected) {
    const {pool,base,frontier:f,query,inputsHash,monday,swap,onHand,received,remaining,below}=result;
    const L=(en,zh)=>locale==='zh-CN'?zh:en;
    const orders=new Map(pool.orders.map(o=>[o.id,o]));
    const refs=(ids,lots=[])=>[...ids.map(id=>({kind:'order',id})),...lots.map(l=>({kind:'lot',id:l.id}))];
    const reply=(text,refs)=>({intent,text,refs,inputsHash});
    const unknown=()=>({intent:'unknown',refs:[],inputsHash,
      text:L('Check the current inputs or choose a question above.','请核对当前条件，或点击上方的问题。')});
    if(intent==='wait'&&!monday.issues.length){
      const {packDay,openOrders,openBaskets,shortageBySku,components,expiredLots}=monday;
      const gaps=Object.entries(shortageBySku).map(([sku,n])=>sku+' −'+n).join(', ')||L('none','无');
      const aging=components.filter(c=>c.expired).sort((a,b)=>a.stock-a.demand-(b.stock-b.demand));
      const nearest=aging[0];
      const text=L('Waiting until '+packDay+' with no early packing or inventory movements gives '+openOrders+
        ' open orders, '+openBaskets+' baskets. Shortages are '+gaps+'.',
        '等到 '+packDay+'，期间不提前包装、无出入库，累计欠发 '+openOrders+' 单、'+openBaskets+' 篮。缺口为 '+gaps+'。');
      const expiry=nearest?L(' '+nearest.sku+' loses '+nearest.expired+' units to the shelf-life rule, leaving '+nearest.stock+'.',
        nearest.sku+' 有 '+nearest.expired+' 件跨过效期门槛，还剩 '+nearest.stock+' 件可用。'):'';
      const lots=expiredLots.filter(l=>l.sku===nearest?.sku);
      return reply(text+expiry,refs([],lots.length?lots:pool.lots.filter(l=>l.eligible&&l.qty).slice(0,1)));
    }
    if(intent==='swap'&&swap.plan){
      const {loss,gain}=swap;
      if(selected){
        if(f.status!=='ok'||!query.pinnedIds.includes(selected)) return unknown();
        const displaced=loss.includes(selected);
        return reply(L('Order '+selected+' is protected in C. Compared with A, B '+(displaced?'displaces':'does not displace')+' it.',
          '订单 '+selected+' 在方案 C 中必保。与 A 相比，B '+(displaced?'会':'不会')+'挤掉此单。'),refs([selected]));
      }
      const lost=loss.map(id=>orders.get(id).store+' · '+id.slice(0,8)).join(', ');
      return reply(L('Compared with A, B gains '+gain.length+' orders and displaces '+loss.length+'.',
        '与 A 相比，B 新增 '+gain.length+' 单，挤掉 '+loss.length+' 单。')+(lost?' '+lost:''),
        refs(loss.length||gain.length?[...loss,...gain]:base.ids.slice(0,1)));
    }
    if(f.status!=='ok') return unknown();
    const sku=f.sku, target=query.target;
    const sources=pool.lots.filter(l=>l.sku===sku&&l.eligible&&l.qty);
    if(intent==='why'){
      const {minExtra:n,gain,loss}=f;
      let text=L('To cover '+target+' orders with at most '+query.maxLoss+' displaced, the minimum is '+n+' extra '+(sku||'')+' units.',
        '目标 '+target+' 单，最多改排 '+query.maxLoss+' 单，至少补 '+n+' 件 '+(sku||'')+'。');
      // 保留基线且没有余量时，新增单的用量之和正好等于最低量。允许改排时改用少一件的反证。
      if(n>0&&!loss.length&&!base.remaining[sku]&&gain.length<=12){
        const units=gain.map(id=>orders.get(id).needs[sku]||0).sort((a,b)=>a-b);
        text+=L(' Keeping all '+base.count+' orders uses up stock. New orders need ',
          '保留原 '+base.count+' 单已用完库存，新增订单共需 ')+units.join(' + ')+' = '+n+L('.','。');
      }
      if(n>0) text+=below===null?
        L(' With '+(n-1)+', the protection rules cannot be met.','补 '+(n-1)+' 件时无法满足保护条件。'):
        L(' With '+(n-1)+', at most '+below+' orders fit.','只补 '+(n-1)+' 件最多齐套 '+below+' 单。');
      return reply(text,refs(gain.length?[...gain,...loss]:base.ids.slice(0,1),sources));
    }
    if(intent==='partial'){
      // 实收只与原排单比较，先列实收新增，再列失去覆盖的订单。无法满足保护条件时仅提供批次。
      const {gain,loss}=onHand?rules.diff(base.rows,onHand.rows):{gain:[],loss:[]};
      const ids=gain.length||loss.length?[...gain,...loss]:onHand?.ids.slice(0,1)??[];
      const actual=onHand?L('Covered orders total '+onHand.count+'.','可齐套 '+onHand.count+' 单。'):
        L('The protection rules cannot be met.','无法满足保护条件。');
      return reply(L('The simulation includes '+received+' accepted units of '+(sku||'stock')+'. ',
        '模拟合格实收 '+received+' 件 '+(sku||'')+'。')+actual+L(' For '+target+' orders, '+remaining+
        ' more units are needed.','达成 '+target+' 单目标还需 '+remaining+' 件。'),refs(ids,sources));
    }
    return unknown();
  }

  // 有限只读语法。只在完整问句内识别数量和目标，供货数量不能挪作目标订单数或反向套用。
  const patterns={
    why:[
      /^(?:why (?:are |do we need |is (?:the minimum )?)?(?:at least )?@(?: enough| needed)?(?: for #)?|why this quantity|what is the minimum(?: quantity| replenishment)?)$/,
      /^(?:(?:保住#)?(?:为什么|为何)(?:是|至少|需要|要补|补|至少要补|至少需要)?@(?:就够了?|才够|就可以)?|为什么要补这些|最低补货量是多少)$/,
    ],
    partial:[
      /^(?:what (?:happens )?if (?:we )?(?:only )?(?:receive )?@(?: arrive| are received)?|(?:only )?@ received|how many orders (?:can we cover )?with @|can we cover # with @|how many (?:packs|units) (?:have )?arrived|partial receipt)$/,
      /^(?:(?:若|如果)?(?:只|仅|只能)?(?:实收|收到|收了|到|到货|到了)@(?:怎么办|还差多少(?:件|包)?|能配几单|能齐套多少单|能保住#吗)?|部分实收)$/,
    ],
    swap:[
      /^(?:who loses(?: out if we reschedule| coverage)?|which (?:orders|stores) (?:lose coverage|are displaced)|which orders does (?:plan )?b displace|who is affected by (?:plan b|rescheduling))$/,
      /^(?:改排(?:会)?影响谁|谁会被挤掉|哪几家门店要改排|(?:b方案|方案b)(?:会)?挤掉哪些订单|哪些订单失去覆盖|(?:换成)?方案b谁受影响)$/,
    ],
    wait:[
      /^(?:(?:what (?:is|are) the risks? of )?waiting until|wait until|what (?:happens )?if we (?:wait until|pack on)|what runs short on|do we have enough stock on) monday$/,
      /^(?:等到(?:周一|星期一)|(?:等到)?(?:周一|星期一)(?:才包装|再包装)?(?:风险在哪里|有什么风险|会缺什么料|库存还够吗|会怎样))$/,
    ]
  };
  const digits=['zero','one','two','three','four','five','six','seven','eight','nine','ten'];
  const numbers=/(\d+|[零一二三四五六七八九十]|zero|one|two|three|four|five|six|seven|eight|nine|ten)\s*(packs?|units?|orders?|件|包|张?单)/g;

  // 旧分类器仅用于已限定的无数字问法。其他问题必须完整匹配一个意图，歧义、写操作和旧数字均退回按钮。
  function explainCoverage(question,result,locale='en') {
    const respond=(intent,id)=>answer(intent,result,locale,id);
    if(typeof question!=='string'||question.length>160) return respond('unknown');
    let q=question.normalize('NFKC').trim().toLowerCase().replace(/[?.!]$/,'').trim().replace(/\s+/g,' ');
    if(!q||/[@#]/.test(q)) return respond('unknown');
    const order=q.match(/^would b displace order ([a-z0-9-]+)$/)||q.match(/^方案b会挤掉订单\s*([a-z0-9-]+)吗$/);
    if(order){
      const id=result.query.pinnedIds?.find(id=>named(id)&&id.toLowerCase()===order[1]);
      return id?respond('swap',id):respond('unknown');
    }
    if(ai&&/^(?:最少要补多少(?:件|包)|最少补货量|实际收到几包|已收多少件?|实收几件|how many (?:packs|units) (?:are )?needed|how many (?:were )?received|minimum units)$/.test(q)){
      const intent=ai.classify(q);
      return respond(intent==='need'?'why':intent==='received'?'partial':'unknown');
    }
    const amounts=[],targets=[];
    q=q.replace(numbers,(_,token,unit)=>{
      const value=/^\d+$/.test(token)?Number(token):Math.max(digits.indexOf(token),'零一二三四五六七八九十'.indexOf(token));
      if(/^(orders?|张?单)$/.test(unit)){targets.push(value);return '#'}
      amounts.push(value);return '@';
    }).replace(/(?<=[\u3400-\u9fff@#]) +(?=[\u3400-\u9fff@#])/g,'');
    const matches=Object.keys(patterns).filter(intent=>patterns[intent].some(re=>re.test(q)));
    if(matches.length!==1||targets.some(n=>n!==result.query.target)) return respond('unknown');
    const [intent]=matches;
    const expected=intent==='why'?result.frontier.minExtra:result.received;
    return respond(amounts.some(n=>n!==expected)?'unknown':intent);
  }

  const api={stress,answer,explainCoverage};
  if(node) module.exports=api;
  else window.CoverageRisk=api;
})();
