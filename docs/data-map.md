# Data and decision trace

## Official warehouse inventory

The contest supplies a single-warehouse CrunchCo snapshot dated December 11, 2026. The lot finder reads native SCO product inventory. Give it an item and a date to find the earliest lot whose expiration date is **strictly later than the date plus 21 calendar days**. A query for another date moves the shelf-life threshold against the same snapshot. It does not reconstruct future inventory movements. [Official contest dataset](https://github.com/isc-chlangle/sc-developer-contest-setup)

## Linked shelf-life order

`BR-LOT-001` fixes the packing date at December 11. Each of the 273 synthetic holiday baskets needs one unit of the official gingerbread product, PART004. The importer copies its nine pinned inventory rows into a separate SCO warehouse (`BR-LOT-WH-A`) under SKU `BR-LOT-PART004`, retaining the official source lot identifiers and expiry timestamps. The synthetic B warehouse supplies one dated, 40-unit lot. The official regional warehouse remains independently queryable.

| Step | Quantity and trace |
|---|---|
| Open | 713 units on hand include 320 expired units and 160 inside the shipping horizon. Earliest-expiry eligible quantities are 93 + 50 + 60 + 30 = 233. The order needs 273 and raises a 40-unit shortage. |
| Confirm and receive | The donor lot and the receiving warehouse are checked on the fixed packing date. A signed 40-unit transfer provides 273 eligible units. |
| Assemble | Work through eligible lots by full expiry timestamp and stable lot identifier. Posting saves each lot, quantity and ending balance alongside the transfer receipt. The 480 excluded units stay in stock after assembly. |
| Dispatch | Follow the shipment identifier on the same receipt to the native SCO sales shipment line for 273 baskets. |

The first 100-basket example below has its own recipe, stock and December 18 clock.

## Synthetic transfer and assembly

These fixtures model a second warehouse and a whole-order delivery commitment. The scenario clock starts December 18, 2026 at 14:00 in Shanghai. Operational posting timestamps are recorded separately in UTC.

| Input or action | SCO or application record | How to verify |
|---|---|---|
| Order ID and basket count | `SC_Data.SalesOrder.uid`; `SC_Data.SalesOrderLine.salesOrderId`, `productId`, `quantity` | The sample line requests 100 baskets of `BR-HOLIDAY`. |
| Per-basket recipe and local opening stock | `BasketRescue.Component`, unique order and SKU | Each basket uses one chocolate box and two tea boxes. Available at import is 60 and 220. Exact reimports preserve those values. |
| Positive component shortage | `BasketRescue.ShortageCube` → SCO business KPI `BasketRescueShortOrders` → `SC_Data.Issue` | One open issue for the order at import. It closes after the 40 boxes are signed for and the KPI refreshes. |
| Source stock and outstanding reservations | `SC_Data.ProductInventory.quantity`, `quantityReserved` | A live quote subtracts reserved stock. A conditional update reserves only the shortfall on confirmation. |
| Dispatch clock, carrier cutoff, last mile, route and ETA | `data/dispatch.json`; `BasketRescue.TransferPlan` | 14:30 latest departure, 15:30 latest assembly start and 16:00 carrier cutoff for the timely route. |
| Confirm, ship, receive, assemble | `BasketRescue.Reservation`, `SC_Data.ProductInventory`, `BasketRescue.Component.Consumed` | Follow one receipt ID across postings. Remaining stock and native issue status are visible in the execution log. |
| Outbound handoff | `SC_Data.SalesShipment`, `SC_Data.SalesShipmentLine`, `SC_Data.SalesOrder.orderStatus` | Join the shipment line to the sales order by `salesOrderId`. A retry returns the same shipment ID. |

### Reconcile one input row

The first component in `data/order.json` specifies `BR-CHOCOLATE`, one box per basket, with 60 boxes available. The sales line and stored recipe provide both operands for the missing 40 boxes. This query also works after dispatch because opening quantities are retained.

```sql
SELECT l.salesOrderId, c.SKU, l.quantity, c.PerBasket, c.Available,
       l.quantity * c.PerBasket - c.Available AS missing_at_import
FROM SC_Data.SalesOrderLine l JOIN BasketRescue.Component c ON c.OrderKey = l.salesOrderId
WHERE l.salesOrderId = 'BR-DEMO-001' AND c.SKU = 'BR-CHOCOLATE';
```

## Building the example data

The hand-authored recipe starts with the round 100-basket commitment. Subtract 40 chocolate boxes for the late delivery and add 20 spare tea boxes to the required 200. At B, reserve 20 boxes for existing orders; on-hand values of 45 and 60 leave 25 or 40 movable. Hold freight at CNY 80 and vary transfer duration from 60 to 100 minutes to isolate the cutoff effect. `data/order.json` and `data/dispatch.json` encode those choices.

`data/allocation.json` supplies a separate shared pool, multiple basket recipes and a versioned supplier ETA event. Both strategies start with the same opening balance. Preview leaves the ledger alone. Replay records the input and decision so reviewers can inspect the before/after whole-order counts, component allocations and the reason for each unfilled order.


## Warehouse shelf-life dashboard

The official CSV supplies the UID membership table `BasketRescue.OfficialLot`. Reimporting that file replaces membership in the inventory import transaction. The cube reads quantities and expiry from the matching `SC_Data.ProductInventory` rows. Synthetic copies have different UIDs even when they retain the original lot number. The snapshot is measured in Each. Rebuild facts after edits with `do ##class(BasketRescue.Install).RefreshWarehouse()` in SC.

Window membership depends on the date. An absent or invalid date goes into `invalid-date`; zero stock and fully reserved lots still contribute one lot to their date window. All official lots form the percentage denominator. Shippable units use the lot finder's first blocking reason and are zero for any rejected lot, including unit mismatch. The read-only business KPI counts the short-life window. It creates no order issue.

| Window on 2026-12-11 | Lots | Opening on hand (Each) | Opening shippable (Each) |
|---|---:|---:|---:|
| Before Dec 11 | 8 | 5,091 | 0 |
| Dec 11 through Jan 1 inclusive | 54 | 64,569 | 0 |
| Jan 2 onward | 58 | 53,123 | 53,123 |

The lot listing and shelf-life hierarchy expose PART004 at the January 1 boundary. Its 70 units are on hand and cannot ship. Its January 4 lot has 93 shippable units at import.
