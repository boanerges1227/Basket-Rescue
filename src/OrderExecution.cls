/// Complete a received order under the fulfillment transaction and destination lock.
Class BasketRescue.OrderExecution Extends %RegisteredObject
{

/// Reject out-of-sequence actions. A successful posting is replayable even if the clock later changes.
ClassMethod Post(r As BasketRescue.Reservation, plan As BasketRescue.TransferPlan, action As %String, timing As %DynamicObject) As %DynamicObject
{
    set error={}
    if r.ReceivedUTC="" { set error.error="Sign for the transfer before assembling the order." quit error }
    if (action="assemble")&&(r.AssembledUTC'="") { quit r.Receipt("replayed") }
    if (action="dispatch")&&(r.DispatchedUTC'="") { quit r.Receipt("replayed") }
    if timing.clock'=plan.ScenarioClock { set error.error="Scenario clock differs from the confirmed plan." quit error }
    set order=##class(SC.Data.SalesOrder).uidIndexOpen(r.OrderKey,0)
    set line=##class(SC.Data.SalesOrderLine).uidIndexOpen(r.OrderKey_"-1",0)
    if '$isobject(order) || '$isobject(line) || (line.salesOrderId'=r.OrderKey) || (order.orderStatus'="Open") {
        set error.error="An open sales order and its basket line are required." quit error
    }
    if action="assemble" { quit ..Assemble(r,plan,line,timing) }
    quit ..Dispatch(r,plan,line,timing)
}

/// Consume the entire stored recipe using current, unreserved stock. The caller rolls back the whole batch on failure.
ClassMethod Assemble(r As BasketRescue.Reservation, plan As BasketRescue.TransferPlan, line As SC.Data.SalesOrderLine, timing As %DynamicObject) As %DynamicObject [ Private ]
{
    do ##class(BasketRescue.Import).Quantity(timing,"assemblyMinutes",0)
    set key=r.OrderKey, wh=plan.Destination, baskets=+line.quantity, error={}
    if (baskets<1)!(baskets\1'=baskets) { set error.error="Invalid basket quantity." quit error }
    set rows=##class(%SQL.Statement).%ExecDirect(,"SELECT SKU,Warehouse,PerBasket FROM BasketRescue.Component WHERE OrderKey=? ORDER BY SKU",key)
    if rows.%SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(rows.%SQLCODE,rows.%Message) }
    set count=0
    while rows.%Next() {
        set sku=rows.SKU, needed=baskets*rows.PerBasket
        if (rows.Warehouse'=wh)!(needed<1) { set error.error="Recipe does not match this warehouse." quit }
        if plan.PackingDate'="" {
            // Eligible lots share one all-or-nothing transaction with the component journal.
            // 所有合格批次与组件耗用记录使用同一个整单事务。
            set failure=##class(BasketRescue.ShelfOrder).Consume(r,needed,.remaining)
            if failure'="" { set error.error=failure quit }
        } else {
            // Use the exact signed inventory for the transferred component; initialize other demo bins only on first use.
            set uid=$select(sku=plan.SKU:r.DestinationUID,1:##class(BasketRescue.Fulfillment).DestinationStock(key,wh,sku))
            &sql(UPDATE SC_Data.ProductInventory SET quantity=quantity-:needed WHERE uid=:uid AND productId=:sku
                 AND siteLocationId=:wh AND quantityUom='Each' AND quantityReservedUom='Each'
                 AND quantity-COALESCE(quantityReserved,0)>=:needed)
            if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
            if %ROWCOUNT'=1 { set error.error="Insufficient free stock for "_sku_". Assembly requires "_needed_" units." quit }
            &sql(SELECT quantity INTO :remaining FROM SC_Data.ProductInventory WHERE uid=:uid)
            if SQLCODE'=0 { throw ##class(%Exception.General).%New("Missing debited stock") }
        }
        &sql(UPDATE BasketRescue.Component SET Consumed=:needed,OnHandAfterAssembly=:remaining WHERE OrderKey=:key AND SKU=:sku)
        if SQLCODE'=0 { throw ##class(%Exception.General).%New("Unable to record component consumption") }
        set count=count+1
    }
    if error.%IsDefined("error") { quit error }
    if 'count { set error.error="Missing basket recipe." quit error }
    set r.AssembledUTC=$zdatetime($ztimestamp,3,1,3),r.AssembledBaskets=baskets
    set r.AssemblyEndMinute=r.ArrivalMinute+timing.assemblyMinutes
    set sc=r.%Save()
    $$$ThrowOnError(sc)
    quit r.Receipt("posted")
}

/// Create one native sales shipment and line, then mark the order shipped in the same transaction.
ClassMethod Dispatch(r As BasketRescue.Reservation, plan As BasketRescue.TransferPlan, line As SC.Data.SalesOrderLine, timing As %DynamicObject) As %DynamicObject [ Private ]
{
    set error={}
    if r.AssembledUTC="" { set error.error="Complete assembly before dispatch." quit error }
    for field="webDispatchMinute","carrierCutoffMinutes","deliveryDueMinutes","lastMileMinutes" { do ##class(BasketRescue.Import).Quantity(timing,field,0) }
    set minute=timing.webDispatchMinute, cutoff=timing.carrierCutoffMinutes
    if minute<r.AssemblyEndMinute { set error.error="The dispatch time precedes assembly completion." quit error }
    if minute>cutoff { set error.error="The carrier cutoff has passed." quit error }
    if minute+timing.lastMileMinutes>timing.deliveryDueMinutes { set error.error="Dispatch would miss the delivery promise." quit error }
    if line.quantity'=r.AssembledBaskets { set error.error="The sales line quantity has changed." quit error }
    set key=r.OrderKey, uid="BR-OUT-"_r.%Id()
    // Convert scenario-local minutes, including day rollover, to the native shipment timestamp.
    set start=$zdatetimeh($piece(timing.clock," ",1,2)_":00",3), seconds=$piece(start,",",2)+(minute*60)
    set shipTime=$zdatetime(($piece(start,",",1)+(seconds\86400))_","_(seconds#86400),3)
    set ship=##class(SC.Data.SalesShipment).%New(),ship.uid=uid,ship.originLocationId=plan.Destination
    set ship.status="Shipped",ship.actualShipDate=shipTime
    set sc=ship.%Save()
    $$$ThrowOnError(sc)
    set item=##class(SC.Data.SalesShipmentLine).%New(),item.uid=uid_"-1",item.salesShipmentId=uid
    set item.lineNumber=1,item.salesOrderId=key,item.salesOrderLineId=line.uid,item.salesOrderLineNumber=line.lineNumber
    set item.productId=line.productId,item.quantityShipped=r.AssembledBaskets,item.unitOfMeasure=line.unitOfMeasure
    set sc=item.%Save()
    $$$ThrowOnError(sc)
    &sql(UPDATE SC_Data.SalesOrder SET orderStatus='Shipped' WHERE uid=:key AND orderStatus='Open')
    if SQLCODE'=0 || (%ROWCOUNT'=1) { throw ##class(%Exception.General).%New("Sales order is no longer open") }
    set r.ShipmentUID=uid,r.DispatchMinute=minute,r.CutoffAtDispatch=cutoff,r.DispatchedUTC=$zdatetime($ztimestamp,3,1,3)
    set sc=r.%Save()
    $$$ThrowOnError(sc)
    quit r.Receipt("posted")
}
}
