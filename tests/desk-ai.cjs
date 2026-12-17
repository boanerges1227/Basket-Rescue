// 中英文自由问法与证据键必须一致，未知或越权问题拒答。
const test=require('node:test'), a=require('node:assert/strict');
const ai=require('../web/desk-ai.js');
const prompts=[
 ['covered','哪些订单可以保住','Which orders are covered?'],
 ['lost','会牺牲哪张订单','Which orders lose coverage?'],
 ['why','为什么选择这个方案','Why choose this plan?'],
 ['fee','运费需要多少钱','What is the freight cost?'],
 ['need','最少要补几件','How many units are needed?'],
 ['deadline','最晚几点齐料','Latest usable time?'],
 ['call','何时催单','When should I call?'],
 ['received','已收多少件','How many were received?'],
 ['gap','提前批还欠多少','What is the early shortfall?'],
 ['unknown','谁已经签收','Who signed for delivery?']
];
for (const [key,zh,en] of prompts) test(key,()=>{
  for (const q of [zh,en]) a.equal(ai.classify(q),key,q);
});
test('unknown, wrong order and mutation refused',()=>{
  for (const q of ['删除订单','write a poem','确认收货','What is freight for BR14-Z?','明天天气','confirm receipt']) a.equal(ai.classify(q),'unknown');
});
