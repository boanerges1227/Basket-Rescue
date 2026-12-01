# Find the next shippable CrunchCo lot

The packing team can look up a component by item ID before picking it. For the December 11, 2026 snapshot, the next eligible peppermint bark lot contains **1,560 Each**, expires **January 2, 2027 at 16:48**, and is stored at **LOC-WARE-001**.

## Run the lookup

From the project root, start the SCO instance, load the official inventory and install the local web interface.

```sh
./demo.sh
./crunchco.sh
./web.sh
curl 'http://127.0.0.1:52873/basket-rescue/lots/next?item=PART002'
```

Recommended lot (response excerpt):

```json
{
  "item": "PART002",
  "asOf": "2026-12-11",
  "cutoff": "2027-01-01",
  "lot": {
    "lotId": "1c9129bd-4003-4e36-a232-46e49e7400e1",
    "expiresAt": "2027-01-02 16:48:00",
    "expiresOn": "2027-01-02",
    "warehouse": "LOC-WARE-001",
    "available": 1560,
    "unit": "Each"
  }
}
```

The optional `asOf=YYYY-MM-DD` parameter changes the packing date for a what-if calculation. Quantities always reflect the currently stored SCO inventory. The CSV supplies a single snapshot. It does not contain historical movements.

**Shipping rule.** The API excludes lots expiring on or before the end of the 21st calendar day following the packing date. For December 11, the first eligible timestamp is January 2 at midnight. The full upstream expiration timestamp determines which eligible lot expires first. Equal timestamps are ordered by lot identifier, then warehouse and inventory UID. A matching row must have positive unreserved quantity. A missing reserved quantity counts as zero. A positive reservation with a different stated unit makes the lot ineligible because the source supplies no conversion factor. The warehouse timestamp is returned as supplied, without timezone conversion.

For example, PART004 (gingerbread cookies) has a 70-unit lot expiring January 1 at 11:05. It falls on day 21. The recommended lot holds 93 units and expires January 4 at 16:46. A valid query with no eligible stock returns HTTP 200 and `"lot": null`. A missing item, repeated parameters, and invalid dates return HTTP 400 with a JSON error. To run the live checks on the original inventory, use `python3 tests/web-lots.py`.

## Source and field mapping

The 120 records cover 16 component IDs (PART001 through PART016) at one regional warehouse. The project includes the upstream inventory CSV so the demo can import stock offline. The contest uses December 11, 2026 as its snapshot date. [Contest announcement](https://community.intersystems.com/post/intersystems-programming-contest-holiday-rush-supply-chain) · [Contest setup listing](https://openexchange.intersystems.com/package/sc-developer-contest-setup)

| Source CSV column | Native SCO property in `SC.Data.ProductInventory` |
| --- | --- |
| `id` | `uid` and `lotNumber`. The source identifies each lot with this UUID. |
| `LocationId` | `siteLocationId` |
| `ProductId` | `productId` |
| `Quantity` | `quantity` |
| `UoM` | `quantityUom` |
| `ExpirationDate` | `expirationDate`, including the time of day |

The loader validates the file header, row shape, unique identifiers, quantities, timestamps and expected record count. It commits the import as one transaction. Reimporting existing lots verifies their identity and preserves operational quantities and reservations. The read-only API queries the native SCO table directly. A native row with no lot number uses its inventory UID.

The bundled CSV is byte-for-byte identical to `dataset/productInventory.csv` at upstream commit `90f15b90705043aab2cd79092db925acc3604a62`. Its SHA-256 digest is `18791bc28acfb60d9817953a66834a31b1417be0d794702c0a09ca5274315104`. The upstream repository carries the MIT license, copyright © 2026 InterSystems Corporation. Its full original notice accompanies the data. [Pinned CSV](https://github.com/isc-chlangle/sc-developer-contest-setup/blob/90f15b90705043aab2cd79092db925acc3604a62/dataset/productInventory.csv) · [Upstream license](https://github.com/isc-chlangle/sc-developer-contest-setup/blob/90f15b90705043aab2cd79092db925acc3604a62/LICENSE) · [Bundled notice](../data/crunchco/LICENSE)


## What the warehouse page explains

The homepage offers the 16 official component names and an option to query another native SCO item ID. Each successful response adds `catalog` (item IDs and names) and `skipped` (excluded lots), alongside the existing `lot` field. Each skipped record identifies the lot, expiry date, warehouse, free units, unit of measure and the reason it cannot be picked. Additional eligible lots remain available for fulfillment. [Pinned product names and provenance](../data/crunchco/catalog.json)

On December 11, the five excluded PART004 lots contain 320 expired units and 160 further units at or inside the 21-day horizon. The eligible lots hold 93, 50, 60 and 30 units respectively. The next-lot API returns the first of those lots. The linked order evaluates **all four** eligible lots to obtain 233 units. Its isolated working inventory can be consumed independently. [Order and field mapping](data-map.md)
