# Basket Rescue

English · [简体中文](README.zh-CN.md)

**TL;DR** · Pick the earliest shippable CrunchCo lot and see which orders shelf life puts at risk. Basket Rescue uses native SCO inventory to explain skipped lots. A linked demo order turns a 40-unit shortfall into a transfer, first-expiring-first-out assembly and a traceable sales shipment.

## Start the complete demo

From the extracted source directory, run the commands below with Docker Compose and a POSIX shell. The first run pulls the SCO CE 2026.1-1.7.3 and Web Gateway images. Python 3.9+ is used for the local operator session. Keep Docker running during the walkthrough.

```sh
./start.sh
./dispatch-session.py BR-LOT-001
```

Open the [local warehouse console](http://127.0.0.1:52873/basket-rescue/) to start with the official lot finder. The one-time URL printed by the second command opens the linked order with permission to post its movements. Re-running startup preserves posted actions and reloads the sample data idempotently. A new Compose project with fresh named volumes gives a new walkthrough.

| Try it | What to look for |
|---|---|
| [CrunchCo lot finder](http://127.0.0.1:52873/basket-rescue/) | On the official December 11 inventory snapshot, gingerbread cookies (PART004) skip the lot expiring exactly 21 days later. The next eligible lot holds 93 units and expires January 4, 2027. |
| [Shared-stock replay](http://127.0.0.1:52873/basket-rescue/#/risks/allocation) | Across four synthetic orders and three recipes, a delayed supplier drops waiting from three on-time orders to one. Four transferable units rescue a second order for CNY 48. Expand each order to inspect the allocation. |
| [Risk orders](http://127.0.0.1:52873/basket-rescue/#/risks) and [execution log](http://127.0.0.1:52873/basket-rescue/#/records) | In the separate 100-basket scenario, compare 25 boxes, 40 timely boxes and 40 late boxes. Use the operator session to verify and reserve stock, receive, assemble and dispatch. |

[Watch the original 100-basket walkthrough · 3 min 18 sec](https://github.com/boanerges1227/Basket-Rescue/releases) · [Current lot finder](docs/media/shelf-home.png) · [Shared allocation screenshot](docs/media/shared-stock.png) · [Order comparison screenshot](docs/media/order-comparison.png) · [Posted receipt screenshot](docs/media/execution-receipt.png)

## Follow one order from lot selection to shipment

1. Open the local console. **Lot finder** opens on gingerbread. Choose from the 16 official product names, or select **Enter another item ID…**. With the packing date set to December 11, the 70 units expiring January 1 are skipped. The earliest eligible lot expires January 4 and has 93 units. The API response contains the catalog and the reason for each skipped lot.
2. Under the lookup result, inspect the opening balance for **BR-LOT-001**. The order uses one unit of gingerbread per basket. Of 713 units in nine copied CrunchCo lots, 320 have expired and 160 have at most 21 days left. This leaves 233 eligible units for a 273-basket order, a shortage of 40.
3. Select **Compare rescue plans**. To post the order, use the operator link printed by the command below. Calculate a live quote, confirm the timely 40-unit transfer, ship and sign for it, then assemble and dispatch. The receipt shows the incoming lot, expiry and quantities consumed from each lot in expiry order.

```sh
./dispatch-session.py BR-LOT-001
```

The order, second warehouse and transfer are synthetic. The receiving warehouse uses isolated copies of the official lots. The independent lot finder continues to show the original warehouse stock after dispatch. [Shelf-life walkthrough](https://github.com/boanerges1227/Basket-Rescue/releases) · [Lot finder](docs/media/shelf-home.png) · [Assembly lot trace](docs/media/shelf-picks.png)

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

## Local release and installation

Build and install the IPM package from this checkout in a separate Compose project, or pass a prebuilt archive downloaded from [GitHub Releases](https://github.com/boanerges1227/Basket-Rescue/releases). By default its gateway uses port 52903. The installation guide includes separate native and x86-64 commands.

```sh
./install-ipm.sh
```

[IPM installation guide](docs/ipm.md) · [Local acceptance results](docs/acceptance.md) · [Open Exchange listing draft](docs/open-exchange.md) · [MIT license](LICENSE)

### Bonus Table

| Candidate item | Local evidence |
|---|---|
| Custom dataset | Four orders share three recipes across two warehouses. [Inputs and field mapping](docs/data-map.md) |
| Docker | Start SCO, import the samples, create the issue and serve the console. [Startup script](start.sh) |
| IPM | Install the packaged application in an independent SCO database. [IPM package](https://github.com/boanerges1227/Basket-Rescue/releases) |
| Video | Follow the shelf-life decision, 40-unit rescue and recorded lot consumption in the browser. [Shelf-life rescue demo](https://github.com/boanerges1227/Basket-Rescue/releases) |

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

The gateway configuration comes from the InterSystems Community setup example. Its license is included in [gateway/LICENSE](gateway/LICENSE). [Upstream setup](https://github.com/intersystems-community/sco-community-setup-example)
