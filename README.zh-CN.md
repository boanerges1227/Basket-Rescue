# Basket Rescue｜节日礼篮交付调度台

[English](README.md) · 简体中文

**TL;DR** · 在 CrunchCo 库存中查找最早到期的可发批次，并追查保质期会影响哪张订单。Basket Rescue 读取 SCO 原生库存，列出各批次的排除原因。一张关联演示订单从缺 40 件开始，经过调拨、先到期先出装配，最终生成可追溯的销售发运单。

## 启动完整演示

在解压后的源码目录中，使用 Docker Compose 和 POSIX Shell 运行以下命令。首次运行会拉取 SCO CE 2026.1-1.7.3 与 Web Gateway 镜像。操作员会话使用 Python 3.9 或以上版本。演示期间保持 Docker 运行。

```sh
./start.sh
./dispatch-session.py BR-LOT-001
```

打开[本地仓库调度台](http://127.0.0.1:52873/basket-rescue/)可先按名称查询官方批次。第二条命令打印的一次性链接直接打开关联订单，可执行库存过账。重复启动会保留已过账操作，重新载入相同样例。若需从第一步重新操作，可用新的 Compose 项目和空白数据卷。

| 评审入口 | 可以验证什么 |
|---|---|
| [CrunchCo 批次查询](http://127.0.0.1:52873/basket-rescue/) | 在 12 月 11 日官方库存快照上，姜饼（PART004）会跳过刚好 21 天后到期的批次。下一可发批次有 93 件，2027 年 1 月 4 日到期。 |
| [共享库存重放](http://127.0.0.1:52873/basket-rescue/#/risks/allocation) | 4 张合成订单、3 种配方共享库存。供应商延迟后，等待可按时完成的订单从 3 单降为 1 单。跨仓调入 4 件可多保住 1 单，增量运费 48 元。展开各单可核对分配明细。 |
| [风险订单](http://127.0.0.1:52873/basket-rescue/#/risks)与[执行记录](http://127.0.0.1:52873/basket-rescue/#/records) | 在独立的百篮场景中比较及时调 25 盒、及时调 40 盒和延迟调 40 盒，再通过操作员会话完成库存复核、预留、签收、装配和发运。 |

[观看原百篮订单实录 · 3 分 18 秒](https://github.com/boanerges1227/Basket-Rescue/releases) · [当前批次首页](docs/media/shelf-home.png) · [共享库存截图](docs/media/shared-stock.png) · [订单方案截图](docs/media/order-comparison.png) · [发运凭据截图](docs/media/execution-receipt.png)

## 从选批次到发运同一张订单

1. 打开本地调度台，首页 **Lot finder** 默认显示姜饼。可按 16 种官方商品的名称选择，也可选择 **Enter another item ID…** 输入其他货号。装配日为 12 月 11 日时，1 月 1 日到期的 70 件被跳过；最早可用批次有 93 件，1 月 4 日到期。页面及 API 均可查看跳过原因。
2. 在查询结果下查看 **BR-LOT-001** 的期初库存。每篮用 1 件姜饼。9 个官方批次副本账面共有 713 件，其中 320 件已过期，160 件剩余保质期不足或等于 21 天。可装配 233 篮，距承诺的 273 篮差 40 件。
3. 点击 **Compare rescue plans** 比较方案。需要实际过账时，运行下方命令并打开打印的一次性链接。选择及时调入 40 件，依次试算、确认、发货、签收、装配、发运。在凭据中核对调入批次、到期时间和按先到期先出顺序扣除的数量。

```sh
./dispatch-session.py BR-LOT-001
```

订单、第二仓与调拨均为合成场景，收货仓使用官方批次的隔离副本。完成发运后，独立批次查询仍可查看原始仓库存。[新版操作实录](https://github.com/boanerges1227/Basket-Rescue/releases) · [批次首页](docs/media/shelf-home.png) · [装配批次凭据](docs/media/shelf-picks.png)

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

## 本地交付与安装

以下命令从当前源码构建 IPM 包并安装到独立的 Compose 项目，也可以传入从 [GitHub Releases](https://github.com/boanerges1227/Basket-Rescue/releases) 下载的预构建归档。默认网关端口为 52903。安装指南列出了本机原生架构和 x86-64 的独立验证命令。

```sh
./install-ipm.sh
```

[IPM 安装指南](docs/ipm.md) · [本地验收记录](docs/acceptance.md) · [Open Exchange 应用页草稿](docs/open-exchange.md) · [MIT 许可证](LICENSE)

### Bonus Table｜参赛加分项材料

| 候选项 | 本地证据 |
|---|---|
| 自建数据集 | 两仓、三种配方和四张订单共享组件。[输入与字段映射](docs/data-map.md) |
| Docker | 启动 SCO、导入样本、创建告警并提供浏览器调度台。[启动脚本](start.sh) |
| IPM | 在独立的 SCO 数据库中安装完整应用。[IPM 安装包](https://github.com/boanerges1227/Basket-Rescue/releases) |
| 视频 | 浏览器实录覆盖效期判断、调入 40 件和实际装配扣批次。[保质期救单实录](https://github.com/boanerges1227/Basket-Rescue/releases) |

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
