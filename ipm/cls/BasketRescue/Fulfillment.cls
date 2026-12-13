/// Post physical inventory movements against one previously confirmed reservation.
Class BasketRescue.Fulfillment Extends %RegisteredObject
{

/// Serialize postings at a destination because different recipes can consume the same stock.
ClassMethod Post(order As %String, id As %String, action As %String, timing As %DynamicObject = "") As %DynamicObject
{
    set error={}
    if (id'?1.18N) || '$listfind($listbuild("ship","receive","assemble","dispatch"),action) { set error.error="Invalid receipt action." quit error }
    &sql(SELECT PlanId INTO :planId FROM BasketRescue.Reservation WHERE ID=:id AND OrderKey=:order)
    if SQLCODE=100 { set error.error="Receipt not found for this order." quit error }
    if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
    set plan=##class(BasketRescue.TransferPlan).%OpenId(planId,0)
    set wh=plan.Destination, sku=plan.SKU
    lock +^BasketRescueMovement(wh):10
    if '$test { throw ##class(%Exception.General).%New("Transfer posting busy") }
    tstart
    try {
        set receipt=##class(BasketRescue.Reservation).%OpenId(id)
        if (action="assemble")!(action="dispatch") {
            if '$isobject(timing) { set timing=##class(BasketRescue.Transfer).ForOrder(order,.inventory) }
            if '$isobject(timing) { set timing=##class(BasketRescue.Transfer).Config() }
            set result=##class(BasketRescue.OrderExecution).Post(receipt,plan,action,timing)
        } else {
            set result=..Apply(receipt,plan,action)
        }
        // A later recipe row can fail after earlier materials have been debited.
        if result.%IsDefined("error") { trollback 1 }
        else {
            // Record the operator in the same transaction as the native posting and retain the original actor on retries.
            if result.status="posted" { do ##class(BasketRescue.Lifecycle).RecordActor(order,action) }
            tcommit
        }
    } catch problem {
        trollback 1
        lock -^BasketRescueMovement(wh)
        throw problem
    }
    lock -^BasketRescueMovement(wh)
    quit result
}

/// Commit each stock change with its timestamp. Replays return the same movement evidence.
ClassMethod Apply(r As BasketRescue.Reservation, p As BasketRescue.TransferPlan, action As %String) As %DynamicObject [ Private ]
{
    set error={}, amount=r.Quantity, wh=p.SourceWarehouse, sku=p.SKU, uid=p.InventoryUID
    set shelf=+(p.PackingDate'=""),lot=p.SourceLot,expiry=p.SourceExpiry
    if action="ship" {
        set checkLot=shelf||(p.RescueVersion'="")
        if r.ShippedUTC'="" { quit r.Receipt("replayed") }
        &sql(UPDATE SC_Data.ProductInventory SET quantity=quantity-:amount,quantityReserved=quantityReserved-:amount
             WHERE uid=:uid AND siteLocationId=:wh AND productId=:sku AND quantity>=:amount
             AND quantityReserved>=:amount AND quantityUom='Each' AND quantityReservedUom='Each'
             AND (:checkLot=0 OR (lotNumber=:lot AND expirationDate=CAST(NULLIF(:expiry,'') AS TIMESTAMP))))
        if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
        if %ROWCOUNT'=1 { set error.error="Reserved source stock is insufficient for shipment." quit error }
        &sql(SELECT quantity,quantityReserved INTO :remaining,:reserved FROM SC_Data.ProductInventory WHERE uid=:uid)
        if SQLCODE'=0 { throw ##class(%Exception.General).%New("Missing updated source stock") }
        set r.SourceAfter=remaining, r.SourceReservedAfter=reserved, r.ShippedUTC=$zdatetime($ztimestamp,3,1,3)
        set issue=##class(BasketRescue.Demo).FindOpenIssue(r.OrderKey)
        if $isobject(issue) { set r.IssueUID=issue.uid }
    } else {
        if r.ShippedUTC="" { set error.error="Ship this reservation before signing for delivery." quit error }
        if r.ReceivedUTC'="" { quit r.Receipt("replayed") }
        set wh=p.Destination
        if shelf {
            // Credit the dedicated receiving lot with the exact batch and expiry on the confirmed shipment.
            set scenario=##class(BasketRescue.ShelfOrder).OrderIdxOpen(r.OrderKey,0),uid=scenario.ReceivingUID
            &sql(UPDATE SC_Data.ProductInventory SET quantity=quantity+:amount,lotNumber=:lot,expirationDate=:expiry
                 WHERE uid=:uid AND siteLocationId=:wh AND productId=:sku AND quantityUom='Each'
                 AND quantity=0 AND COALESCE(quantityReserved,0)=0)
        } else {
            set uid=..DestinationStock(r.OrderKey,wh,sku)
            &sql(UPDATE SC_Data.ProductInventory SET quantity=quantity+:amount WHERE uid=:uid
                 AND siteLocationId=:wh AND productId=:sku AND quantityUom='Each')
        }
        if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
        if %ROWCOUNT'=1 { throw ##class(%Exception.General).%New("Destination stock does not match receipt") }
        &sql(SELECT quantity INTO :balance FROM SC_Data.ProductInventory WHERE uid=:uid)
        if SQLCODE'=0 { throw ##class(%Exception.General).%New("Missing updated destination stock") }
        set r.DestinationAfter=balance, r.DestinationUID=uid, r.ReceivedUTC=$zdatetime($ztimestamp,3,1,3)
    }
    set sc=r.%Save()
    $$$ThrowOnError(sc)
    quit r.Receipt("posted")
}

/// Reuse the destination's native stock. Bootstrap its first single-bin balance from the order snapshot.
ClassMethod DestinationStock(order As %String, wh As %String, sku As %String) As %String
{
    &sql(SELECT COUNT(*),MIN(uid) INTO :count,:uid FROM SC_Data.ProductInventory WHERE siteLocationId=:wh AND productId=:sku)
    if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
    if count=1 { quit uid }
    if count>1 { throw ##class(%Exception.General).%New("Destination has multiple stock records") }
    set component=##class(BasketRescue.Component).OrderSKUOpen(order,sku,0)
    if '$isobject(component) || (component.Warehouse'=wh) { throw ##class(%Exception.General).%New("Missing opening balance for destination") }
    set stock=##class(SC.Data.ProductInventory).%New(), uid=wh_":"_sku
    set stock.uid=uid, stock.siteLocationId=wh, stock.productId=sku, stock.quantity=component.Available
    set stock.quantityReserved=0, stock.quantityUom="Each", stock.quantityReservedUom="Each"
    set sc=stock.%Save()
    $$$ThrowOnError(sc)
    quit uid
}
}
