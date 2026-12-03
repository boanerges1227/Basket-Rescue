# Basket Rescue 1.2.0 · Local Open Exchange listing draft

**TL;DR** · Track supplier delivery performance, find the earliest shippable CrunchCo lot, and open a humidity Issue for the warehouse. Follow a linked order through a 40-unit transfer to an actual 273-basket sales shipment in SCO.

## Five-minute review

Start the source checkout with `./start.sh` and open the warehouse overview. For the posting steps start `./dispatch-session.py BR-LOT-001` and use the one-time operator link. [English instructions](../README.md) · [中文说明](../README.zh-CN.md)

1. See the outdoor humidity replay at LOC-WARE-001 and the resulting native SCO Issue. [Warehouse overview](media/warehouse-overview.png)
2. Drill from six suppliers to a purchase order, its missing item and actual receipts. The weighted on-time-in-full result is 1,006 / 1,267, or 79.40%. [Supplier performance](media/suppliers.png)
3. Check why the lot expiring on January 1 is excluded, then find 93 eligible units on January 4. [Lot rules](crunchco-lots.md)
4. Receive the missing 40 units, assemble 273 baskets and dispatch. Follow the shipment identifier on the receipt. [Posted shipment](media/warehouse-shipment.png)

## Distribution and bonus evidence

Local release assets include `basket-rescue-1.2.0.tgz`, the source archive, `warehouse-walkthrough.mp4` and `SHA256SUMS`. The application's MIT license and the bundled third-party notices are included with the source. Bonus eligibility is determined by the contest organizers.

| Candidate item | Evidence |
|---|---|
| Custom dataset | [Synthetic orders, recipes and field mapping](data-map.md) |
| Docker | [Compose quick start](../README.md) |
| IPM | [Package installation](ipm.md) |
| Demo video | 39-second local MP4 walkthrough with selectable English captions and [shipment screenshot](media/warehouse-shipment.png) |
