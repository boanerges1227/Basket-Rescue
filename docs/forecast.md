# Next-day purchase risk

Open **Purchase risk forecast** to see the five purchase orders to chase at the close of the selected day. The latest observation is 11 December 2026 for orders requested on 12 December. Those outcomes are pending in the pinned CrunchCo snapshot.

The shortlisted purchase shows the supplier, delivery site, open SKU quantities and supporting purchase lines. Open the native purchase detail to inspect shipment records. **Contact supplier** prepares a local draft. **View affected demand** reports the available allocation evidence. The official data has no sales-order allocation linking these purchases to the synthetic rescue orders. **Simulate alternative supply** previews how an additional quantity arriving before the deadline would change one purchase line. **Download predictions** exports all candidates for the selected day, including both rankings' inputs and the due-date outcome by previously open line.

## Time convention and data

For each requested date, reconstruct receipts through the previous calendar day. Include each order placed by that cutoff with at least one active line still short. Accumulate actual delivered quantities by purchase line across split shipments. A miss means at least one line still fell short at the end of the requested date. Final shipment status and the unversioned ETA in the original snapshot are excluded. A shipment with no actual delivery contributes zero.

Source data and fingerprints come from the existing four pinned official CSVs. The generated report reproduces observations from these immutable fixtures. There is no forecast for a historical minute inside a day.

## ETA observations after installation

Each successful supplier refresh reads the current ETA of linked native supply shipments. The first value, a changed value, or a cleared value gets an increasing version and an actual UTC observation timestamp. Repeat observations retain the version. A shipping integration handling an ETA update can call `BasketRescue.ForecastETA.Observe(shipmentUID)` in the transaction that saves the new native value. Polling can only capture the values seen at each refresh. The historical model excludes the new audit log to preserve its December data cutoff.

Open **Suppliers → Purchase order → ETA observations** under a shipment to see its latest 25 versions. Each version is keyed by shipment UID. `./tests/supplier.sh` checks the initial record, an ETA change, repeat observations and rollback on the native instance.

## Rules, candidate model and promotion

The rule score uses 50% smoothed supplier miss rate, 40% mean missing share across lines, and 10% order age capped at two weeks. Supplier history includes only purchases already due at observation; the all-supplier rate provides ten pseudo-observations for each supplier. Every order in the cohort has one day until its deadline. Rule score bands are High from 0.60, Elevated from 0.45 and Watch below 0.45. They are ranking bands.

The candidate is a deterministic L2-regularized logistic regression fitted locally on missing share, supplier history, share of open lines and order age. Features are standardized using training samples alone. Expanding historical training uses earlier matured days. For the seven held-out due dates (5–11 December) coefficients remain fixed using 398 candidates through 4 December, of which 209 missed their due date. The packaged artifact stores the version, standardization values and coefficients. Per-purchase model evidence retains the two largest absolute contributions. The follow-up budget is five orders per day, capped by the number of candidates.

| Held-out result | Rules | Candidate |
|---|---:|---:|
| Candidates, 100 total (52 misses) | 100 | 100 |
| Follow-ups over 7 days | 32 | 32 |
| Misses captured | 27 | 28 |
| Misses outside selected queue | 25 | 24 |

Promotion requires at least 80 holdout orders with 20 examples of each outcome, more captured misses overall, no drop in either chronological half, and at most 15 percentage points' calibration error in each bin with at least ten orders. The candidate missed the stability and calibration conditions. Its Brier score was 0.27276, and the largest bin (62 orders) averaged 12.9% estimated versus 35.5% actually late. The operational queue therefore uses the rule ranking; the replay preserves candidate scores for audit. The UI lists the daily counts and calibration bins.

## Repeat the checks

```sh
python3 forecast.py --check
python3 tests/forecast.py
# With a running gateway, Node, Playwright and Chrome:
node tests/browser-forecast.cjs
```

To rebuild the deterministic report from the pinned CSVs, run `python3 forecast.py`. The IPM archive contains `data/forecast-replay.json`. The serving instance reads the packaged replay without a model service or network request.
