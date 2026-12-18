# Basket Rescue 1.8 · 双料齐套 / Two-part coverage

## 试一次采购取舍

在「整单齐套试算」选择「12 月 16 日 · 双料演练」。这是一个新的模拟情景，会重置先前的筛选和假设。默认仍从 12 月 11 日的单料试算进入。快照之后没有提前包装、发运或额外出入库。按要求日汇总，标准配方，批次剩余效期严格超过 21 天。12 月 16 日的 165 单共 234 篮，日期优先可配齐 128 单。

| 拐杖糖新增量 | 姜饼新增量 | 保护全部基线后的可齐套单数 |
|---:|---:|---:|
| 74 包 | 1 件 | 163 |
| 73 包 | 2 件 | 163 |
| 74 包 | 2 件 | 164 |
| 75 包 | 0 件 | 164 |
| 78 包 | 2 件 | 165 |

1. 选择 R1 或 R2，核对「实收后再补」。切换路线保留输入。每条路线使用各自的一组最低补量，按单独立检查全部物料，先用合格批次再用模拟补货。点击「查看实收名单」只看当前合格数量能保住的订单。
2. 比较暂缓单。R1 可以暂缓一张耗糖 4 包、不用姜饼的单，R2 可以暂缓一张耗糖 3 包、耗姜饼 4 件的单。两者配方不变。示例按日期和订单号稳定选择，未按利润或篮数优化。选择 R1，在「同量可暂缓订单」将 CUST002 的 76eb37dc 设为必保，暂缓单改为 CUST009 的 f0e7e27c，配齐 232 篮。展开逐单差异查看缺料及拣货批次。
3. 在每个物料下展开在途明细。只展示快照日已发运而交付日期为空的 PART001 和 PART004 运输行。21 行中 9 行 ETA 早于 12 月 11 日。它们可能尚未更新，先查收货凭据、批号、效期、库存是否已记账、货源归属。每条发运抵扣量均为 0。ETA 只代表当前快照，无法据此还原历史准点率。
4. 询问「姜饼未到怎么办」，导出双语交班摘要和 BR18 JSON。以选定路线和指纹匹配当前输入。任何业务条件变化后请重新导出。BR17 仍为单料，原工单按原凭据算法核验。BR18 是本机复核资料，未签名，不可直接写回 SCO。承诺只计入预计，未提供批号的实收不进入现货。
5. 双料只支持零改排。必保单所需量超过实收时显示差额。异常凭据按 SKU 排除，源数据异常、三料以上、无效约束或超出计算预算时不推荐精确路线。预算为至多 200 张待选单、100,000 个状态、2,000,000 次转移、64 条非支配路线。

## English walkthrough

Open Kit coverage and start **Dec 16 · Two shortages**. This resets the scenario. The December 11 snapshot stays fixed. Assume no interim activity and use lots with more than 21 days left. The baseline covers 128 of 165 orders. Compare R1 and R2 with target 164 and zero displacement.

R1 adds 74 packs and two gingerbread units. R2 adds 75 packs and zero gingerbread units. R2 defers a different order, freeing four gingerbread units. Recipes stay fixed. The selected route shows a feasible list. Protect an order to force a new choice. Use **Inspect receipts** to see what is feasible today. Promises affect the projection only. Inbound lines have no stock credit until separately verified.

Export the bilingual handover and the BR18 review JSON. Re-export after any change. BR17 remains the single-part format. The two-part view cannot post receipts or create a review task. For three or more shortages, invalid inputs or computation limits, use the baseline and component details.

## 复算 / Reproduce

```sh
python3 sales.py
python3 tests/dual-reference.py
python3 tests/inbound-check.py dist/reference/在途核对.csv
node --test tests/dual.cjs tests/dual-oracle.cjs tests/coverage.cjs tests/coverage-risk.cjs tests/desk.cjs tests/desk-ai.cjs
node tests/dual-audit.cjs dist/reference/双料试算.csv
node tests/browser-dual.cjs http://127.0.0.1:52873/basket-rescue/
```

浏览器测试需要可由 Node 加载的 Playwright 和本机 Chrome。独立对照脚本从 CSV 建立 SQLite 视图。验收比较每个目标的补量集合，并逐条检查基线、批次余额和任一正补量减一后的结果。性能计时覆盖建池、齐套、动态规划和批次回放，未包含网络及 DOM 渲染。
