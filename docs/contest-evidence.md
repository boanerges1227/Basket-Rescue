# Contest evidence checklist

This guide connects each [Holiday Rush bonus](https://community.intersystems.com/post/technology-bonuses-intersystems-programming-contest-holiday-rush-supply-chain) to an artifact, a reviewer action and an observable result. A `+` in the README is a claim for organizer review. It does not represent an awarded score.

## Choose the matching version

| Review target | Version | Entry point |
|---|---|---|
| Kit coverage and local checks | v1.8.0 | [Local build](../README.md#verify-a-local-v180-ipm-build) · [Online demo (v1.8.0)](https://boanerges1227.github.io/Basket-Rescue/#/rescue?view=coverage) · [Operator guide](decision-desk.md#coverage) |
| Published IPM archive and its sample tests | v1.8.0 | [Release and SHA-256](https://github.com/boanerges1227/Basket-Rescue/releases/tag/v1.8.0) · [Installation](../README.md#install-the-published-ipm-package) |
| Earlier clean-install evidence | v1.4.0 | [Historical installation with checksum](ipm.md#install-the-contest-140-package) |
| API explorer, Tableau builder and public replay | main | [Source build and export](contest-review.md#reproduce-the-review-build) |
| Recorded morning workflow | ipm-v1.5.0 preview | [YouTube recording](https://youtu.be/nSJodJRw3bY) |
| Supplier article calculations | d57da39, December 11 sample | [English article](https://community.intersystems.com/post/which-supplier-gets-first-call-look-1510-purchase-orders) |

The v1.4.0 archive predates the API explorer. Use main when reviewing that feature. The public site uses exported SCO data and evaluates supported decisions in the browser. Inventory posting and live weather requests are available in the local installation.

## Review all twelve claims

| Bonus | Points | Evidence and reviewer action | Observable result |
|---|---:|---|---|
| Build Your Own Dataset | 3 | [Custom purchase and allocation inputs](../data/rescue-impact.json), [native SCO importer](../src/RescueImpact.cls), [data mapping](data-map.md). Run `./tests/rescue.sh` on an isolated sample. | `BR_RESCUE_OK`. Explicit purchase-to-sales assignments, split receipts, shared supply, reservations, dispatch and customer receipt are checked. |
| Business Intelligence Visualization | 3 | [Tableau workbook](https://boanerges1227.github.io/Basket-Rescue/BasketRescue.twbx), [native Reader steps](contest-review.md#tableau-supplier-review), [SCO export code](../demo/export.py). Open Follow up and choose SUP-0003, then SUP-0001. | Eight and four outstanding orders. The packaged CSV contains 1,510 distinct purchase IDs and matches all 24 supplier/outcome groups. |
| Embedded Python | 3 | [BuildFacts](../src/SupplierImport.cls), [supplier test](../tests/SupplierTest.cls). Run `./tests/supplier.sh`. | `BR_SUPPLIER_OK`. Native SCO records, the cube and the Business KPI agree on 1,006 of 1,267 due orders, or 79.40% on time in full. |
| Docker Container Usage | 2 | [Compose configuration](../compose.yaml), `./start.sh`, [warehouse walkthrough](../README.md#five-minute-warehouse-walkthrough). | The gateway serves the console, SCO loads the sample and the weather replay produces a native issue. |
| IPM Package Deployment | 2 | [Public v1.8.0 archive](https://github.com/boanerges1227/Basket-Rescue/releases/download/v1.8.0/basket-rescue-1.8.0.tgz), [matching installation commands](../README.md#install-the-published-ipm-package). | `BR_IPM_DEMO_OK` and two sample-test `PASS` lines. SCO has no host application-source mount during this installation. |
| Online Demo | 2 | [Compare 104 and 108 orders](https://boanerges1227.github.io/Basket-Rescue/#/rescue?view=coverage) or [open the guest rescue workspace](https://boanerges1227.github.io/Basket-Rescue/#/rescue). No account required. Set freight to 19, then 20, then protect BR14-A. | No eligible strategy at 19. At 20, two orders can share ten units. Protecting A changes the recommendation to the deadline strategy. |
| Implement an InterSystems Community Idea | 4 | [Community Opportunity DPI-I-767](https://ideas.intersystems.com/ideas/DPI-I-767), [interactive explorer](https://boanerges1227.github.io/Basket-Rescue/docs.html), [route-generation test](../tests/ApiDocsTest.cls). Run `sh tests/api-docs.sh` on main. | `BR_API_DOCS_OK`. Newly introduced read routes appear, path parameters are required and deleted routes disappear. The local v1.8.0 check verifies eleven live GET operations and nine guest controls in the online demo. The two decision-ID queries require saved local decisions. |
| Find a Bug in SCO | 3 | [First report, #96](https://github.com/intersystems-community/sco-bug-reports/issues/96), [second report, #97](https://github.com/intersystems-community/sco-bug-reports/issues/97). Run the standalone examples in SC. | A Location issue loses its country while the inventory case retains it. The shipment value calculation writes diagnostics between explicit BEGIN/END markers. Both examples roll back their fixtures. |
| Complete the Survey | 1 | [Official survey](https://forms.cloud.microsoft/r/AGuRKF5Jpn). Submitted December 17, 2026, with the project URL in question 11. | The organizer can match the submitted response to Basket Rescue. Contact details remain private. |
| First Article on Developer Community | 2 | [Supplier follow-up article](https://community.intersystems.com/post/which-supplier-gets-first-call-look-1510-purchase-orders). | SCO data, split deliveries, Embedded Python, SQL, screenshots and a specific supplier call decision. |
| Second Article on Developer Community | 1 | [Chinese translation](https://cn.community.intersystems.com/node/591630). | Chinese version of the supplier follow-up article, linked through the community language controls. |
| Video | 3 | [3-minute-17-second demonstration](https://youtu.be/nSJodJRw3bY). | A running application with English on-screen captions, supplier investigation, inventory selection, competing orders and a receipt. |

## December 17 verification

The public v1.4.0 archive was downloaded and installed in newly created Docker volumes on ARM64 using SCO CE 2026.1-1.7.3 and IRIS 2026.1 build 234U. The IPM test completed before loading main source into the same isolated review project. Existing application environments were not used for destructive tests.

Observed results from the package installation and matching v1.4.0 tests were

```text
BR_IPM_DEMO_OK
PASS: warehouse overview, active humidity issue and supplier performance
PASS: installed web assets, native shortage alerts, shelf-life balances and allocation replay
BR_SUPPLIER_OK
```

After loading main source into the isolated project, the native rescue and API documentation checks completed with

```text
PASS: shared allocation, multi-route freight and stock, whole-order release, deadlines, event replay and version conflicts
PASS: rescue order counts, budgets, pin, shared-source evidence, native lot boundary, reservations, inbound and route charges
PASS: native allocations, split receipt reconciliation, quote and reservation, dispatch and customer receipt
PASS: native ETA and lot invalidation, decision-bound confirmation and immutable retries
BR_RESCUE_OK
BR_API_DOCS_OK
```

The public browser demo was also exercised at freight limits 19 and 20 and with BR14-A protected. The hosted API explorer returned 93 eligible PART004 units, eight outstanding purchases for SUP-0003 and four for SUP-0001. The exported OpenAPI document matched the live SCO response. The downloaded Tableau workbook's purchase IDs and outcomes matched the public supplier projection.

## Verify downloaded files

The IPM archive is from the December 18 v1.8.0 build. The online demo uses the same version. The v1.4.0 digest is retained for the December 17 installation record.

| File | SHA-256 |
|---|---|
| basket-rescue-1.8.0.tgz | `f3542f992e16f923f1e796708d357850b481f785c70b7f60ec6db038b4549d6e` |
| basket-rescue-1.4.0.tgz | `092faa396d9f5b830ac8580a75f2261dbb96dd77bb06eebfabc556a44df93475` |
| BasketRescue.twbx | `4b4b451f3b6f121618929b7778cb31bea29b4cdcc81928c61ede75e2e4f9ec4d` |
| openapi.json | `b4eeae2aab84e8531a7ab8f1cb48e27b07f6fede214a049ddd22ea3e88acff75` |
| inbound.json | `46c120702c7c7f0d00f3e82bd0bca5a209c525acb14d1693515a5fce60cbdabc` |
| suppliers.json | `5bb8f5592f0c920fef7d2fbe0957cb9d0c6b3c395b9c91a314d0a76bd5a186d0` |

## Video navigation

The captions are part of the video image. The demonstration has no spoken soundtrack.

- [Supplier shipment evidence around 0:30](https://www.youtube.com/watch?v=nSJodJRw3bY&t=30s)
- [Shared inventory comparison around 1:30](https://www.youtube.com/watch?v=nSJodJRw3bY&t=90s)
- [Saved decision and fulfillment around 2:30](https://www.youtube.com/watch?v=nSJodJRw3bY&t=150s)
- [Transfer and sales shipment receipt around 3:00](https://www.youtube.com/watch?v=nSJodJRw3bY&t=180s)

The December 11 inventory snapshot and the synthetic rescue scenario have separate clocks. The recording labels them on screen. The walkthrough is intended to demonstrate the decisions at the start of a warehouse shift.
