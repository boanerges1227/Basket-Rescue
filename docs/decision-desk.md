# Basket Rescue 1.6.0 · Decision desk / 决策台

## Local setup / 本地运行

Use Python 3.10+ and Docker Compose with the SCO and Web Gateway images described in the main README. Choose a unique project and unused loopback port. Keep the same variables for every command in this shell.

使用 Python 3.10 以上版本和主文档指定的 Docker Compose 镜像。每个演练库使用独立项目名和本机端口，同一环境后续命令保持这两项设置不变。

```sh
export COMPOSE_PROJECT_NAME=br16qa1217
export BASKET_RESCUE_WEB_PORT=52966
./start.sh
```

[Decision desk / 本地决策台](http://127.0.0.1:52966/basket-rescue/#/rescue?budget=20)

| View | English | 中文 |
|---|---|---|
| 01 | Compare A with B+C, reverse the direction, export JSON. Try CNY 19, then CNY 20 with A protected. | 比较 A 与 B、C，反转方向并导出凭据。把运费降至 19 元，再改回 20 元并必保 A。 |
| 02 | Select orders and enter minutes from 06:00 UTC. The isolated single-part scenario starts empty, with transfers disabled. | 勾选目标单，按 06:00 UTC 起算的分钟数输入条件。独立单组件试算从零库存开始，关闭调拨。 |
| 03 | Record a promise for 10, receive 6, then advance to minute 61. Check the outstanding 4 and owner. | 先承诺 10 件，再登记实收 6 件，推进到第 61 分钟，查看剩余 4 件和跟进人。 |
| 04 | Audit requested ship dates, line quantities and shipment IDs on the pinned December 11 dataset. | 按 12 月 11 日官方快照核对要求发运日、行数量和发运 ID。发运与客户签收分开统计。 |
| 05 | Compare outdoor alert only with a confirmed simulated hold. Review moves, remaining capacity constraints and store contacts. | 比较仅室外告警与复检隔离两种情形，检查移库、未移和门店跟进清单。 |
| 06 | Adjust simulated freight, capacities, minimums and arrival times. Compare expedite, transfer and split purchases. | 调整模拟报价的运费、容量、起订量和交期，比较加急、调拨与拆单采购。 |
| 07 | Capture the current baseline, print five actions or export a shift. Import the previous JSON for comparison after a reload. | 留存本班基线，打印五项待办或导出交接单。刷新后可导入上一班 JSON 对比。 |
| 08 | Ask about the decision in English or Chinese. The offline nearest-neighbor classifier selects a read-only rule. Use the direct questions if the model is unavailable. | 中英文问题由离线最近邻分类器匹配只读规则。模型不可用时可直接点击证据问题。 |

## Scope / 数据边界

The public console keeps simulated supplier entries in memory. For a persistent journal, run the following from the source checkout and open its single-use local link. The journal uses the operator session and a local SQLite file per gateway port. A manual supplier receipt never posts to SCO. Use the existing order workflow for warehouse movements and signed delivery.

访客演练只在页面保留答复。需要跨刷新保存时，在源码目录执行下方命令并打开一次性本机链接，再进入决策台。操作员日志按网关端口保存在本地 SQLite 文件中。采购答复和演练收货不会改动 SCO 库存。实际发运与签收仍通过原有订单流程执行。

```sh
./dispatch-session.py BR14-B --actor Alex
```

The IPM archive contains the gateway and sample data. The operator bridge runs separately from this checkout. Sales data is rebuilt by sales.py and protected by data/crunchco/sales-sources.json. Official sales and synthetic BR14 allocations have no inferred link.

IPM 包安装网关资源和演练数据，操作员服务由源码目录独立启动。销售对账由 sales.py 生成并按清单核验来源。官方销售与 BR14 演练分配互相独立。

## Checks / 本地检查

```sh
python3 sales.py
python3 tests/sales-check.py
python3 tests/desk-journal.py
node --test tests/desk.cjs tests/desk-ai.cjs
python3 package-ipm.py
```

With Chrome, Playwright and an initialized source environment / 已启动源码环境且可使用 Chrome 和 Playwright 时执行

```sh
node tests/browser-desk.cjs "http://127.0.0.1:$BASKET_RESCUE_WEB_PORT/basket-rescue/"
node tests/browser-journal.cjs
```

The journal test records a simulated promise in the local test journal. Run it only in an isolated test environment.

日志测试会新增一条模拟承诺，仅在独立验收环境运行。
