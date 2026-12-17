// 本地双语意图识别。仅返回受支持的证据键，不生成业务数字，也没有网络或写入能力。
(() => {
  'use strict';
  const samples={
    covered:['保住哪些订单','哪些门店获救','推荐保谁','orders covered','which orders saved','who benefits'],
    lost:['牺牲哪些订单','失去覆盖','推迟哪张单','which orders lose coverage','lost orders','who loses'],
    why:['为什么推荐这个方案','推荐理由','为什么选择','why this plan','why recommend','explain strategy'],
    fee:['运费金额','需要多少钱','运费多少','freight cost','shipping fee','how expensive'],
    need:['最少补货量','至少几件','最少要补','minimum units','units needed','how many packs needed'],
    deadline:['最晚齐料时间','几点齐料','到货截止','latest usable time','assembly deadline','when must stock arrive'],
    call:['何时催单','几点催单','最晚打电话','call supplier','when to call','latest call'],
    received:['实际收货数量','已收多少','实收几件','received units','how many received','actual receipts'],
    gap:['提前批还欠','还差多少件','缺口','early shortfall','how many missing','gap remaining']
  };
  // 用英文关键词和中文二元字组建立稀疏向量，忽略疑问词，避免相同句式主导匹配。
  function tokens(text) {
    const set=new Set(text.toLowerCase().match(/[a-z]+/g)||[]);
    for (const word of 'the which are is this when what how many a i for should were to of'.split(' ')) set.delete(word);
    for (const part of text.match(/[\u3400-\u9fff]+/g)||[]) {
      for (let i=1;i<part.length;i++) set.add(part.slice(i-1,i+1));
    }
    return set;
  }
  const training=Object.entries(samples).flatMap(([key,examples])=>examples.map(q=>[key,tokens(q)]));
  // 余弦最近邻加拒答阈值。涉及签收、外部订单和操作指令时不推断。
  function classify(query) {
    if (/签收|删除|确认|下单|写入|send|sign|confirm|post|delete|\d/i.test(query)) return 'unknown';
    const q=tokens(query), scores={};
    for (const [key,v] of training) {
      let common=0;
      for (const t of q) if (v.has(t)) common++;
      const score=common/Math.sqrt((q.size||1)*v.size);
      scores[key]=Math.max(scores[key]||0,score);
    }
    const [[key,a],[,b]]=Object.entries(scores).sort((x,y)=>y[1]-x[1]);
    return a>=0.39 && a-b>=0.07?key:'unknown';
  }
  if (typeof module!=='undefined') module.exports={classify};
  else window.DeskAI={classify};
})();
