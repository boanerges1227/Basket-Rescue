# Basket Rescue 1.8.0 · Decision desk / 决策台

## Local setup / 本地运行

Use Python 3.10+ and Docker Compose with the SCO and Web Gateway images described in the main README. Choose a unique project and unused loopback port. Keep the same variables for every command in this shell.

使用 Python 3.10 以上版本和主文档指定的 Docker Compose 镜像。每个演练库使用独立项目名和本机端口，同一环境后续命令保持这两项设置不变。

```sh
export COMPOSE_PROJECT_NAME=br18source
export BASKET_RESCUE_WEB_PORT=53073
./start.sh
```

[Decision desk / 本地决策台](http://127.0.0.1:53073/basket-rescue/#/rescue?budget=20)

<a id="coverage"></a>

## Whole-order coverage / 整单齐套试算

[Open kit coverage / 打开试算](http://127.0.0.1:53073/basket-rescue/#/rescue?view=coverage)

Select December 11, **Requested ship date**, target 108 and zero displaced orders. From Sales or Handover, use **Check whole-order coverage**. Order details link each basket line to the recipe and lot picks. Expand the component section for expiry exclusions. **Committed ship date** selects 97 open orders, 95 shared with the requested-date group. Choose a target within the selected pool.

从销售对账或交班进入试算。选择 12 月 11 日、要求发运日、目标 108 单、最多改排 0 单。展开订单查看各行配方和拣货批次，展开组件核对效期。切到承诺发运日后有 97 张欠发订单，其中 95 张也在要求日名单内。切换后按当前订单池调整目标。

| Scenario / 情景 | Orders / 单 | Baskets / 篮 | New / 新增 | Displaced / 失去 |
|---|---:|---:|---:|---:|
| A · Ship date first / 发运日优先 | 104 | 125 | 0 | 0 |
| B · Lowest usage first / 用量少优先 | 108 | 127 | 7 | 3 |
| C · Preserve A, add 5 / 保留 A 并补 5 包 | 108 | 132 | 4 | 0 |
| Receipt plan · 16 extra / 模拟实收 16 包 | 113 | 139 | 9 | 0 |

1. In B, filter changes to CUST009 to see one order gained and one displaced. Protect a specific order in C. Reset to compare allowing 0, 1, 2 or 3 displacements. The minimum drops from 5 to 3, 1 and 0 packs. With A protected, the next four orders need 1 + 1 + 1 + 2. Four packs cover only 107 orders.
2. Promise five, accept three and ask **Partial receipt**. Two outstanding packs count only in the projection. Inspect the receipt plan, then change the receipt evidence to late or missing lot ID. Check the JSON export and the current input fingerprint.
3. Wait until December 14 without earlier packing or movements. The 149 orders require 202 baskets. PART001 is short 63, and 93 units of PART004 age out. On December 16 shortages of 78 and 2 open the [two-part comparison](dual-coverage.md). An outdoor alert alone does not put lots on hold.

1. 选择 B，搜索 CUST009 可见同一门店有一张新增单和一张被挤掉的订单。可将指定订单设为 C 的必保单。重置后依次允许改排 0、1、2、3 单，最低补货量为 5、3、1、0 包。保护原单时，新增 4 单至少要 1 + 1 + 1 + 2 包，只补 4 包只能齐套 107 单。
2. 输入承诺 5、实收 3，点「部分实收」并查看实收名单。剩余 2 包只在预计列计入。切到次日到仓或批号待核实，比较结果。导出的 JSON 包含所有原始订单 ID、约束、库存和凭据指纹。
3. 假设期间不包装也不进出库。等到 12 月 14 日共有 149 单、202 篮，PART001 缺 63 包，PART004 有 93 件不再符合效期规则。16 日两种物料分别缺 78 和 2，可[对照双料路线](dual-coverage.md)。室外告警只触发巡检提示。

The source is fixed to December 11. Shipments through that date reduce demand. Only standard recipes and lots with more than 21 days remaining qualify. No external reservations, labor, delivery times or purchase-to-sales assignments are assumed. A is a simulated schedule. This calculation never posts stock or promises a customer delivery.

快照固定在 12 月 11 日，扣除截至当日的发运记录，仅采用标准配方和剩余效期严格超过 21 天的批次。未计表外预留、人力和配送时效，也没有假设采购行与门店存在确定的分配关系。A 是模拟排单。齐套不会触发库存过账或客户承诺。

### SCO review and handover / SCO 复核与交班

Launch each session in its own terminal using the same project and port as the gateway. Use the single-use URLs privately in separate browser contexts. The administrator of this local training host grants the operator or supervisor role by launching the command. No public site has these controls.

在不同终端设置与网关一致的项目名和端口，然后分别执行以下命令。用独立的浏览器会话打开各自的一次性链接。权限由本机演练环境的启动者授予。访客站不提供这些操作。

```sh
./dispatch-session.py --coverage-review --actor Alex --port 0
./dispatch-session.py --coverage-review --actor Bee --port 0
./dispatch-session.py --coverage-review --actor Lead --supervisor --port 0
```

Confirm creation in the default plan, then claim it as Alex. Enter three units with reference R1, lot NEW-1, expiry 2027-02-01. Hand over to Bee. Record two more with R2 and NEW-2, then refresh as Lead and approve. Each submission checks the current revision, ownership, snapshot and evidence. The rehearsal creates one native SCO Issue. A completed review is separate from shipping or proof of delivery.

在默认试算中确认建单，Alex 认领后登记合格实收 3 包，凭据 R1、批次 NEW-1、到期日 2027-02-01。交给 Bee，再以 R2、NEW-2、同一到期日登记 2 包。Lead 刷新队列并复核结案。每次操作都复核版本、归属、快照和依据。演练保存一条原生 SCO Issue，复核结案与发货、签收分开记录。

## Existing training views / 原有演练入口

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
python3 tests/coverage-oracle.py
node --test tests/desk.cjs tests/desk-ai.cjs tests/coverage.cjs tests/coverage-risk.cjs
python3 package-ipm.py
```

With Chrome, Playwright and an initialized source environment / 已启动源码环境且可使用 Chrome 和 Playwright 时执行

```sh
node tests/browser-desk.cjs "http://127.0.0.1:$BASKET_RESCUE_WEB_PORT/basket-rescue/"
node tests/browser-coverage.cjs "http://127.0.0.1:$BASKET_RESCUE_WEB_PORT/basket-rescue/"
node tests/browser-journal.cjs
sh tests/coverage-review.sh
node tests/browser-coverage-review.cjs
```

The review browser test creates native rehearsal issues. Only run it in a disposable SCO project. 复核浏览器测试会实际建立演练工单，仅在独立验收库运行。

The journal test records a simulated promise in the local test journal. Run it only in an isolated test environment.

日志测试会新增一条模拟承诺，仅在独立验收环境运行。
