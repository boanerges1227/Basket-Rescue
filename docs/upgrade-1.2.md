# In-place source upgrade from Basket Rescue 1.1.0

On 3 December 2026 the 1.2.0 source candidate reopened the existing 1.1.0 warehouse database and preserved its completed 273-basket shipment. The upgrade used Compose project `br1203baseline`, the existing `br1203baseline_sco-data` volume and gateway port 52931. SCO Community 2026.1-1.7.3 ran as a Linux ARM64 container on Apple Silicon. The baseline source was commit `00c9b635ebc351301aeec90b1748b1bdc3b9c479`. This run used the candidate working tree before the release commit.

## Procedure

1. Start 1.1.0 and complete the BR-LOT-001 transfer, receipt, assembly and dispatch. Before switching sources, read the native shipment lines, reservation receipt, issue states and current inventory. In this run the original reservation was #3, its plan was #6 and its shipment was BR-OUT-3.
2. From the candidate source directory, point Compose at the same project and port. Run the public startup command. Compose recreates the containers with the candidate source mounts and reuses the durable volume.

   ```sh
   export COMPOSE_PROJECT_NAME=br1203baseline
   export BASKET_RESCUE_WEB_PORT=52931
   ./start.sh
   ```

3. Compare the stored receipt and stock to the original snapshot. Repeat `./start.sh`, replay the dispatch using the existing reservation, and repeat `./start.sh` again. The actual review run used three candidate startups. Each reached `BR_WEB_OK`.
4. Run the two native analytics checks on the upgraded instance.

   ```sh
   ./tests/supplier.sh
   ./tests/warehouse.sh
   ```

## Native records after migration

| Evidence | 1.1.0 before upgrade | After upgrade and repeated startup |
| --- | --- | --- |
| Reservation and quote | #3, plan #6, dispatched | Same IDs, stage, timestamps and full receipt JSON |
| Transfer and assembly | 40 Each transferred, 273 baskets assembled, 480 Each remaining | Same quantities and five FEFO picks of 93, 50, 60, 30 and 40 |
| Sales shipment | One BR-OUT-3-1 line on BR-OUT-3 with 273 BR-SHELF-GIFT | Same native line and quantities. Replaying dispatch returned `replayed`, BR-OUT-3, 273 |
| Order issues | One closed BR-LOT-001 issue and one open BR-DEMO-001 issue | Same two issue states and counts. The original closed issue kept its UID |
| All inventory at migration | 132 native rows | Same 132 rows and digest |
| Official inventory subset | 120 native rows in LOC-WARE-001 | Same 120 rows and digest. Expired, short-life and long-life counts remained 8, 54 and 58 |

Stock comparisons used all existing SCO inventory rows sorted by `uid`. The digest includes each native UID, location, product, stock quantity, reserved quantity, both units of measure, expiration timestamp and lot number. The full SHA-256 was `c27e829ebcd32b1461d556f3920c5a274258fbbfd807b3a4cc05e42e31b7384e`. The official warehouse subset was `69c15f3962f92be515e9d3145b45773722ccf6ac1dbae3fe87c39fb012c2dd12`. All four observations matched, including the final one after dispatch replay.

The candidate populated 1,510 purchase orders, 2,974 purchase lines, 1,777 supply shipments and 2,786 shipment lines in their native SCO tables. A subsequent startup maintained those counts and the 1,510 order facts. The two shortage issues and the single open replay humidity issue kept the same three native issue IDs across the final restart. The supplier Business KPI returned 79.40015785319652723 and the short-life KPI returned 54.

## Browser check

Chrome on the upgraded gateway followed Warehouse → Review suppliers and purchase orders → SUP-0003 → `0ba8e611-4ec7-4e35-a8b9-4e1d31057054`. It showed the 9 December purchase requirement, 420 Each outstanding on PART015 and a shipment with an ETA and no actual delivery. Returning to the supplier and selecting **Late, complete** displayed 23 orders. The same interactions passed at 1440 × 900 and 390 × 900. Wide tables on the smaller viewport scroll within their labeled regions.
