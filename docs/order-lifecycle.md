# Customer delivery and rescue history

Select an order in the rescue console. **Customer delivery & case history** shows the warehouse transfer receipt, original sales shipment line, proof of delivery, ownership changes, and any replacement shipments. The queue has an **Exceptions** filter. Select an order there to resolve a customer discrepancy.

## Post a case action

Start an order-scoped operator session in the same Compose project as SCO.

```sh
./dispatch-session.py BR-LOT-001 --actor Alex
```

Use the printed one-time link. Claim the order before posting case actions. A handoff records the current actor, new owner, UTC time and reason. The new owner uses their own order-scoped session. The actor label identifies the holder of this local operator session. For a supervisor-authorized write-off, the person starting the local session must explicitly enable `--allow-writeoff`.

The following walkthrough starts with an actual 273-basket sales shipment for BR-LOT-001. All minutes are relative to its scenario clock, December 11 at 14:00. The carrier cutoff is minute 120 and customer delivery is promised by minute 240.

| Action | Enter | Result |
|---|---|---|
| Post customer receipt | Select the original shipment line, **Partial / short delivery**, signed quantity **260**, minute **230**, a discrepancy note and a new delivery reference. | A distinct proof of delivery records 260 accepted units and 13 outstanding units. The order enters the exception queue. |
| Ship replacement | Quantity **13**, minute **235**, a new delivery reference and a reason. | One native SCO replacement shipment and its line are linked to the original sales order line. The isolated demo bin of 40 finished baskets now holds 27. The customer has 13 more baskets to accept. |
| Post customer receipt | Select the replacement line, **All accepted**, quantity **13**, minute **245**, and a new receipt reference. | All 273 baskets are accounted for. The order was dispatched on time and signed late. |

For a refused delivery, record zero accepted. For damage or a partial delivery, record the number accepted and explain the difference. Each shipment line receives one customer delivery record. When only some of the missing quantity can be replaced, the remaining difference stays open. A write-off reduces that difference and retains the signed and written-off quantities separately. An authorized write-off records its approval reference and reason.

## Source and replay

- The case timeline reads the native shortage Issue UID and its system-generated creation time, including closed issues. A missing record displays an unknown alert time. The original warehouse movements and customer events are ordered by posting time.
- Confirmation captures the original stock shortfall, the compared alternatives, chosen route, forecast clock, original delivery promise and decision reason in the reservation transaction. Actual movements retain their SCO references. An upgraded reservation from 1.2 keeps its saved reason and original shipment. Where the old record omitted a customer promise, the delivery punctuality displays **Unconfirmed**.
- Manual customer records include their source, local operator, posting UTC and scenario minute. A receipt reference is unique per order and operation. Replaying an identical request under the original actor returns the same event ID; a changed payload, actor or stale revision fails.
- Replacement stock is separately identified as `BR-SPARE-BR-LOT-001`. Sample loading creates this synthetic finished-goods bin once. Repeated startup retains its remaining balance. Replacement checks the SKU, warehouse, available quantity and units, and commits the inventory debit, native shipment and case event in one transaction.
- Run `./tests/lifecycle.sh` in the acceptance project. The native exercise rolls back stock and receipts after checking normal delivery, short delivery followed by replacement, authorized write-off, replay, invalid quantities, ownership and stale revisions. Two independent IRIS sessions then attempt simultaneous claims and handoffs against a fresh random test order. Both copies of the same claim return one ID; only one competing handoff succeeds. The test removes this temporary order.
