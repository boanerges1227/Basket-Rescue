# Basket Rescue｜节日礼篮交付调度台

## ⭐ 1.8.0 新功能 · 姜饼没到，怎样配齐 164 单？

[打开只读演示](https://boanerges1227.github.io/Basket-Rescue/#/rescue?view=coverage)，选择 **12 月 16 日 · 双料演练**。模拟实收 74 包拐杖糖和 1 件姜饼后，可以配齐 163 单。再补 1 件姜饼或 1 包糖，都能达到 164 单，并保住原排的 128 单。即使姜饼完全未到，75 包糖也够。切换路线，查看哪张订单需要暂缓。

展开两种物料的在途明细，优先核实 9 条已过 ETA 的记录。双料只读，支持导出 BR18 复核清单与双语交班摘要。

[▶ 观看 1.8.0 演示 · 165 单只能配齐 164 单，哪一单该等？（YouTube，1 分 36 秒，英文字幕）](https://youtu.be/JcWhilyyotQ)

[双料操作指南](https://github.com/boanerges1227/Basket-Rescue/blob/v1.8.0/docs/dual-coverage.md) · [下载 v1.8.0](https://github.com/boanerges1227/Basket-Rescue/releases/tag/v1.8.0)

## 12 月 11 日 · 补 5 包，多配齐 4 单，原有 104 单全部保留

在 CrunchCo 12 月 11 日的 **113 张待发订单**中，两种方案都能配齐 **108 单**。方案 B 只用现货，但会挤掉原排单中的 **3 单**。方案 C 补进 **5 包拐杖糖**，就能在保住原有 **104 单**的同时再配齐 **4 单**。

> **[▶ 免登录在线试算](https://boanerges1227.github.io/Basket-Rescue/#/rescue?view=coverage)** · 填入承诺 **5 包**、合格实收 **3 包**，当前可配齐 **107 单**，剩余 **2 包**到货后预计可配齐 **108 单**。

- **中英文离线问答。** 试着问“B 方案挤掉哪些订单”，直接查看受影响的订单。
- **逐单追溯。** 对比哪些门店的订单新增或被挤掉，查看拣货批次和效期不合格的原因，导出 JSON 凭据。
- **在 InterSystems SCO 中跟进。** 在本地操作员会话中认领工单、登记分次收货、交班，由主管复核结案。

**Basket Rescue 1.8.0** · [English](README.md) · 简体中文 · [参赛加分表](https://github.com/boanerges1227/Basket-Rescue#bonus-table) · [v1.8.0 安装包及校验文件](https://github.com/boanerges1227/Basket-Rescue/releases/tag/v1.8.0) · [决策台使用与本地验收](docs/decision-desk.md)

[YouTube 演示（英文字幕，3 分 17 秒，v1.5.0 预览版）](https://youtu.be/nSJodJRw3bY)

## 保留原来的 104 单，再配齐 4 单，需要多少拐杖糖？

在独立环境运行 `./start.sh`，打开[整单齐套试算](http://127.0.0.1:52873/basket-rescue/#/rescue?view=coverage)，也可以从销售对账进入。将目标设为 **108 单**，最多改排 **0 单**。新增的 4 单分别需要 1、1、1、2 包，合计 5 包。如果要配齐全部 113 单，则需补 16 包。

点击「查看实收方案」检查哪些订单已经备齐物料。只有合格实收才计入当前可齐套量。按[操作员说明](docs/decision-desk.md#coverage)可进入独立的 SCO 复核与交班会话。

**Basket Rescue** 可以从一条采购 ETA 变更追到受影响的销售订单。从指挥台或采购预测打开「多单联动救援」，设置运费上限或必保订单，对照两种策略如何分配同一批库存。展开订单可以查看缺口、预计齐套时间以及与哪些订单争用货源。[本地验收记录](docs/acceptance-1.4.md)

演练中 BR14-A 需要 10 件，BR14-B 和 BR14-C 各需 5 件。运行 `./dispatch-session.py BR14-B --actor Alex` 可在本地操作员会话保存方案，并进入该单的实时报价。再次打开方案时，可以对照原试算与后来实际产生的发运单和客户签收凭据。

右上角的 **中文 / English** 可以随时切换语言。首次打开按浏览器偏好显示；切换后会记住选择，并保留当前订单、筛选和已编辑的草稿。采购预测 CSV 沿用原有英文字段，便于程序导入。

## 在线试用

[进入只读演示](https://boanerges1227.github.io/Basket-Rescue/#/rescue)，无需登录。将运费上限从 19 元改为 20 元，再指定必保 BR14-A，观察推荐方案如何变化。演示使用 SCO 样本快照，库存过账和客户签收仅在本地操作员会话中开放。

- [交互式 API 查询](https://boanerges1227.github.io/Basket-Rescue/docs.html) 实现了 [DPI-I-767](https://ideas.intersystems.com/ideas/DPI-I-767)。输入 PART004 查看临期批次和可用数量。从主干运行 `./start.sh` 后可在[本机接口页](http://127.0.0.1:52873/basket-rescue/docs)查询实时 SCO 数据。
- [下载 Tableau 工作簿](https://boanerges1227.github.io/Basket-Rescue/BasketRescue.twbx)。第二张工作表按供应商筛选未齐套采购单。SUP-0003 有 8 张，SUP-0001 有 4 张。可与[供应商明细](https://boanerges1227.github.io/Basket-Rescue/#/suppliers)核对。 已在 Mac Tableau Reader 中验证供应商与交付状态筛选，BI 加分已加入英文 [Bonus Table](README.md#bonus-table)，等待主办方核定。
- [验证步骤及数据来源](https://github.com/boanerges1227/Basket-Rescue/blob/main/docs/contest-review.md)。已发布的 v1.4.0 归档不含新增接口页。

## 先试一张订单

运行 `./start.sh`，打开[订单指挥台](http://127.0.0.1:52873/basket-rescue/#/command/BR-LOT-001)。将到仓时间从 15:00 拖到 15:40，30 分钟的装配会让订单从提前 30 分钟变为晚 10 分钟。右侧能查到为什么 713 件账面库存中只有 233 件符合装配条件。[指挥台截图](docs/media/rescue-command.png)

要实际过账，运行 `./dispatch-session.py BR-LOT-001 --actor Alex` 并打开一次性链接。从 **Order command center** 认领该单，进入 **Open order** 完成预留、调拨、签收、装配和发运。回到同一订单记录客户签收；短收可补发并独立记录第二张客户回执。经授权核销需要在启动本地操作员会话时显式指定 `--allow-writeoff`。[验收与升级证据](docs/acceptance-1.3.md)

[采购预测](http://127.0.0.1:52873/basket-rescue/#/forecast) 可查看每日追单优先级、缺口和实际到货，并导出 CSV。最后七天可追 32 单，规则命中 27 单、逻辑回归命中 28 单；候选模型未达到上线门槛，业务界面采用规则排序。[回测口径](docs/forecast.md)

## 五分钟走通仓库演示

在源码目录中运行以下命令，需要 Docker Compose、POSIX Shell 和 Python 3.9 或以上。首次启动会下载镜像并初始化数据。第二条命令打印一次性操作员链接，执行发运期间保持该终端开启。

```sh
./start.sh
./dispatch-session.py BR-LOT-001
```

| 步骤 | 在界面上核对 |
|---|---|
| 1. 打开仓库看板 | 查看待救订单数和活动湿度 Issue。Harrisburg 室外湿度回放显示 81% RH，可查观测时间和告警编号。[仓库总览](http://127.0.0.1:52873/basket-rescue/#/warehouse) |
| 2. 追一张欠交单 | 12 月 11 日到期的 1,267 单中，1,006 单准时齐套（79.40%），229 单迟到收齐，32 单欠交。选择 SUP-0003，再点欠交订单查看商品、缺口和收货记录。[供应商绩效](http://127.0.0.1:52873/basket-rescue/#/suppliers) |
| 3. 核对批次 | PART004 的 70 件在 1 月 1 日到期，恰好剩 21 天，被拣货规则排除。下一可发批次在 1 月 4 日到期，有 93 件。[查看 PART004](http://127.0.0.1:52873/basket-rescue/#/lots/PART004) |
| 4. 完成发运 | 在一次性操作员链接中试算、确认调 40 件，依次发货、签收、装配、发运。在同一凭据中查看各批次实际扣料和 273 篮销售发运单。 |

采购和库存来自 2026 年 12 月 11 日官方快照。救单、调拨与室外湿度回放使用演示数据；重复启动会保留已过账凭据。[仓库总览截图](docs/media/warehouse-overview.png) · [供应商截图](docs/media/suppliers.png) · [发运截图](docs/media/warehouse-shipment.png)

[湿度回放、实况和值班操作](docs/humidity.md) · [多线路多商品调度对照](docs/allocation-benchmark.md)

## SCO 原生分析看板

在 **SC** 命名空间打开 **Analytics → User Portal → Basket Rescue → Warehouse**。120 个官方批次中，8 批已过期（6.67%），54 批在当天至第 21 天到期（45.00%），58 批在此后到期（48.33%）。可按区间、SKU 下钻，或用 **Show selected lots** 核查批号及数量。实际执行 SCO Business KPI `BasketRescueShortLifeLots` 得到 54。[原生下钻截图](docs/media/warehouse-drill.png) · [供应商口径](docs/supplier-performance.md) · [旧凭据升级](docs/upgrade-1.2.md) · [本地验收记录](docs/acceptance.md)

```sh
./tests/warehouse.sh
./tests/supplier.sh
# Run on a dedicated acceptance volume. This test changes replay thresholds and advances the alert and shift history.
./tests/humidity.sh
./allocation.sh benchmark
```

## 从选批次到发运同一张订单

1. 打开本地调度台，首页 **Lot finder** 默认显示姜饼。可按 16 种官方商品的名称选择，也可选择 **Enter another item ID…** 输入其他货号。装配日为 12 月 11 日时，1 月 1 日到期的 70 件被跳过；最早可用批次有 93 件，1 月 4 日到期。页面及 API 均可查看跳过原因。
2. 在查询结果下查看 **BR-LOT-001** 的期初库存。每篮用 1 件姜饼。9 个官方批次副本账面共有 713 件，其中 320 件已过期，160 件剩余保质期不足或等于 21 天。可装配 233 篮，距承诺的 273 篮差 40 件。
3. 点击 **Compare rescue plans** 比较方案。需要实际过账时，运行下方命令并打开打印的一次性链接。选择及时调入 40 件，依次试算、确认、发货、签收、装配、发运。在凭据中核对调入批次、到期时间和按先到期先出顺序扣除的数量。

```sh
./dispatch-session.py BR-LOT-001
```

订单、第二仓与调拨均为合成场景，收货仓使用官方批次的隔离副本。完成发运后，独立批次查询仍可查看原始仓库存。[批次首页](docs/media/shelf-home.png) · [装配批次凭据](docs/media/assembly-picks.png)

## 数据、重放与验证

官方批次查询使用 16 种商品、120 条 SCO 原生库存记录。双仓救单与多单共享库存重放使用独立的自建数据和场景时钟。[CrunchCo 数据出处及接口约定](docs/crunchco-lots.md) · [自建数据生成方法与字段映射](docs/data-map.md)

```sh
./allocation.sh preview
./allocation.sh replay
./tests/smoke.sh
./tests/web-actions.sh
python3 tests/web-lots.py
```

另有只读的窄屏浏览器回归，覆盖商品下拉、手工货号、日期变化和旧链接。在已安装 Node、Playwright 和 Chrome 的环境中运行 `node tests/browser-lots.cjs`。

试算按最晚装配开始时间、优先级从高到低、订单号升序分配库存。无法凑齐整单时，所有组件留给后续订单。重复事件返回原决定；同一事件编号更改输入、场景版本跳号都会被拒绝。使用其他合成数据时，把 JSON 放在 `data/` 下，在 `preview` 或 `replay` 后附文件名。

## 本地验收 v1.8.0 安装包

选择全新的 Compose 项目和空闲端口。已有本地包时保留配套的 `dist/SHA256SUMS` 并跳过打包命令。从源码独立构建且没有配套校验文件时，将校验命令替换为 `shasum -a 256 dist/basket-rescue-1.8.0.tgz` 以记录摘要。

```sh
export COMPOSE_PROJECT_NAME=br18ipmqa
export BASKET_RESCUE_WEB_PORT=53075
python3 package-ipm.py
(cd dist && shasum -a 256 -c SHA256SUMS)
./install-ipm.sh ./dist/basket-rescue-1.8.0.tgz
python3 tests/ipm-sample.py
```

首次过账前运行样本检查，逐文件比对安装结果并核对 11 个 GET 操作。操作员会话须沿用同一项目名与端口。

## 安装已发布的 IPM 包

在 [v1.8.0 源码目录](https://github.com/boanerges1227/Basket-Rescue/tree/v1.8.0)中使用 Docker Compose、curl 和 Python 3.10+ 运行以下命令。安装脚本默认启动独立的 SCO 实例，在 SC 命名空间执行 `zpm "load /tmp/basket-rescue.tgz"` 并导入样本。

```sh
export COMPOSE_PROJECT_NAME=br18-ipm-release
export BASKET_RESCUE_WEB_PORT=52903
curl -fL https://github.com/boanerges1227/Basket-Rescue/releases/download/v1.8.0/basket-rescue-1.8.0.tgz -o basket-rescue-1.8.0.tgz
curl -fL https://github.com/boanerges1227/Basket-Rescue/releases/download/v1.8.0/SHA256SUMS -o SHA256SUMS
shasum -a 256 -c SHA256SUMS
./install-ipm.sh ./basket-rescue-1.8.0.tgz
python3 tests/ipm-sample.py
```

首次安装后，在订单过账前应看到 `BR_IPM_DEMO_OK` 和两行 `PASS`。打开[批次查询](http://127.0.0.1:52903/basket-rescue/#/lots/PART004)，确认 1 月 4 日到期的批次有 93 件可用。直接运行 `./install-ipm.sh` 可以从本地源码构建并安装。

[IPM 安装指南](docs/ipm.md) · [本地验收记录](docs/acceptance.md) · [Open Exchange 应用页](https://openexchange.intersystems.com/package/Basket-Rescue) · [MIT 许可证](LICENSE)

## 参赛加分项

已向 SCO 官方仓库提交两份可复现的问题报告。[#96](https://github.com/intersystems-community/sco-bug-reports/issues/96) 记录了直接关联仓库的告警缺少国家信息的情况。[#97](https://github.com/intersystems-community/sco-bug-reports/issues/97) 记录了计算运输告警影响金额时输出流出现额外诊断文字的问题。两组样本均在 ARM64 和 x86-64 上复现，测试结束后回滚。2026 年 12 月 17 日已完成官方问卷，主办方可按第 11 题中的项目地址核对。

[英文 README 的 Bonus Table](https://github.com/boanerges1227/Basket-Rescue#bonus-table) 列出了申领项及验证步骤。安装包和在线演示均为 v1.8.0，部分历史验证证据对应 v1.4.0。[1.8.0 双料补货演示](https://youtu.be/JcWhilyyotQ)展示两条路线、必保订单、在途核查和交班导出。[早班实机演示（YouTube，英文字幕，3 分 17 秒）](https://youtu.be/nSJodJRw3bY)（[下载 MP4](https://github.com/boanerges1227/Basket-Rescue/releases/download/ipm-v1.5.0/holiday-rush-walkthrough-v1.5.0.mp4)）使用 v1.5.0 预发布版，展示交货延迟后如何分配库存、选择订单并核对客户签收。

[逐项证据与验收指南](docs/contest-evidence.md)汇总了 12 项加分对应的复现操作、预期结果、版本选择和公开文件校验值。[1.4.0 安装指南](docs/ipm.md#install-the-contest-140-package)包含重新验证过的干净环境安装步骤。

## 运行首张订单

安装 Docker Desktop，或安装 Docker Engine 和 Compose 插件。在项目目录中运行：

```sh
./demo.sh
./tests/smoke.sh
```

要导入另一张订单，将新的 JSON 快照放入 `data/`，使用新的订单号，再运行 `./demo.sh filename.json`。

数据库使用独立的 Compose 数据卷，Web Gateway 监听本机回环端口 52873。运行 `docker compose stop` 可停止服务并保留数据，再次运行 `./demo.sh` 即可恢复。

## 核对订单与缺料告警

1. 打开本机管理门户，选择 **SC** 命名空间。社区版新实例的首次登录步骤见官方指南。[本机管理门户](http://127.0.0.1:52873/csp/sys/%25CSP.Portal.Home.zen?$NAMESPACE=SC) · [SCO CE 安装指南](https://community.intersystems.com/post/getting-started-supply-chain-orchestrator-community-edition)
2. 订单 `BR-DEMO-001` 要求 A 仓（`BR-WH-A`）交付 100 篮。每篮需要巧克力 1 盒、茶叶 2 盒；接单时的库存快照记录了 60 盒巧克力和 220 盒茶叶。
3. 整单需要巧克力 100 盒、茶叶 200 盒，因此只缺巧克力 40 盒。只要有一种组件存在缺口，订单就会命中 `BasketRescueShortOrders` 指标并触发告警。
4. 重复导入相同快照会保留原订单。同一订单号对应的数据发生冲突时，导入程序会拒绝写入。首单示例按接单时的可用库存独立计算一张订单的需求。

在管理门户中打开 **SC** 命名空间的 SQL 页面，运行以下查询可查看 SCO 原生告警：

```sql
SELECT uid, status, severity, triggerType, triggerObjectId, impactedObjectId
FROM SC_Data.Issue
WHERE triggerObjectId = 'BasketRescueShortOrders'
  AND impactedObjectId = 'BR-DEMO-001'
```

## 比较等待到货与跨仓调货

导入首单后运行 `./compare.sh`。程序读取已保存的订单，对每条路线独立试算。B 仓库存、预计到货时间和运费均采用演示数据，此步骤只预览方案。[场景参数](data/dispatch.json)

场景从北京时间 14:00 开始。承运商 16:00 截单；客户要求 18:00 前送达，末端配送需要 2 小时，因此最晚发运时间也是 16:00。整批装配耗时 30 分钟，物料最迟须在 15:30 到齐。供应商的 40 盒巧克力预计 17:00 到货。选择等待可按时配齐 60 篮，按时交付整单数为 0，增量运费为 0 元。安排一次跨仓运输的增量运费为 80 元。

| B 仓扣除预留后的可调量 | 调货抵达 A 仓 | 按时齐套篮数 | 按时交付整单数 | 调度建议 |
|---|---|---:|---:|---|
| 25 盒 | 15:00 | 85 | 0 | 等待，保留 B 仓库存，并标记订单延期。 |
| 40 盒 | 15:00 | 100 | 1 | 调 40 盒，最晚 14:30 从 B 仓发车。 |
| 40 盒 | 15:40 | 60 | 0 | 等待，按该路线调货会在截单后 10 分钟才完成装配。 |

JSON 结果以距场景开始的分钟数表示时间。最晚发车时间为负值，表示这条路线需要在本次调度开始前就发车。系统优先选择能按时交付更多**整单**的方案，按时整单数相同时选择增量运费较低的方案。因此，建议等待的订单仍可能延期。

## 确认能及时到达的调拨

运行首单演示后，可以在本机 SCO 中确认调拨。B 仓的原生库存记录为 `BR-WH-B-CHOCOLATE`。首次初始化时在库 60 盒，其中已有预留 20 盒。

```sh
./transfer.sh init
./transfer.sh quote
./transfer.sh confirm PLAN_ID 10
```

将 `PLAN_ID` 替换为 `quote` 返回的方案编号。最后一个参数是从北京时间 14:00 起算的模拟分钟数。`10` 表示 14:10 确认：运输 60 分钟后于 15:10 到货，15:40 完成装配，赶得上 16:00 截单。在第 30 分钟首次确认仍可按时发车，第 31 分钟首次确认则已错过最晚发车时间。

确认时会重新读取场景和 SCO 库存。事务成功后，系统在 B 仓预留 40 盒，并将调度决定写入 `BasketRescue.Reservation`。凭据包含订单、路线、运费、时间和调度原因。重复确认同一方案会返回原凭据。库存发生变化时，命令返回 `status=requote` 和 `reason=stock-changed`，此时应再次运行 `quote` 获取最新建议。确认后可在执行记录中登记发货和签收。

在 **SC** 命名空间运行以下 SQL，可核对 B 仓余量和订单的调拨凭据：

```sql
SELECT uid, quantity, quantityReserved, quantity - quantityReserved AS available
FROM SC_Data.ProductInventory WHERE uid = 'BR-WH-B-CHOCOLATE';

SELECT ID, PlanId, Quantity, ReservedBefore, ReservedAfter, ConfirmedMinute, Reason, Note
FROM BasketRescue.Reservation WHERE OrderKey = 'BR-DEMO-001';
```

## 在浏览器中打开调度台

启动 SCO 后，运行以下命令将调度台安装到本地网关。导入订单即可查看缺料告警，通过命令行或操作员会话确认后即可查看凭据。

```sh
./web.sh
```

1. 打开[风险订单列表](http://127.0.0.1:52873/basket-rescue/#/risks)，在 `BR-DEMO-001` 告警上点击 **Compare plans**。告警显示导入时 A 仓缺少的 40 盒巧克力，来源仓库面板显示 B 仓当前的 SCO 库存。
2. 在[订单方案比较](http://127.0.0.1:52873/basket-rescue/#/orders/BR-DEMO-001)切换三种场景。等待到货只能按时备齐 60 篮，及时调拨 40 盒则能备齐 100 篮。试算显示的 15:00 到货以 14:00 开始调度时立即发车为前提。
3. 点击 **View receipt** 查看已确认的预留，也可以从[调拨执行记录](http://127.0.0.1:52873/basket-rescue/#/records)打开同一张凭据。若在 14:10 确认，凭据显示预计 15:10 到货、增量运费 80 元，B 仓已预留量从 20 盒增至 60 盒。凭据编号由数据库分配。

网关展示 SCO 数据，点击 **Refresh** 可重新加载。在预留和运输期间，原告警保持开放。签收缺少的物料会触发 KPI 重新评估。

### 在订单方案比较页确认预留

首次演示使用测试单 `BR-WEB-001`。它沿用原单的配方，同样缺 40 盒巧克力，使用独立的 `BR-WH-B-TEST` 库存。运行 `./demo.sh` 和 `./web.sh` 后，在装有 Python 3 和 Docker Compose 的本机执行以下命令。

```sh
./tests/web-order.sh init
./dispatch-session.py BR-WEB-001
```

打开终端打印的一次性链接，即可进入该订单的方案比较页。此操作员会话仅监听本机回环地址（默认端口 52874），只允许操作指定订单，按 Ctrl+C 结束。只读网关可继续查看已保存的凭据。

1. 选择 **40 boxes · timely**，点击 **Calculate live quote**。核对方案编号、当前可调量、拟预留量、运费和最晚发车时间。切换场景只会更新方案比较。
2. 如需验证库存变化，在**确认前**另开终端运行 `./tests/web-order.sh hold`。点击 **Confirm reservation** 后，页面提示库存已变化，当前可调 39 盒。点击 **Recalculate quote** 可看到等待建议。执行 `./tests/web-order.sh release` 归还测试占用的 1 盒，再次试算。
3. 当前可调 40 盒时，点击 **Confirm reservation**，再点击 **View receipt**。服务端按配置的演示时间（上海时间 14:10）重新核对库存和截单时间，预计 15:10 到货，运费 80 元。确认期间双击只提交一次。即使成功回执丢失，重试同一方案仍返回原凭据。
4. 发货前运行 `./tests/web-order.sh inspect` 核对预留结果：在库 60 盒、已预留 60 盒、可调 0 盒、凭据 1 条。重新打开已确认订单即可查看原凭据，初始化会保留已有预留。

### 在执行记录中发货和签收

在同一个操作员会话中，打开 **Execution log → View receipt**，选择订单 `BR-WEB-001` 对应的凭据。编号由数据库分配，本机演示使用 **#7**。

| 凭据上的操作 | 仓库库存变化 | 订单与告警 |
|---|---|---|
| **Ship 40 boxes**（发货） | 测试 B 仓在库 60 → 20 盒，已预留 60 → 20 盒 | 状态为已发货。A 仓仍缺 40 盒，SCO 告警保持开放。 |
| **Sign for 40 boxes**（签收） | A 仓在库 60 → 100 盒 | 状态为已签收，100 篮均可备齐，原 SCO 告警关闭。 |

首次签收时，若 A 仓该物料尚无原生库存记录，系统以导入快照中的 60 盒作为期初数量建账。后续签收累加到已有库存。只有本单已签收的数量计入本单缺口，原始快照保留供比较。

发货和签收均绑定订单及凭据编号。即使两个标签页重复提交同一操作，也会返回相同的过账结果和 UTC 时间。凭据显示两仓库存变动和原生告警状态。若签收后 KPI 刷新中断，重新打开凭据并点击 **Refresh shortage alert** 可重试。

### 在执行记录中装配礼篮并发运订单

在订单的操作员会话中打开已签收的凭据，进入 **Basket assembly and order dispatch** 面板。点击 **Assemble 100 baskets**，核对扣料数量，再点击 **Dispatch order**。结束操作员会话后，可从只读执行记录查看同一笔过账。

| 步骤 | BR-WEB-001、凭据 #7 的结果 |
|---|---|
| 装配 | 每篮使用 1 盒巧克力和 2 盒茶叶。A 仓从 100 盒巧克力中扣除 100 盒，从 220 盒茶叶中扣除 200 盒，分别结余 0 盒和 20 盒。 |
| 发运 | 按上海演示时钟，15:10 开始装配，15:40 完成，按配置于 15:45 发运，比 16:00 截单早 15 分钟。SCO 生成发运单 `BR-OUT-7`，一条明细共 100 篮，销售订单更新为已发运。 |

若茶叶尚无库存记录，演示使用订单快照中的期初量建账。装配逐项核对当前可用库存，任一物料不足会回滚整批扣料。发运时，服务端按 `data/dispatch.json` 的 `webDispatchMinute` 重新核对装配完成时间、承运商截单和订单交付时限，允许在截单时刻发运。重复操作返回原过账结果，刷新后仍可查看。上述业务时间为演示时钟，凭据另存 UTC 过账时间。

在 **SC** 命名空间可查询本单发运数量：

```sql
SELECT salesShipmentId, productId, quantityShipped
FROM SC_Data.SalesShipmentLine WHERE salesOrderId = 'BR-WEB-001';
```

## 源文件

| 文件 | 用途 |
|---|---|
| [data/order.json](data/order.json) | 首张合成订单，含礼篮配方和可用库存 |
| [src/Import.cls](src/Import.cls) | 校验并导入原生销售订单和明细，在事务中保存快照，计算物料缺口 |
| [src/Component.cls](src/Component.cls) | 保存每张订单的仓库库存和配方快照 |
| [src/ShortageCube.cls](src/ShortageCube.cls) | 按订单分析缺料情况的 Cube |
| [data/kpi.json](data/kpi.json) | 启用告警创建的 SCO 业务指标定义 |

Web Gateway 配置取自 InterSystems Community 安装示例，项目内附原始许可证。[许可证](gateway/LICENSE) · [上游安装示例](https://github.com/intersystems-community/sco-community-setup-example)
