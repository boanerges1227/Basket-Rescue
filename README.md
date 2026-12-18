# Basket Rescue

## ⭐ New in 1.8.0 · Can we fill 164 orders without a gingerbread delivery?

[Open the read-only demo](https://boanerges1227.github.io/Basket-Rescue/#/rescue?view=coverage) and select **Dec 16 · Two shortages**. With 74 packs of candy canes and one gingerbread unit received, 163 orders are ready. Either one more pack or one more gingerbread unit reaches 164 while keeping all 128 scheduled orders. Even if no gingerbread arrives, 75 packs suffice. Switch routes to see which order waits.

Check the nine overdue shipment lines first. The two-part view is read-only. Export a BR18 review file or a bilingual handover.

[▶ Watch Basket Rescue 1.8.0 on YouTube · 165 orders, two shortages, who waits? (1:36, English captions)](https://youtu.be/JcWhilyyotQ)

[Two-part walkthrough](https://github.com/boanerges1227/Basket-Rescue/blob/v1.8.0/docs/dual-coverage.md) · [Download v1.8.0](https://github.com/boanerges1227/Basket-Rescue/releases/tag/v1.8.0)

## December 11 · 104 → 108 orders, zero displaced

Two plans can fill **108 of 113 holiday orders** in the December 11 CrunchCo sample. Plan B uses stock on hand but drops **3** orders from the original schedule. Plan C adds **5 packs of candy canes**, keeps **all 104** scheduled orders and fills **4 more**.

> **[▶ Try the read-only demo](https://boanerges1227.github.io/Basket-Rescue/#/rescue?view=coverage)** · No login required. Enter **5** promised and **3** received. See **107** orders ready to pack now and **108** if the remaining **2** packs arrive.

- **Ask offline in English or Chinese.** Try “Which orders does plan B displace?” and open the affected orders.
- **Trace each order.** Compare which customers gain or lose an order, inspect lot picks and expiry exclusions, and export the evidence as JSON.
- **Follow up in InterSystems SCO.** In a local operator session, claim the issue, record partial receipts and hand it over for supervisor review.

**Basket Rescue 1.8.0** · English · [简体中文](README.zh-CN.md) · [Bonus Table](https://github.com/boanerges1227/Basket-Rescue#bonus-table) · [v1.8.0 package and checksums](https://github.com/boanerges1227/Basket-Rescue/releases/tag/v1.8.0) · [Decision desk and local checks](https://github.com/boanerges1227/Basket-Rescue/blob/v1.8.0/docs/decision-desk.md)

[Watch the demo on YouTube (3:17, English captions, v1.5.0 preview)](https://youtu.be/nSJodJRw3bY) · [Download MP4](https://github.com/boanerges1227/Basket-Rescue/releases/download/ipm-v1.5.0/holiday-rush-walkthrough-v1.5.0.mp4)

## Can we cover 108 orders without displacing any of the first 104?

Run `./start.sh` in a fresh project and open [Kit coverage](http://127.0.0.1:52873/basket-rescue/#/rescue?view=coverage) or select **Sales → Check whole-order coverage**. Keep the target at **108** and set **Max displaced** to **0**. The next four orders need 1 + 1 + 1 + 2 packs. Covering all 113 requires 16 extra packs.

Select **Inspect receipt plan** to see which orders have the stock they need. Only accepted receipts count toward current coverage. The [operator guide](https://github.com/boanerges1227/Basket-Rescue/blob/v1.8.0/docs/decision-desk.md#coverage) covers native SCO review and handover.

**Basket Rescue** traces a purchase ETA revision to the sales orders that need the delayed component. Open **Multi-order rescue** from the command center or forecast, set a freight limit or protect an order, then compare how both strategies allocate the same stock. Expand an order to see what it can use and which other orders compete for it. [Local acceptance](docs/acceptance-1.4.md)

In the seeded rehearsal BR14-A needs ten units and BR14-B and BR14-C need five each. Open an order-scoped session with `./dispatch-session.py BR14-B --actor Alex`, save a decision, and follow the selected order to its live quote. Reopening the decision shows the original alternatives alongside the shipment and customer receipts posted since then.

Use **中文 / English** in the header to switch languages. On first visit the workspace follows your browser preference. Switching keeps your current order, filters and edited drafts in place. The forecast CSV retains its English fields for import.

## Try Basket Rescue online

[Open the guest console](https://boanerges1227.github.io/Basket-Rescue/#/rescue) without a login. The public version uses a read-only SCO sample. Set the freight limit to 19, restore it to 20 and protect BR14-A. Compare the recommendation before and after. Order posting stays local.

[Explore the API](https://boanerges1227.github.io/Basket-Rescue/docs.html) · [Tableau workbook](https://boanerges1227.github.io/Basket-Rescue/BasketRescue.twbx) · [Review steps and data sources](https://github.com/boanerges1227/Basket-Rescue/blob/main/docs/contest-review.md)

## Try the command center

Run `./start.sh` and open the [local command center](http://127.0.0.1:52873/basket-rescue/#/command/BR-LOT-001). On the shelf-life order move arrival from 15:00 to 15:40. Thirty minutes of assembly changes the margin from 30 minutes early to 10 minutes late. The slider changes the scenario only. [Command center screenshot](docs/media/rescue-command.png)

Start `./dispatch-session.py BR-LOT-001 --actor Alex` for an order-scoped posting session. From **Order command center**, claim the order. Use **Open order** to reserve, ship, receive and assemble. After dispatch, return to the same order and record customer acceptance, a partial receipt or a discrepancy. Replacement shipments have their own native shipment lines. The optional local `--allow-writeoff` flag authorizes discrepancy write-offs for that session. [Acceptance and upgrade](docs/acceptance-1.3.md)

Open [Purchase risk forecast](http://127.0.0.1:52873/basket-rescue/#/forecast) to inspect a daily shortlist, open the actual receipts and download the predictions. In the seven-day holdout the baseline found 27 late orders and logistic regression found 28 across 32 follow-ups. The operational queue uses the baseline because the candidate missed the promotion criteria. [Model and evaluation](docs/forecast.md)

## Five-minute warehouse walkthrough

Run from the source directory with Docker Compose, a POSIX shell and Python 3.9+. The first start downloads the images and initializes SCO. Start the operator session in a terminal and keep it open for the final step.

```sh
./start.sh
./dispatch-session.py BR-LOT-001
```

| Step | What to do |
|---|---|
| 1. Open the warehouse | In the [warehouse overview](http://127.0.0.1:52873/basket-rescue/#/warehouse), check the open shortage count and the humidity Issue ID. The deterministic outdoor replay for Harrisburg shows 81% RH. |
| 2. Find a missing delivery | Open [supplier performance](http://127.0.0.1:52873/basket-rescue/#/suppliers). Of 1,267 purchase orders due by December 11, 1,006 arrived in full on time (79.40%), 229 arrived late and 32 remained outstanding. Select SUP-0003 and open an outstanding purchase order to see the missing SKU and shipment evidence. |
| 3. Inspect a lot | Open [PART004](http://127.0.0.1:52873/basket-rescue/#/lots/PART004). The January 1 lot holds 70 units with exactly 21 days left. Policy requires more than 21 days. The January 4 lot qualifies and holds 93 units. |
| 4. Dispatch the order | Open the one-time URL from the terminal. Quote and confirm the 40-unit transfer, ship it, sign for it, assemble and dispatch. The receipt lists the picked lots and a sales shipment for 273 baskets. Reopening the same receipt shows the posted shipment. |

The official inventory and purchasing data share the December 11, 2026 snapshot date. The transfer, sales order and replay weather readings are demo fixtures. Repeating startup preserves posted actions. [Warehouse overview](docs/media/warehouse-overview.png) · [Supplier results](docs/media/suppliers.png) · [Shipment receipt](docs/media/warehouse-shipment.png)

[Weather replay, live observations and duty history](docs/humidity.md) · [Multi-route allocation benchmark](docs/allocation-benchmark.md)

## Native SCO Analytics

In namespace **SC**, open **Analytics → User Portal → Basket Rescue → Warehouse**. The expiry pivot groups 120 official lots into 8 expired (6.67%), 54 within the 21-day window (45.00%) and 58 later (48.33%). Drill into a window and SKU or select **Show selected lots** for the lot IDs and quantities. The SCO Business KPI `BasketRescueShortLifeLots` returns 54. Use the independent lot finder for the picking decision. [Native drill-through](docs/media/warehouse-drill.png) · [Supplier metric](docs/supplier-performance.md) · [Upgrade verification](docs/upgrade-1.2.md) · [Acceptance evidence](docs/acceptance.md)

```sh
./tests/warehouse.sh
./tests/supplier.sh
# Use a disposable acceptance volume: this test changes replay thresholds, issues and duty history.
./tests/humidity.sh
./allocation.sh benchmark
```

## Follow one order from lot selection to shipment

1. Open the local console. **Lot finder** opens on gingerbread. Choose from the 16 official product names, or select **Enter another item ID…**. With the packing date set to December 11, the 70 units expiring January 1 are skipped. The earliest eligible lot expires January 4 and has 93 units. The API response contains the catalog and the reason for each skipped lot.
2. Under the lookup result, inspect the opening balance for **BR-LOT-001**. The order uses one unit of gingerbread per basket. Of 713 units in nine copied CrunchCo lots, 320 have expired and 160 have at most 21 days left. This leaves 233 eligible units for a 273-basket order, a shortage of 40.
3. Select **Compare rescue plans**. To post the order, use the operator link printed by the command below. Calculate a live quote, confirm the timely 40-unit transfer, ship and sign for it, then assemble and dispatch. The receipt shows the incoming lot, expiry and quantities consumed from each lot in expiry order.

```sh
./dispatch-session.py BR-LOT-001
```

The order, second warehouse and transfer are synthetic. The receiving warehouse uses isolated copies of the official lots. The independent lot finder continues to show the original warehouse stock after dispatch. [Lot finder](docs/media/shelf-home.png) · [Assembly lot trace](docs/media/assembly-picks.png)

## Data, replay and verification

The official lot finder uses 120 native SCO inventory rows for 16 item IDs. The two-warehouse rescue and shared-stock replay use hand-built fixtures with their own clocks and identities. [CrunchCo data provenance and API contract](docs/crunchco-lots.md) · [Synthetic data construction and field mapping](docs/data-map.md)

```sh
./allocation.sh preview
./allocation.sh replay
./tests/smoke.sh
./tests/web-actions.sh
python3 tests/web-lots.py
```

An optional read-only mobile browser check exercises the product selector, custom item entry, date change and legacy link. With Node, Playwright and Chrome available, run `node tests/browser-lots.cjs`.

The planner ranks by the latest feasible assembly start, higher priority and then order ID. An incomplete recipe leaves all components available for the next order. A repeated event returns the recorded decision. Reusing an event ID with changed inputs or skipping a scenario version is rejected. For alternative synthetic inputs, put the JSON under `data/` and pass its filename after `preview` or `replay`.

## Verify a local v1.8.0 IPM build

Use a new Compose project and an unused port. With a supplied build, retain its matching `dist/SHA256SUMS` and skip the build command. For a fresh source build without a supplied checksum, use `shasum -a 256 dist/basket-rescue-1.8.0.tgz` to record the digest in place of the check.

```sh
export COMPOSE_PROJECT_NAME=br18ipmqa
export BASKET_RESCUE_WEB_PORT=53075
python3 package-ipm.py
(cd dist && shasum -a 256 -c SHA256SUMS)
./install-ipm.sh ./dist/basket-rescue-1.8.0.tgz
python3 tests/ipm-sample.py
```

The sample test compares the installed web assets byte for byte and checks all eleven GET projections. Run it before posting any order actions. Keep the same project and port for operator sessions.

## Install the published IPM package

Use Docker Compose, curl and Python 3.10+ from the [v1.8.0 source directory](https://github.com/boanerges1227/Basket-Rescue/tree/v1.8.0). On a fresh Compose project, these commands start SCO on port 52903, load the package in namespace `SC` and seed the sample.

```sh
export COMPOSE_PROJECT_NAME=br18-ipm-release
export BASKET_RESCUE_WEB_PORT=52903
curl -fL https://github.com/boanerges1227/Basket-Rescue/releases/download/v1.8.0/basket-rescue-1.8.0.tgz -o basket-rescue-1.8.0.tgz
curl -fL https://github.com/boanerges1227/Basket-Rescue/releases/download/v1.8.0/SHA256SUMS -o SHA256SUMS
shasum -a 256 -c SHA256SUMS
./install-ipm.sh ./basket-rescue-1.8.0.tgz
python3 tests/ipm-sample.py
```

Look for `BR_IPM_DEMO_OK` and two `PASS` lines before posting any orders. In the [installed lot finder](http://127.0.0.1:52903/basket-rescue/#/lots/PART004), verify that the January 4 lot has 93 eligible units. To build the archive locally instead, run `./install-ipm.sh` without arguments.

[v1.8.0 installation guide](https://github.com/boanerges1227/Basket-Rescue/blob/v1.8.0/README.md#install-the-published-ipm-package) · [Local acceptance results](docs/acceptance.md) · [Open Exchange](https://openexchange.intersystems.com/package/Basket-Rescue) · [MIT license](https://github.com/boanerges1227/Basket-Rescue/blob/v1.8.0/LICENSE)

## Bonus Table

A plus sign marks a claim for organizer review under the [Holiday Rush rules](https://community.intersystems.com/post/technology-bonuses-intersystems-programming-contest-holiday-rush-supply-chain). Historical dataset, Python and Docker evidence below refers to v1.4.0. The IPM package and online replay use v1.8.0. The API explorer and Tableau workbook are served with the replay. The video shows the v1.5.0 preview. [Review every claim, choose the matching version and verify artifact checksums](https://github.com/boanerges1227/Basket-Rescue/blob/main/docs/contest-evidence.md).

| Bonus Title | Proof | Added |
|---|---|---|
| Build Your Own Dataset | [Custom purchase delay and order assignments](https://github.com/boanerges1227/Basket-Rescue/blob/v1.4.0/data/rescue-impact.json) · [SCO sample loader](https://github.com/boanerges1227/Basket-Rescue/blob/v1.4.0/src/RescueImpact.cls). In Multi-order rescue, compare how ten units cover BR14-A or BR14-B and BR14-C for the same CNY 20. Protect BR14-A and compare again. [Native verification](https://github.com/boanerges1227/Basket-Rescue/blob/main/docs/contest-evidence.md#december-17-verification). | + |
| Business Intelligence Visualization | [Tableau packaged workbook](https://boanerges1227.github.io/Basket-Rescue/BasketRescue.twbx) · [Review and acceptance](https://github.com/boanerges1227/Basket-Rescue/blob/main/docs/contest-review.md#tableau-supplier-review). Open in Tableau Reader on Mac. Compare supplier outcomes, then filter Follow up to SUP-0003 and outstanding: eight purchase orders to chase. Native Reader interaction verified on December 17. | + |
| Embedded Python | [BuildFacts in IRIS](https://github.com/boanerges1227/Basket-Rescue/blob/v1.4.0/src/SupplierImport.cls#L113) joins purchase orders, lines, shipments and receipts. After `./start.sh`, run [`./tests/supplier.sh`](https://github.com/boanerges1227/Basket-Rescue/blob/v1.4.0/tests/supplier.sh) or open Supplier performance. Expect 1,006 of 1,267 due orders on time and in full. | + |
| Docker Container Usage | Run [`./start.sh`](https://github.com/boanerges1227/Basket-Rescue/blob/v1.4.0/start.sh) with [Docker Compose](https://github.com/boanerges1227/Basket-Rescue/blob/v1.4.0/compose.yaml). Follow the [warehouse walkthrough](https://github.com/boanerges1227/Basket-Rescue#five-minute-warehouse-walkthrough) to see why 70 units of PART004 fail the shelf-life rule and the next 93 qualify. | + |
| IPM Package Deployment | [v1.8.0 archive](https://github.com/boanerges1227/Basket-Rescue/releases/download/v1.8.0/basket-rescue-1.8.0.tgz) · [SHA256SUMS](https://github.com/boanerges1227/Basket-Rescue/releases/download/v1.8.0/SHA256SUMS) · [Install and verify](https://github.com/boanerges1227/Basket-Rescue/blob/v1.8.0/README.md#install-the-published-ipm-package). Run `./install-ipm.sh ./basket-rescue-1.8.0.tgz`, then [`python3 tests/ipm-sample.py`](https://github.com/boanerges1227/Basket-Rescue/blob/v1.8.0/tests/ipm-sample.py). [Earlier v1.4.0 clean-install evidence](https://github.com/boanerges1227/Basket-Rescue/blob/v1.8.0/docs/ipm.md#install-the-contest-140-package). | + |
| Online Demo | [Kit coverage](https://boanerges1227.github.io/Basket-Rescue/#/rescue?view=coverage) · No login required. Set promised units to 5 and receipt units to 3. Verify 107 orders covered, 108 projected and 2 packs still needed. In the [multi-order replay](https://boanerges1227.github.io/Basket-Rescue/#/rescue), change the freight limit from 19 to 20, then protect BR14-A. [Try the picking and supplier tasks](https://github.com/boanerges1227/Basket-Rescue/blob/main/docs/contest-review.md#try-a-warehouse-decision). | + |
| Implement an InterSystems Community Idea | [DPI-I-767](https://ideas.intersystems.com/ideas/DPI-I-767) · [Open the interactive explorer](https://boanerges1227.github.io/Basket-Rescue/docs.html). Run the PART004 query before packing. The [OpenAPI generator](https://github.com/boanerges1227/Basket-Rescue/blob/main/src/ApiDocs.cls) reads the installed IRIS dispatch routes. [Route-change regression test](tests/ApiDocsTest.cls) covers new and removed routes and required path parameters. [Verify on SCO](https://github.com/boanerges1227/Basket-Rescue/blob/main/docs/contest-review.md#interactive-rest-documentation). | + |
| Find a Bug in Supply Chain Orchestrator | [#96 — Warehouse issue loses its country](https://github.com/intersystems-community/sco-bug-reports/issues/96) · [#97 — Shipment value calculation writes diagnostics to the output stream](https://github.com/intersystems-community/sco-bug-reports/issues/97). Both reports include standalone ObjectScript examples, expected results and observed output. Reproduced on ARM64 and x86-64 in SC. | + |
| Complete the Survey | Submitted the [SCO participant questionnaire](https://forms.cloud.microsoft/r/AGuRKF5Jpn) on December 17, 2026. Microsoft Forms confirmed submission. Organizers can match the response by the [Basket Rescue project URL](https://openexchange.intersystems.com/package/Basket-Rescue) in question 11. | + |
| First Article on Developer Community | [Which Supplier Gets the First Call? A Look at 1,510 Purchase Orders](https://community.intersystems.com/post/which-supplier-gets-first-call-look-1510-purchase-orders). Published on Developer Community. Uses SCO purchase orders and receipts to explain on-time, in-full measurement, split deliveries and a supplier follow-up queue, with Embedded Python, SQL and application screenshots. | + |
| Second Article on Developer Community | [Chinese translation of the supplier follow-up article](https://cn.community.intersystems.com/post/%E5%93%AA%E4%B8%AA%E4%BE%9B%E5%BA%94%E5%95%86%E5%85%88%E6%8E%A5%E5%88%B0%E7%94%B5%E8%AF%9D%EF%BC%9F%E6%9F%A5%E7%9C%8B1510%E4%BB%BD%E9%87%87%E8%B4%AD%E8%AE%A2%E5%8D%95). Chinese translation of the first article, covering SCO supplier performance, split deliveries and follow-up priorities. | + |
| Video | [v1.8.0 demo on YouTube (1:36, English captions)](https://youtu.be/JcWhilyyotQ) · [Compare routes at 0:22](https://youtu.be/JcWhilyyotQ?t=22) · [Check receipts at 0:52](https://youtu.be/JcWhilyyotQ?t=52). [Earlier v1.5.0 walkthrough on YouTube (3:17, English captions)](https://youtu.be/nSJodJRw3bY) · [Download MP4](https://github.com/boanerges1227/Basket-Rescue/releases/download/ipm-v1.5.0/holiday-rush-walkthrough-v1.5.0.mp4) · [v1.5.0 preview package](https://github.com/boanerges1227/Basket-Rescue/releases/tag/ipm-v1.5.0). Sam checks a delayed delivery and usable stock, compares three orders competing for ten units and follows the decision to a customer receipt. [Timestamped walkthrough](https://github.com/boanerges1227/Basket-Rescue/blob/main/docs/contest-evidence.md#video-navigation). | + |

## Run the first order

From this directory, run the following with Docker Desktop or Docker Engine and the Compose plugin.

```sh
./demo.sh
./tests/smoke.sh
```

To import another immutable order snapshot, put it in `data/` and run `./demo.sh filename.json` with a new order ID.

The Compose project has its own database volume. The gateway listens on loopback port 52873. To stop the two services and keep their data, run `docker compose stop`. Run `./demo.sh` again to resume.

## Follow the evidence

1. Open [the local Management Portal](http://127.0.0.1:52873/csp/sys/%25CSP.Portal.Home.zen?$NAMESPACE=SC) and select namespace **SC**. The official setup guide describes first sign-in for a fresh Community Edition instance. [SCO CE setup](https://community.intersystems.com/post/getting-started-supply-chain-orchestrator-community-edition)
2. Order `BR-DEMO-001` requests 100 holiday baskets at warehouse `BR-WH-A`. Each basket uses one chocolate box and two tea boxes. The frozen warehouse snapshot has 60 chocolate boxes and 220 tea boxes.
3. Expected component demand is 100 chocolate boxes and 200 tea boxes. The order has one shortage of 40 chocolate boxes. An order qualifies for the issue-enabled `BasketRescueShortOrders` KPI whenever any component has a positive shortage.
4. Replaying identical data preserves the existing order. The importer rejects a conflicting snapshot for the same order ID. Availability in this first demo means units free at the time of import. Use the shared-stock replay above to allocate across orders.

To inspect the native alert in the Management Portal, open SQL in namespace **SC** and run:

```sql
SELECT uid, status, severity, triggerType, triggerObjectId, impactedObjectId
FROM SC_Data.Issue
WHERE triggerObjectId = 'BasketRescueShortOrders'
  AND impactedObjectId = 'BR-DEMO-001'
```

## Compare waiting with a warehouse transfer

After importing the first order, run `./compare.sh`. It reads the persisted order and compares each route independently. The quantities at B, ETAs and freight quote are synthetic inputs in [data/dispatch.json](data/dispatch.json). The comparison only previews the alternatives.

For this scenario, dispatch planning starts at 14:00 Shanghai time. The 16:00 carrier cutoff and the 18:00 delivery promise with two hours of last-mile transit both require dispatch by 16:00. Assembly takes 30 minutes, so all materials must be available by 15:30 inclusive. The supplier's 40 chocolate boxes arrive at 17:00. Waiting therefore prepares 60 baskets in time, saves zero whole orders and costs CNY 0 extra. Sending a truck costs CNY 80.

| Stock free at B after reservations | Transfer arrival | Baskets ready in time | Whole orders on time | Recommendation |
|---|---|---:|---:|---|
| 25 boxes | 15:00 | 85 | 0 | Wait. Preserve B's stock and flag the missed commitment. |
| 40 boxes | 15:00 | 100 | 1 | Transfer 40. The truck must leave B by 14:30. |
| 40 boxes | 15:40 | 60 | 0 | Wait. Assembly would finish 10 minutes after cutoff. |

The JSON result reports minutes relative to the scenario start. A negative latest departure means the route would already have needed to leave. The recommendation prioritizes on-time **whole orders**, then lower incremental freight. An order recommended to wait can still be late.

## Confirm the on-time transfer

After running the first-order demo, use the local SCO instance to confirm a transfer. The source is the SCO inventory record `BR-WH-B-CHOCOLATE`. Initialization creates 60 on hand with 20 already reserved the first time.

```sh
./transfer.sh init
./transfer.sh quote
./transfer.sh confirm PLAN_ID 10
```

Replace `PLAN_ID` with the number returned by `quote`. The last argument is the simulated number of minutes since the scenario start at 14:00 Shanghai time. At minute 10 a 60-minute transfer arrives at 15:10, finishes assembly at 15:40 and meets the 16:00 carrier cutoff. A first confirmation at minute 30 is still on time. At minute 31 the quote expires for this departure.

Confirmation reloads the current scenario and SCO stock. A successful transaction reserves the 40 boxes at B and records a decision in `BasketRescue.Reservation`. Its receipt includes the order, route, freight, timing and dispatch reason. Retrying the same plan returns the existing receipt. On a change in inventory, the command returns `status=requote` and `reason=stock-changed`; run `quote` again for an updated recommendation. Continue in the execution log to post shipment and delivery.

In namespace **SC**, inspect the stock and decision with:

```sql
SELECT uid, quantity, quantityReserved, quantity - quantityReserved AS available
FROM SC_Data.ProductInventory WHERE uid = 'BR-WH-B-CHOCOLATE';

SELECT ID, PlanId, Quantity, ReservedBefore, ReservedAfter, ConfirmedMinute, Reason, Note
FROM BasketRescue.Reservation WHERE OrderKey = 'BR-DEMO-001';
```

## Open the dispatch console

With SCO running, install the console on the existing local gateway. Import an order to see its shortage. Orders confirmed by CLI or in an operator session also have a receipt.

```sh
./web.sh
```

1. Open [Risk orders](http://127.0.0.1:52873/basket-rescue/#/risks). Select **Compare plans** on the alert for `BR-DEMO-001`. The alert shows the original 40-box shortage at A. The source warehouse panel shows B's current SCO inventory.
2. On [the order comparison](http://127.0.0.1:52873/basket-rescue/#/orders/BR-DEMO-001), switch between the three scenarios. The timely 40-box transfer prepares 100 baskets against 60 when waiting. Its 15:00 arrival assumes departure at the 14:00 planning start.
3. Select **View receipt** for the confirmed reservation, or open it from the [Execution log](http://127.0.0.1:52873/basket-rescue/#/records). With confirmation at 14:10, the receipt shows an expected arrival of 15:10, CNY 80 freight and B’s reserved stock rising from 20 to 60 boxes. The receipt ID is assigned by the database.

The gateway reads SCO data. **Refresh** reloads it. The alert stays open during reservation and transit. Signing for the missing stock triggers a new KPI evaluation.

### Confirm from the comparison page

For a fresh browser walkthrough, use the test order `BR-WEB-001`. Its recipe and 40-box shortage match the first order. Its stock is held at `BR-WH-B-TEST`. After running `./demo.sh` and `./web.sh`, use Python 3 and Docker Compose on the same workstation:

```sh
./tests/web-order.sh init
./dispatch-session.py BR-WEB-001
```

Open the one-use link printed in the terminal. It goes directly to this order's comparison page. The session listens on loopback (default port 52874), authorizes this order only, and ends with Ctrl+C. The read-only gateway continues to serve saved receipts.

1. Choose **40 boxes · timely**, then **Calculate live quote**. Check the plan ID, live availability, quantity, freight and latest departure. Scenario buttons alone only change the comparison.
2. To exercise the stale-stock branch **before confirming**, run `./tests/web-order.sh hold` in another terminal. **Confirm reservation** now reports that inventory changed and 39 boxes are available. Click **Recalculate quote** to see the wait recommendation. Run `./tests/web-order.sh release` to return the single test box and recalculate again.
3. With 40 available, click **Confirm reservation** and then **View receipt**. The server rechecks stock and the cutoff at the configured demo time (14:10 Shanghai). Expected arrival is 15:10 and freight is CNY 80. A double click is suppressed while pending. If the response is lost, retrying the same plan returns the saved receipt.
4. Run `./tests/web-order.sh inspect` before shipment to check the reservation: 60 on hand, 60 reserved, 0 available and one receipt. Reopening a confirmed order displays its receipt. Initialization preserves existing reservations.

### Ship and sign for delivery

In the same operator session, open **Execution log → View receipt** for `BR-WEB-001`. Use the receipt assigned by your database. The existing local walkthrough uses **#7**.

| Action on the receipt | Inventory posting | Order and alert |
|---|---|---|
| **Ship 40 boxes** | B test warehouse on hand 60 → 20 and reserved 60 → 20 | Shipped. A is still short 40 boxes and the SCO alert stays open. |
| **Sign for 40 boxes** | A warehouse on hand 60 → 100 | Received. All 100 baskets are covered and the original SCO alert closes. |

The first delivery initializes A's single stock record from the 60-box opening snapshot if the warehouse and SKU have no native stock record yet. Subsequent deliveries increment the existing stock. Only units signed for this order count toward its shortage. The original import remains available for comparison.

Both actions use the order and receipt IDs. Posting an action twice, even from separate open tabs, returns the recorded result with the same UTC timestamp. The receipt shows both warehouse postings and the native issue status. If the KPI refresh is interrupted after signing, reopen the receipt and select **Refresh shortage alert** to retry.

### Assemble baskets and dispatch the sales order

Open the signed receipt in the order's operator session. On the **Basket assembly and order dispatch** panel, select **Assemble 100 baskets**, review the material postings, then select **Dispatch order**. The read-only execution log shows the same posted evidence after the session ends.

| Step | Result for BR-WEB-001, receipt #7 |
|---|---|
| Assemble | Each basket takes one chocolate box and two tea boxes. A uses 100 of 100 chocolate boxes and 200 of 220 tea boxes. It has 0 and 20 left, respectively. |
| Dispatch | On the Shanghai scenario clock, assembly runs from 15:10 to 15:40. The configured handoff is 15:45, 15 minutes before the 16:00 carrier cutoff. SCO records shipment `BR-OUT-7` with one 100-basket line and marks the sales order shipped. |

The demo initializes a missing tea bin from the order's opening snapshot. Assembly checks current unreserved inventory for every ingredient and rolls back the entire batch if any ingredient is short. Dispatch rechecks readiness, carrier cutoff and delivery promise against the server's `webDispatchMinute` in `data/dispatch.json`. The cutoff is inclusive. Repeating either action returns the original posting, including after a page reload. All times in this example use the demo clock; the receipt separately stores UTC posting timestamps.

To verify the outbound quantity in the **SC** namespace:

```sql
SELECT salesShipmentId, productId, quantityShipped
FROM SC_Data.SalesShipmentLine WHERE salesOrderId = 'BR-WEB-001';
```

## Source

| File | Purpose |
|---|---|
| [data/order.json](data/order.json) | Synthetic first-order fixture, including the component recipe and available stock |
| [src/Import.cls](src/Import.cls) | Native sales order and line import, validation, transactional snapshot and shortage calculation |
| [src/Component.cls](src/Component.cls) | Per-order warehouse and recipe snapshot |
| [src/ShortageCube.cls](src/ShortageCube.cls) | Order-level analytics cube |
| [data/kpi.json](data/kpi.json) | SCO KPI definition with issue creation enabled |

The gateway configuration comes from the InterSystems Community setup example. Its license is included in [gateway/LICENSE](https://github.com/boanerges1227/Basket-Rescue/blob/v1.8.0/gateway/LICENSE). [Upstream setup](https://github.com/intersystems-community/sco-community-setup-example)
