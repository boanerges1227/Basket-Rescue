# Multi-route shared inventory

Run the four-order scenario from a source checkout after starting Basket Rescue.

```sh
./allocation.sh preview allocation-network.json
./allocation.sh benchmark
./allocation.sh replay allocation-network.json
./allocation.sh test
```

Preview computes both arrival scenarios. Benchmark uses the revised supplier ETA. Replay saves the complete decision and returns its original receipt on retry. IPM installs the same fixture and classes. In the SC namespace run the following for the benchmark.

```objectscript
set spec=##class(BasketRescue.Allocation).Fixture("allocation-network.json")
write ##class(BasketRescue.Allocation).Benchmark(spec).%ToJSON()
```

## Decision and evidence

A whole order counts only when all its baskets have every component before the latest assembly start. Arrival exactly at that minute qualifies. Orders use the existing deadline, priority and order-ID sequence. Each order first consumes destination stock, then eligible supplier stock. Incomplete orders reserve nothing.

The legacy strategies are waiting and the original single route. The network strategy can also use the additional lanes and donor balances in the fixture. Several lanes leaving a warehouse share its available quantity for each SKU. The network processes component IDs in sorted order. For a shortage it chooses the eligible route with the least incremental freight per unit it can supply now. Ties use route ID. Each used route incurs one fixed charge plus a per-unit charge. This greedy choice preserves the order sequence and can differ from a global minimum-cost schedule.

The extended recommendation selects the strategy with the most complete orders, then the lowest freight. An exact tie retains the legacy recommendation. In preview output, `recommendedStrategy` names the extended selection and `network.orders[].components[].transfers[]` gives the route, source warehouse, arrival minute, units and incremental freight. `network.routes[]` reconciles all shipments and charges by route.

## Same-batch benchmark

On 2026-12-03, SCO Community 2026.1-1.7.3 ran 100 warm iterations of each decision on the four synthetic orders. The orders, recipes, destination inventory, supplier delay and original donor stock are identical in both runs. The extension adds a donor with 16 chocolate units and six ribbons, two routes for that donor and an additional route for the original donor.

| Revised supplier ETA | On-time complete orders | On-time baskets | Freight | Mean decision time |
| --- | ---: | ---: | ---: | ---: |
| Current wait/single-route decision | 2 / 4 | 10 | CNY 48 | 0.129 ms |
| Extended decision including network | 4 / 4 | 22 | CNY 65 | 0.282 ms |
| Difference | +2 | +12 | +CNY 17 | +0.154 ms |

The extension completes BR-EARLY and BR-GIFT-B as well. BR-C-EARLY carries 22 units for CNY 52. BR-B-DIRECT carries four units for CNY 13. BR-C-LATE misses the orders' deadlines. The legacy transfer moves four units for CNY 48.

Timing covers the decision after the delay, including both legacy alternatives and, in the extended decision, the additional network projection. The run warms both paths and alternates them in a single IRIS session. It excludes input validation, receipt storage, JSON serialization of the response and container/HTTP overhead. Re-run the benchmark for timings on your host.
