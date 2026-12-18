# Basket Rescue review guide

[Bonus evidence checklist and verified downloads](contest-evidence.md) includes version selection, checksums and repeatable acceptance commands.

## Kit coverage in v1.8.0

For the [two-part scenario](dual-coverage.md), open the [read-only demo](https://boanerges1227.github.io/Basket-Rescue/#/rescue?view=coverage) and choose **Dec 16 · Two shortages**. Compare the two ways to cover 164 orders while keeping the original 128. Check the nine overdue shipment lines.

[Open the kit coverage demo](https://boanerges1227.github.io/Basket-Rescue/#/rescue?view=coverage) or use the [local setup and coverage walkthrough](decision-desk.md#coverage). Compare 104 orders under date priority with 108 under each alternative. Only C retains all 104 and adds four on five extra packs. Set accepted receipts to three, inspect the 107 covered orders and export the evidence. Creating a review issue and recording a handover require a local operator session.

## Try a warehouse decision

[Start the online demo](https://boanerges1227.github.io/Basket-Rescue/#/rescue). No credentials are needed. This public console runs against a read-only export of the contest SCO instance. It cannot update inventory, issue live weather requests or post a shipment. To execute orders, use the local operator session in the main README.

1. Compare the two plans at CNY 20. Ten units can cover A or both B and C. Set the limit to 19 and check that neither plan qualifies.
2. Restore 20 and protect BR14-A. The recommendation changes to the deadline strategy. Expand an order to see which stock the plan used.
3. In [Lot finder](https://boanerges1227.github.io/Basket-Rescue/#/lots/PART004), switch the packing date from December 11 to December 10. The January 1 lot now has 22 days left and its 70 units become eligible ahead of the 93-unit January 4 lot.
4. Open [Supplier performance](https://boanerges1227.github.io/Basket-Rescue/#/suppliers). Inspect SUP-0003, select an outstanding purchase and check the shortage against its shipment lines.

## Interactive REST documentation

[Community Opportunity DPI-I-767](https://ideas.intersystems.com/ideas/DPI-I-767) asks for interactive API documentation derived from a REST dispatch class. The implementation is scoped to Basket Rescue. It does not change IRIS defaults for other applications.

After running `./start.sh` from main, open [the live explorer](http://127.0.0.1:52873/basket-rescue/docs) or [the OpenAPI document](http://127.0.0.1:52873/basket-rescue/openapi.json). The released v1.4.0 archive predates this change. [Try the hosted sample explorer](https://boanerges1227.github.io/Basket-Rescue/docs.html) without installing SCO.

- [Workspace](../src/Workspace.cls) passes its class name to [ApiDocs](../src/ApiDocs.cls). Each schema request reads the installed UrlMap, discovers GET operations, maps IRIS path variables to required OpenAPI parameters and enriches known handlers with bilingual descriptions and query examples. Recompiling a changed route updates the live reference. Static assets and write operations stay outside the schema.
- [The explorer](../web/docs.js) builds input controls from that schema. Run the default query for PART004. Sam can compare the next eligible lot with the rejected lots before packing. Select the supplier query, check eight outstanding orders for SUP-0003, then change to SUP-0001 and verify four.
- The public replay uses the exported schema and supports sample data only. Saved-decision routes are omitted from the guest controls because the seed has no saved decisions. The local v1.8.0 schema exposes eleven GET operations, including sales and inbound snapshots. The online explorer offers nine sample queries, including the inbound shipment lines. Run `python3 tests/check-guest.py` after building it.

Run `sh tests/api-docs.sh` against the selected main-branch SCO project. Expect `BR_API_DOCS_OK`. This checks the installed route map, a previously unknown GET handler, required path parameters, exclusion of POST operations and removal of a route on the next generation. The test changes no business records. Query examples are maintained by handler in `ApiDocs.Describe`; they are not inferred from arbitrary method signatures.

## Tableau supplier review

[Download BasketRescue.twbx](https://boanerges1227.github.io/Basket-Rescue/BasketRescue.twbx). Use Tableau Desktop or Tableau Reader on a Mac. The two worksheets share a packaged text connection to the December 11 SCO export. There is no dependency on a local absolute path or a database password.

1. Compare **Supplier performance** by outcome. SUP-0002 has 87 late completions, while SUP-0003 has 23. Late completions are already resolved.
2. Open **Follow up**. The default outcome is outstanding. Filter Supplier to SUP-0003 for the eight orders Sam still needs to chase. Select SUP-0001 instead for four. The Requested and Purchase columns identify the order to open in the web console.
3. Cross-check the totals against SCO. The snapshot includes 1,510 distinct orders. Exclude 243 future orders from the due count. Of 1,267 due, 1,006 arrived on time in full, 229 arrived late and 32 remain outstanding.

[Export code](../demo/export.py) reads the running SCO supplier projection, built from native orders, lines, shipments and receipts. [Workbook builder](../tableau/build.py) packages one row per order and the view definitions. Refresh by exporting and rebuilding. This is a snapshot connection.

### Native Reader acceptance — December 17, 2026

Verified in Tableau Reader 2026.3 on Apple silicon after registration:

- Both worksheets open from the packaged workbook without a database connection.
- Supplier performance shows 24 supplier/outcome groups and 1,510 orders. Selecting SUP-0002 reduces the view to four groups and 259 orders.
- Follow up starts with 32 outstanding orders. Selecting SUP-0003 reduces the detail to eight purchase rows. Changing Outcome to on-time shows 178 rows; restoring outstanding returns eight.
- The exported order IDs and counts for all 24 groups match the SCO supplier projections in `python3 tests/review-assets.py`. This automated comparison supplements the native interaction check.

Use the **Window** menu or the bottom tabs to switch worksheets. The right-hand Supplier and Outcome controls are single-value dropdowns; use **(All)** to clear a filter. Long purchase IDs may be shortened visually at the default column width; the packaged CSV retains each complete ID.

## Reproduce the review build

Use a **fresh** sample instance and run the following from the main branch with Docker Compose and Python 3.10+. Existing installations with posted actions are unsuitable for a public export.

```sh
export COMPOSE_PROJECT_NAME=brreview BASKET_RESCUE_WEB_PORT=52959
./start.sh
python3 demo/export.py
python3 tableau/build.py
python3 demo/build.py
python3 tests/review-assets.py
python3 -m http.server 52960 --bind 127.0.0.1 --directory dist/demo
```

In a second terminal with Node, Playwright and Chrome available, run `node tests/review-demo.cjs`. Pass the public site URL ending in a slash to test the deployment. To target the local IRIS explorer only, run `BR_DOCS_ONLY=1 BR_DOCS_PATH=docs node tests/review-demo.cjs http://127.0.0.1:52959/basket-rescue/`.

The site reuses the application’s browser views. It reads SCO command, allocation, lifecycle, supplier and plan projections. It reconstructs purchase line details from the pinned CrunchCo CSVs and checks every order outcome against the export. Packing dates and freight limits are evaluated in the browser. The app shows a separate synthetic exercise for linked sales orders. It does not infer sales demand from a supplier score.
