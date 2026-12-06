/// Verify native purchase allocations and partial receipts using reversible scenario changes.
Class BasketRescue.RescueImpactTest Extends %RegisteredObject
{

/// Identify the precise business rule in a failed assertion.
ClassMethod Check(ok As %Boolean, label As %String)
{
    if 'ok { throw ##class(%Exception.General).%New("Impact test failed: "_label) }
}

/// Change one assignment field, verify the pending reason and roll back the original evidence.
ClassMethod Pending(field As %String, value As %String, reason As %String)
{
    tstart
    try {
        set link=##class(BasketRescue.RescueImpactLink).ByOrderOpen("BR14-ETA","BR14-B")
        set $property(link,field)=value
        $$$ThrowOnError(link.%Save())
        set link="",snap=##class(BasketRescue.RescueImpact).Snapshot(),row=snap.impact.lines.%Get(1)
        do ..Check((row.status="pending")&&(row.reason=reason)&&('row.executable),field_" -> "_reason)
        do ..Check(snap.spec.orders.%Size()=2,"exclude unresolved demand")
        trollback 1
    } catch error { trollback 1 throw error }
}

/// Split one PO line across shipments. Detect an unposted receipt before reconciling the destination bin and inbound supply.
ClassMethod Split()
{
    tstart
    try {
        set original=##class(SC.Data.SupplyShipmentLine).uidIndexOpen("BR14-SHIP-1"),original.quantityShipped=14
        $$$ThrowOnError(original.%Save())
        set ship=##class(SC.Data.SupplyShipment).%New(),ship.uid="BR14-TEST-SPLIT",ship.destinationLocationId="BR14-HUB",ship.status="Delivered"
        set ship.actualTimeOfArrival="2026-12-18 05:55:00"
        $$$ThrowOnError(ship.%Save())
        set sl=##class(SC.Data.SupplyShipmentLine).%New(),sl.uid="BR14-TEST-SPLIT-1",sl.supplyShipmentId=ship.uid,sl.lineNumber=1
        set sl.purchaseOrderId="BR14-PO",sl.purchaseOrderLineId="BR14-PO-1",sl.purchaseOrderLineNumber=1
        set sl.productId="BR14-PART",sl.quantityShipped=6,sl.unitOfMeasure="Each"
        $$$ThrowOnError(sl.%Save())
        set snap=##class(BasketRescue.RescueImpact).Snapshot()
        do ..Check((snap.impact.reconciliationReason="receipt-mismatch")&&(snap.spec.orders.%Size()=0),"unposted destination balance")
        set bin=##class(SC.Data.ProductInventory).uidIndexOpen("BR14-HUB-STOCK"),bin.quantity=6
        $$$ThrowOnError(bin.%Save())
        set snap=##class(BasketRescue.RescueImpact).Snapshot(),s=snap.spec,e=snap.impact
        do ..Check((e.receipts.%Size()=2)&&(e.receivedUnits=6)&&(e.inTransitUnits=14)&&(e.unshippedUnits=0),"split receipt quantities")
        do ..Check((s.stock.%Get("BR14-PART")=6)&&(s.event.quantity=14)&&(s.inboundAllocations.%Get("BR14-A")=4),"do not count receipt twice")
        do ..Check(s.orders.%Size()=3,"all three allocations remain linked")
        do ..HoldReceived(),..ReorderedHandoff()
        set bin.quantity=0
        $$$ThrowOnError(bin.%Save())
        set ship.actualTimeOfArrival="",ship.estimatedTimeOfArrival="2026-12-18 10:00:00",ship.status="Shipped"
        $$$ThrowOnError(ship.%Save())
        set snap=##class(BasketRescue.RescueImpact).Snapshot()
        do ..Check((snap.impact.reconciliationReason="mixed-inbound-eta")&&(snap.spec.orders.%Size()=0),"distinct live shipment ETAs require review")
        trollback 1
    } catch error { trollback 1 throw error }
}

/// Received purchase units enter the shared destination bin. Confirmation protects the local units its quote relied on.
ClassMethod HoldReceived()
{
    tstart
    try {
        set before=##class(BasketRescue.Transfer).WebAction("quote","BR14-B","")
        do ..Check(before.status="wait","received PO stock can fulfill another linked order at the same destination")
        set q=##class(BasketRescue.Transfer).WebAction("quote","BR14-A","")
        do ..Check((q.quantity=4)&&(q.freightCNY=8),"only quote the shortfall after six actual receipts")
        set a=##class(BasketRescue.Transfer).WebAction("confirm","BR14-A",q.planId)
        do ..Check(a.status="confirmed","confirm inbound and donor reconciliation")
        set snap=##class(BasketRescue.RescueImpact).Snapshot()
        do ..Check((snap.spec.stock.%Get("BR14-PART")=0)&&(snap.spec.reservations.%Get("BR14-A").%Get("BR14-PART")=10),"confirmed order holds six local and four transferred units")
        set later=##class(BasketRescue.Transfer).WebAction("quote","BR14-B","")
        do ..Check(later.quantity=5,"another order cannot reuse pledged destination stock")
        trollback 1
    } catch err { trollback 1 throw err }
}

/// Open the second order first while preserving the saved candidate's allocation of local stock to the earlier order.
ClassMethod ReorderedHandoff()
{
    tstart
    try {
        set order="BR14-B",sku="BR14-PART",preview=##class(BasketRescue.RescueDecision).Preview()
        set cmd={"strategy":"deadline","budget":null,"pinned":""},cmd.version=preview.version
        set candidate=##class(BasketRescue.RescueDecision).Chosen(preview,"deadline")
        set first=candidate.orders.%Get(0),second=candidate.orders.%Get(1)
        do ..Check((first.orderId="BR14-A")&&(second.orderId=order),"deadline sequence first A then B")
        set a=first.components.%Get(0),b=second.components.%Get(0)
        do ..Check((a.fromLocal=6)&&(a.fromTransfer=4)&&(b.fromLocal=0)&&(b.fromTransfer=5),"candidate allocates six local units to A")
        set saved=##class(BasketRescue.RescueDecision).Save(cmd,order,"Impact test")
        do ..Check(saved.id'="","save the deadline candidate")
        set q=##class(BasketRescue.Transfer).WebAction("quote",order,"",saved.id)
        do ..Check((q.status="quoted")&&(q.quantity=5)&&(q.freightCNY=10),"quote all five donor units for B first")
        set b=##class(BasketRescue.Transfer).WebAction("confirm",order,q.planId,saved.id)
        do ..Check(b.status="confirmed","confirm B with its allocated quantities")
        set snap=##class(BasketRescue.RescueImpact).Snapshot(),holder=snap.impact.lines.%Get(1).commitment
        do ..Check((holder.localHeld=0)&&(holder.held=5)&&(snap.spec.stock.%Get(sku)=6),"B preserves all six units of shared local stock")
        trollback 1
    } catch err { trollback 1 throw err }
}

/// Exercise the selected order through quote, reservation, dispatch and customer receipt, then roll back the full scenario.
ClassMethod Fulfill()
{
    tstart
    try {
        set order="BR14-B",sku="BR14-PART",preview=##class(BasketRescue.RescueDecision).Preview()
        set cmd={"strategy":"whole-orders","budget":null,"pinned":""},cmd.version=preview.version
        set saved=##class(BasketRescue.RescueDecision).Save(cmd,order,"Impact test")
        do ..Check(saved.id'="","save selected plan")
        set q=##class(BasketRescue.Transfer).WebAction("quote",order,"",saved.id)
        do ..Check((q.status="quoted")&&(q.quantity=5)&&(q.freightCNY=10),"executable native quote "_q.%ToJSON())
        set r=##class(BasketRescue.Transfer).WebAction("confirm",order,q.planId,saved.id)
        do ..Check(r.status="confirmed","confirm "_r.%ToJSON())
        set snap=##class(BasketRescue.RescueImpact).Snapshot(),s=snap.spec
        do ..Check((s.route.onHand=5)&&(s.reservations.%Get(order).%Get(sku)=5)&&(s.reservationMinutes.%Get(order).%Get(sku)=30),"in-transit owner and arrival")
        set again=##class(BasketRescue.Transfer).WebAction("confirm",order,q.planId,saved.id)
        do ..Check((again.status="replayed")&&(again.reservationId=r.reservationId),"same native confirmation")
        set stale=##class(BasketRescue.Transfer).WebAction("quote","BR14-C","",saved.id)
        do ..Check(stale.status="requote","stale saved plan on another order")
        for action="ship","receive","assemble","dispatch" {
            set post=##class(BasketRescue.Fulfillment).Post(order,r.reservationId,action)
            do ..Check(post.status="posted",action_" "_post.%ToJSON())
            set snap=##class(BasketRescue.RescueImpact).Snapshot()
            do ..Check(snap.impact.reconciliationReason="",action_" reconciles physical bin")
            if action="receive" {
                do ..Check((snap.impact.physicalDestinationUnits=5)&&(snap.spec.stock.%Get(sku)=0)&&(snap.spec.reservationMinutes.%Get(order).%Get(sku)=0),"signed transfer stays assigned to its order")
            }
        }
        do ..Check((snap.spec.orders.%Size()=2)&&(snap.impact.physicalDestinationUnits=0),"assembled baskets leave outstanding demand")
        set claim={"action":"claim","expectedVersion":0,"requestId":"impact-claim"},claim=##class(BasketRescue.Lifecycle).Post(order,claim,"Impact test")
        do ..Check(claim.status="posted","claim order for delivery evidence")
        set b={"action":"pod","expectedVersion":1,"requestId":"impact-pod","minute":90,"reference":"BR14-TEST-POD","outcome":"accepted","quantity":5}
        set b.line=post.shipmentId_"-1",pod=##class(BasketRescue.Lifecycle).Post(order,b,"Impact test")
        do ..Check(pod.status="posted","record customer receipt "_pod.%ToJSON())
        set record=##class(BasketRescue.RescueDecision).Read(saved.id),found=0,it=record.actual.%GetIterator()
        while it.%GetNext(.i,.a) { if a.order=order { set found=(a.lines.%Get(0).signed=5)&&(a.lines.%Get(0).pod'="") } }
        do ..Check(found,"saved plan opens native shipment and customer evidence")
        trollback 1
    } catch err { trollback 1 throw err }
}

/// Verify reinstall behavior, effective versions, units, warehouses and the purchase supply limit on the seeded rehearsal.
ClassMethod Run()
{
    do ##class(BasketRescue.RescueImpact).Seed()
    set snap=##class(BasketRescue.RescueImpact).Snapshot(),s=snap.spec,e=snap.impact
    do ..Check((s.orders.%Size()=3)&&(e.lines.%Size()=4)&&(s.route.onHand-s.route.reserved=10),"three executable and one unresolved")
    do ..Check((e.lines.%Get(3).reason="missing-allocation")&&(e.lines.%Get(2).salesLineId="BR14-C-1"),"explicit component to native sales line")
    do ..Check((e.version=2)&&(e.observedUTC'="")&&(s.event.expectedMinute=20)&&(s.event.revisedMinute=180),"native ETA observations")
    do ..Pending("Destination","BR14-OTHER","warehouse-mismatch"),..Pending("Unit","Box","unit-mismatch")
    do ..Pending("PurchaseLine","BR14-NONE","missing-purchase-line"),..Pending("SKU","BR14-OTHER","sku-mismatch")
    do ..Pending("EffectiveVersion",3,"inactive-allocation"),..Pending("ComponentId",99999999,"missing-component")
    tstart
    try {
        set line=##class(SC.Data.PurchaseOrderLine).uidIndexOpen("BR14-PO-1"),line.quantity=19
        $$$ThrowOnError(line.%Save())
        set sl=##class(SC.Data.SupplyShipmentLine).uidIndexOpen("BR14-SHIP-1"),sl.quantityShipped=19
        $$$ThrowOnError(sl.%Save())
        set snap=##class(BasketRescue.RescueImpact).Snapshot()
        do ..Check((snap.impact.lines.%Get(0).reason="over-supply")&&(snap.spec.orders.%Size()=0),"no arbitrary winner on excess allocation")
        trollback 1
    } catch error { trollback 1 throw error }
    set line="",sl=""
    do ..Split(),..Fulfill()
    write !,"PASS: native allocations, split receipt reconciliation, quote and reservation, dispatch and customer receipt",!
}
}
