# Supplier on-time delivery

The CrunchCo warehouse received 1,006 of 1,267 due purchase orders in full by their requested delivery date, for an on-time rate of **79.40%** on 11 December 2026. Another 229 orders were complete but late at the snapshot. The remaining 32 due orders had outstanding quantities. A further 243 purchase orders had future requested dates.

Open **Warehouse → Review suppliers and purchase orders**, choose a supplier and select a purchase order. The order list starts with outstanding orders. Use its status filter to review late, complete or future purchases. A purchase line shows its required quantity, actual receipts and remaining shortage. Each linked shipment shows its native UID, shipment-line UID, ETA and actual arrival.

| Supplier | Due | On time | Late, complete | Outstanding | Future | On-time rate |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| SUP-0001 | 237 | 219 | 14 | 4 | 34 | 92.41% |
| SUP-0002 | 221 | 128 | 87 | 6 | 38 | 57.92% |
| SUP-0003 | 209 | 178 | 23 | 8 | 51 | 85.17% |
| SUP-0004 | 195 | 173 | 14 | 8 | 50 | 88.72% |
| SUP-0005 | 199 | 111 | 85 | 3 | 30 | 55.78% |
| SUP-0006 | 206 | 197 | 6 | 3 | 40 | 95.63% |

## Follow a purchase

- **Outstanding**. SUP-0003 order `0ba8e611-4ec7-4e35-a8b9-4e1d31057054` requested 420 Each of PART015 for 9 December. The shipment had a 10 December ETA and no recorded arrival. The warehouse was still waiting for all 420 at the snapshot.
- **Split shipment**. SUP-0005 order `a3e77869-1944-4dfe-9697-b526aca2fc3f` requested 300 Each of PART012 by 2 December. The warehouse received 222 on 30 November and 78 on 1 December. Both shipment lines contributed to timely completion.
- **Delivery on the requested day**. SUP-0006 order `7f7a6986-c12a-4e26-a4ce-8a9b1931ea10` received all 190 Each of PART010 and all 80 Each of PART015 on 26 November, its requested date. It counts as on time.

## Source and calculation

The installer verifies four SHA-256 digests, validates CSV headers and row counts, and reads back the mapped fields from the four native SCO tables. Both source and IPM installations bundle the pinned bytes. If an input is missing the importer downloads that file at the same commit and checks its digest. Repeated imports preserve matching records and roll back changes on a conflicting UID. The Python importer runs inside IRIS. [Pinned official dataset](https://github.com/isc-chlangle/sc-developer-contest-setup/tree/90f15b90705043aab2cd79092db925acc3604a62/dataset) · [Column mappings and checksums](../data/crunchco/supplier-sources.json)

Each supply shipment line joins a purchase line by `OrderLineId` and a shipment header by `ShipmentId`. Order number, purchase line number, product, unit, supplier and destination must agree. Actual `DeliveryDate` maps to `SC_Data.SupplyShipment.actualTimeOfArrival`. The order becomes complete on the first date all active lines have received at least their requested quantity. The cutoff includes the whole snapshot day and the whole requested day. The aggregate percentage weights each due order once, and uses all six suppliers' due orders as its denominator.

The SCO cube is `BasketRescueSupplier` and the Business KPI is `BasketRescueSupplierOnTime`. To compare the CSV evidence, native Cube and KPI, run the following commands after startup.

```sh
python3 tests/supplier-model.py
./tests/supplier.sh
```
