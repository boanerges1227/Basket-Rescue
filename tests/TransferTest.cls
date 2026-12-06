Class BasketRescue.TransferTest Extends %RegisteredObject
{

/// Use a separate order and inventory to test stale stock, deadlines and retries. Roll back the test transaction afterward.
ClassMethod Run()
{
    tstart
    try {
        set suffix=$job, inventory="BR-TEST-INV-"_suffix
        set spec=##class(BasketRescue.Transfer).Config()
        set sample=##class(%DynamicObject).%FromJSONFile(##class(BasketRescue.Assets).DataFile("order.json"))
        set sample.orderId="BR-TEST-TRANSFER-"_suffix, spec.orderId=sample.orderId
        set sample.warehouse="BR-TEST-A-"_suffix,spec.toWarehouse=sample.warehouse
        set sc=##class(BasketRescue.Import).Load(sample)
        $$$ThrowOnError(sc)
        do ##class(BasketRescue.Transfer).Seed(spec,inventory)
        set quote=##class(BasketRescue.Transfer).Quote(spec,inventory)
        do ..Check(quote.quantity=40,"quote 40")
        // A browser plan must belong to the order authorized by the local operator.
        set wrong=##class(BasketRescue.Transfer).WebAction("confirm","BR-WEB-001",quote.planId)
        do ..Check(wrong.error="Unknown plan for this order.","reject another order's plan")
        set unknown=##class(BasketRescue.Transfer).WebAction("quote","BR-UNCONFIGURED","")
        do ..Check(unknown.error="No configured transfer route.","reject unconfigured browser order")
        set stock=##class(SC.Data.ProductInventory).uidIndexOpen(inventory)
        set stock.quantityReserved=21, sc=stock.%Save()
        $$$ThrowOnError(sc)
        set stale=##class(BasketRescue.Transfer).Confirm(quote.planId,10,spec)
        do ..Check(stale.reason="stock-changed","request a new quote")
        do ..Check(stale.available=39,"report current availability")
        set short=##class(BasketRescue.Transfer).Quote(spec,inventory)
        do ..Check(short.status="wait","requote sees 39 free")
        set stock.quantityReserved=20, sc=stock.%Save()
        $$$ThrowOnError(sc)
        set quote=##class(BasketRescue.Transfer).Quote(spec,inventory)
        set other=##class(BasketRescue.Transfer).Quote(spec,inventory)
        set spec.carrierCutoffMinutes=110
        set late=##class(BasketRescue.Transfer).Confirm(quote.planId,21,spec)
        do ..Check(late.reason="cutoff-missed","read current carrier cutoff")
        set spec.carrierCutoffMinutes=120
        set late=##class(BasketRescue.Transfer).Confirm(quote.planId,31,spec)
        do ..Check(late.reason="cutoff-missed","one minute too late")
        do ..Check(##class(SC.Data.ProductInventory).uidIndexOpen(inventory).quantityReserved=20,"no rejected reservation")
        do ..Check('##class(BasketRescue.Reservation).OrderKeyIdxExists(spec.orderId),"no rejected receipt")
        set first=##class(BasketRescue.Transfer).Confirm(quote.planId,30,spec)
        do ..Check(first.status="confirmed","cutoff boundary accepted")
        do ..Check(first.quantity=40,"receipt quantity")
        do ..Check(first.reason="rescues-order","dispatch reason")
        set again=##class(BasketRescue.Transfer).Confirm(quote.planId,31,spec)
        do ..Check(again.reservationId=first.reservationId,"retry returns original receipt")
        do ..Check(again.confirmedMinute=30,"original confirmation time")
        set duplicate=##class(BasketRescue.Transfer).Confirm(other.planId,30,spec)
        do ..Check(duplicate.status="already-confirmed","alternate plan cannot reserve twice")
        // Read the database directly because this IRIS process may still hold a cached inventory object.
        &sql(SELECT quantityReserved INTO :finalReserved FROM SC_Data.ProductInventory WHERE uid=:inventory)
        do ..Check((SQLCODE=0)&&(finalReserved=60),"stock reserved exactly once")
        do ..Movements(spec.orderId,first.reservationId,inventory)
        trollback 1
        write "PASS: receipt ownership, shipment before receiving, exactly-once inventory and effective coverage",!
        write "PASS: stale stock 40->39, fresh quote, changed cutoff, boundary, replay and competing plan",!
    } catch error {
        trollback 1
        throw error
    }
}

/// Exercise retries inside the rollback fixture and verify physical balances independently.
ClassMethod Movements(order As %String, id As %String, inventory As %String)
{
    set wrong=##class(BasketRescue.Fulfillment).Post("OTHER",id,"ship")
    do ..Check(wrong.error'="","wrong order cannot post shipment")
    set early=##class(BasketRescue.Fulfillment).Post(order,id,"receive")
    do ..Check(early.error'="","reject receiving before shipment")
    set shipped=##class(BasketRescue.Fulfillment).Post(order,id,"ship")
    set replay=##class(BasketRescue.Fulfillment).Post(order,id,"ship")
    do ..Check((shipped.stage="Shipped")&&(replay.status="replayed"),"duplicate shipment")
    &sql(SELECT quantity,quantityReserved INTO :onHand,:reserved FROM SC_Data.ProductInventory WHERE uid=:inventory)
    do ..Check((onHand=20)&&(reserved=20),"deduct source only once")
    do ..Check(##class(BasketRescue.ShortageCube).Coverage(order,"BasketRescue")="Short","in transit still short")
    set r=##class(BasketRescue.Fulfillment).Post(order,id,"receive")
    set replay=##class(BasketRescue.Fulfillment).Post(order,id,"receive")
    set uid=r.destinationUID
    &sql(SELECT quantity INTO :balance FROM SC_Data.ProductInventory WHERE uid=:uid)
    do ..Check((r.stage="Received")&&(replay.status="replayed")&&(balance=r.destinationAfter),"credit destination only once")
    do ..Check(##class(BasketRescue.ShortageCube).Coverage(order,"BasketRescue")="Covered","signed stock covers order")
    do ..Check(##class(BasketRescue.Import).Inspect(order).shortages.%Size()=1,"keep original shortage snapshot")
    do ..Outbound(order,id,r)
}

/// Prove all-or-nothing consumption and one native shipment, including clock bounds and replays.
ClassMethod Outbound(order As %String, id As %String, received As %DynamicObject)
{
    set spec=##class(BasketRescue.Transfer).Config(),choc=received.destinationUID
    set early=##class(BasketRescue.Fulfillment).Post(order,id,"dispatch",spec)
    do ..Check(early.error="Complete assembly before dispatch.","dispatch requires assembly")
    set tea=##class(BasketRescue.Fulfillment).DestinationStock(order,received.toWarehouse,"BR-TEA")
    &sql(UPDATE SC_Data.ProductInventory SET quantityReserved=21 WHERE uid=:tea)
    set failed=##class(BasketRescue.Fulfillment).Post(order,id,"assemble",spec)
    do ..Check(failed.error["BR-TEA","reject shortage in second component")
    &sql(SELECT quantity INTO :leftover FROM SC_Data.ProductInventory WHERE uid=:choc)
    do ..Check(leftover=100,"rollback earlier chocolate debit")
    &sql(UPDATE SC_Data.ProductInventory SET quantityReserved=0 WHERE uid=:tea)
    set a=##class(BasketRescue.Fulfillment).Post(order,id,"assemble",spec)
    set again=##class(BasketRescue.Fulfillment).Post(order,id,"assemble",spec)
    do ..Check((a.basketsAssembled=100)&&(again.status="replayed"),"assemble once")
    &sql(SELECT quantity INTO :leftover FROM SC_Data.ProductInventory WHERE uid=:tea)
    do ..Check(leftover=20,"tea used once")
    &sql(SELECT quantity INTO :leftover FROM SC_Data.ProductInventory WHERE uid=:choc)
    do ..Check(leftover=0,"chocolate used once")
    set spec.webDispatchMinute=119
    set failed=##class(BasketRescue.Fulfillment).Post(order,id,"dispatch",spec)
    do ..Check(failed.error["precedes","cannot ship before ready")
    set spec.webDispatchMinute=121
    set failed=##class(BasketRescue.Fulfillment).Post(order,id,"dispatch",spec)
    do ..Check(failed.error["cutoff","one minute late is rejected")
    &sql(SELECT COUNT(*) INTO :count FROM SC_Data.SalesShipmentLine WHERE salesOrderId=:order)
    do ..Check(count=0,"rejected dispatches leave no shipment")
    set spec.webDispatchMinute=120
    set sent=##class(BasketRescue.Fulfillment).Post(order,id,"dispatch",spec)
    set spec.webDispatchMinute=121
    set again=##class(BasketRescue.Fulfillment).Post(order,id,"dispatch",spec)
    do ..Check((sent.stage="Dispatched")&&(again.status="replayed")&&(again.shipmentId=sent.shipmentId),"cutoff boundary and retry")
    &sql(SELECT COUNT(*),SUM(quantityShipped) INTO :count,:total FROM SC_Data.SalesShipmentLine WHERE salesOrderId=:order)
    do ..Check((count=1)&&(total=100),"one 100-basket shipment")
    write "PASS: atomic recipe debit, assembly and shipment replays, readiness and carrier cutoff",!
}

/// Include the assertion label in the error printed by the command-line test.
ClassMethod Check(ok As %Boolean, label As %String)
{
    if 'ok { throw ##class(%Exception.General).%New("Failed: "_label) }
}
}
