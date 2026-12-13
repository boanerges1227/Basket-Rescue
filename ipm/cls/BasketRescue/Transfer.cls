/// Quote transfers on the scenario clock and reserve stock in SCO when a plan is confirmed.
Class BasketRescue.Transfer Extends %RegisteredObject
{

Parameter DemoInventory = "BR-WH-B-CHOCOLATE";

/// Reload the scenario so confirmation uses the current delivery promise, cutoff and transit time.
ClassMethod Config() As %DynamicObject
{
    quit ##class(%DynamicObject).%FromJSONFile(##class(BasketRescue.Assets).DataFile("dispatch.json"))
}

/// Resolve only server-configured orders and source inventory for browser commands.
ClassMethod ForOrder(orderId As %String, Output inventory As %String) As %DynamicObject
{
    set spec=..Config(), inventory=..#DemoInventory
    if spec.orderId=orderId { quit spec }
    set routes=spec.orderRoutes
    if '$isobject(routes) { quit "" }
    set route=routes.%Get(orderId)
    if '$isobject(route) { quit "" }
    set spec.orderId=orderId, spec.fromWarehouse=route.fromWarehouse, inventory=route.inventory
    for field="toWarehouse","component","clock","scenarios","packingDate","carrierCutoffMinutes","deliveryDueMinutes","lastMileMinutes","assemblyMinutes","supplierQuantity","supplierArrivalMinutes","transferFeeCNY","webDispatchMinute","webConfirmationMinute" {
        if route.%IsDefined(field) { do spec.%Set(field,route.%Get(field)) }
    }
    if route.impactEvent="BR14-ETA" { do ##class(BasketRescue.RescueImpact).ApplyRoute(spec) }
    quit spec
}

/// Execute a local operator action for one configured order. The client only supplies a plan ID.
ClassMethod WebAction(action As %String, orderId As %String, planId As %String, decision As %String = "") As %DynamicObject
{
    if (action="ship")!(action="receive")!(action="assemble")!(action="dispatch") {
        set result=##class(BasketRescue.Fulfillment).Post(orderId,planId,action)
        // The cube reads committed stock movements. A receipt replay also retries a failed KPI refresh.
        if (action="receive")&&(result.stage="Received") {
            do ##class(BasketRescue.Demo).Refresh()
            set r=##class(BasketRescue.Reservation).%OpenId(planId,0), result=r.Receipt(result.status)
        }
        quit result
    }
    set spec=..ForOrder(orderId,.inventory), error={}
    if '$isobject(spec) { set error.error="No configured transfer route." quit error }
    if action="confirm" {
        if planId'?1.18N { set error.error="Invalid plan ID." quit error }
        set plan=##class(BasketRescue.TransferPlan).%OpenId(planId,0)
        if '$isobject(plan) { set error.error="Unknown plan for this order." quit error }
        if (plan.OrderKey'=orderId) || (plan.InventoryUID'=inventory) { set error.error="Unknown plan for this order." quit error }
        if plan.RescueDecisionKey'=decision { set error.error="Quote belongs to a different decision." quit error }
        set plan=""
        quit ..Confirm(planId,spec.webConfirmationMinute,spec)
    }
    if action'="quote" { set error.error="Unknown action." quit error }
    set receipt=##class(BasketRescue.Reservation).OrderKeyIdxOpen(orderId,0)
    if $isobject(receipt) { quit receipt.Receipt("already-confirmed") }
    if '##class(SC.Data.ProductInventory).uidIndexExists(inventory) { set error.error="Initialize source stock before quoting." quit error }
    // A decision-bound quote requires the selected order and an unchanged input snapshot.
    if decision'="" {
        set check=##class(BasketRescue.RescueDecision).Check(decision,orderId)
        if ('check.current)||(spec.impactVersion'=check.version) { quit {"status":"requote","reason":"decision-changed"} }
        set spec.rescueVersion=check.version,spec.rescueDecision=decision,spec.rescueComponents=check.components
    }
    quit ..Quote(spec,inventory)
}

/// Find the route by its scenario ID, independent of its position in the JSON array.
ClassMethod Route(spec As %DynamicObject) As %DynamicObject [ Private ]
{
    set iter=spec.scenarios.%GetIterator(), route=""
    while iter.%GetNext(.i,.entry) { if entry.id="on-time" { set route=entry quit } }
    if '$isobject(route) { throw ##class(%Exception.General).%New("Missing on-time route") }
    quit route
}

/// Create the demo inventory on first use and preserve subsequent stock and reservation changes.
ClassMethod Seed(spec As %DynamicObject, inventory As %String)
{
    lock +^BasketRescueSeed(inventory):10
    if '$test { throw ##class(%Exception.General).%New("Inventory initialization busy") }
    try {
        if '##class(SC.Data.ProductInventory).uidIndexExists(inventory) {
            set route=..Route(spec), stock=##class(SC.Data.ProductInventory).%New()
            set stock.uid=inventory, stock.siteLocationId=spec.fromWarehouse, stock.productId=spec.component
            set stock.quantity=route.onHand, stock.quantityReserved=route.reserved
            set stock.quantityUom="Each", stock.quantityReservedUom="Each"
            set sc=stock.%Save()
            $$$ThrowOnError(sc)
        }
    } catch error {
        lock -^BasketRescueSeed(inventory)
        throw error
    }
    lock -^BasketRescueSeed(inventory)
}

/// Read the inventory record for this warehouse and SKU. A missing record invalidates the quote.
ClassMethod Stock(inventory As %String, spec As %DynamicObject) As %DynamicObject [ Private ]
{
    set wh=spec.fromWarehouse,sku=spec.component
    &sql(SELECT quantity,quantityReserved,lastUpdatedTime,lotNumber,expirationDate
         INTO :onHand,:reserved,:updated,:lot,:expiry FROM SC_Data.ProductInventory
         WHERE uid=:inventory AND siteLocationId=:wh AND productId=:sku AND quantityUom='Each' AND quantityReservedUom='Each')
    if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
    if SQLCODE=100 { quit "" }
    set stock={},stock.onHand=+onHand,stock.reserved=+reserved,stock.stamp=updated,stock.lotId=lot,stock.expiry=expiry
    set stock.free=stock.onHand-stock.reserved
    if spec.packingDate'="" {
        set reason=##class(BasketRescue.CrunchCoLots).Eligibility(stock.expiry,spec.packingDate,stock.onHand,stock.reserved,"Each","Each",.free)
        if (reason'="")||(stock.lotId="") { set stock.free=0 }
    }
    if spec.%IsDefined("impactEligibleFree"),spec.impactEligibleFree<stock.free { set stock.free=spec.impactEligibleFree }
    quit stock
}

/// Bound the lot order's browser examples by current donor eligibility. Preserve the illustrative route timing.
ClassMethod PreviewRoutes(spec As %DynamicObject, inventory As %String)
{
    if (spec.packingDate="")&&(spec.impactEvent="") { quit }
    set stock=..Stock(inventory,spec),free=$select($isobject(stock):stock.free,1:0)
    set iter=spec.scenarios.%GetIterator()
    while iter.%GetNext(.i,.route) {
        if (route.id="on-time")&&$isobject(stock) { set route.onHand=stock.onHand,route.reserved=stock.reserved }
        set route.eligibleFree=free
    }
}

/// Restrict a decision-bound quote to the local and inbound units actually allocated to this order.
/// An earlier order may already own some of the shared stock in the same frozen strategy.
ClassMethod DecisionInputs(spec As %DynamicObject) As %DynamicObject [ Private ]
{
    if '$isobject(spec.rescueComponents) { quit ##class(BasketRescue.RescueImpact).Inspect(spec.orderId) }
    set snapshot=##class(BasketRescue.Import).Inspect(spec.orderId),gaps=[],it=spec.rescueComponents.%GetIterator()
    while it.%GetNext(.i,.part) {
        set row={},row.sku=part.sku,row.warehouse=spec.toWarehouse,row.required=part.required
        set row.available=part.fromLocal+part.fromReserved,row.missing=row.required-row.available
        if row.sku=spec.component { set spec.supplierQuantity=part.fromSupplier }
        if row.missing>0 { do gaps.%Push(row) }
    }
    set snapshot.shortages=gaps
    quit snapshot
}

/// Quote against the saved order, recipe and current source inventory. Issue a plan ID only if the transfer saves the whole order.
ClassMethod Quote(spec As %DynamicObject, inventory As %String) As %DynamicObject
{
    // Capture the version for confirmation alongside the physical stock used to calculate the quote.
    set version=spec.rescueVersion
    if (spec.impactEvent="BR14-ETA")&&(version="") { set version=spec.impactVersion }
    set stock=..Stock(inventory,spec)
    if '$isobject(stock) { throw ##class(%Exception.General).%New("Missing source inventory") }
    set route=..Route(spec), route.onHand=stock.onHand, route.reserved=stock.reserved,route.eligibleFree=stock.free
    set stamp=""
    if spec.packingDate'="" {
        set anchor=##class(BasketRescue.ShelfOrder).OrderIdxOpen(spec.orderId,0)
        if '$isobject(anchor) || (anchor.PackingDate'=spec.packingDate) || (anchor.PackingDate'=$piece(spec.clock," ",1)) {
            throw ##class(%Exception.General).%New("Route differs from the frozen packing date")
        }
    }
    if spec.packingDate'="" { set snapshot=##class(BasketRescue.ShelfOrder).Inspect(spec.orderId,.stamp) }
    elseif spec.impactEvent="BR14-ETA" { set snapshot=..DecisionInputs(spec) }
    else { set snapshot=##class(BasketRescue.Import).Inspect(spec.orderId) }
    set comparison=##class(BasketRescue.Dispatch).Compare(snapshot,spec,route)
    set result={}, result.status=comparison.recommendation, result.reason=comparison.reason
    set result.available=stock.free, result.freightCNY=comparison.transfer.freightCNY
    if comparison.recommendation="transfer" {
        set plan=##class(BasketRescue.TransferPlan).%New()
        set plan.RescueVersion=version,plan.RescueDecisionKey=spec.rescueDecision,plan.InventoryUID=inventory, plan.OrderKey=spec.orderId, plan.ScenarioClock=spec.clock
        set plan.SourceWarehouse=spec.fromWarehouse, plan.Destination=spec.toWarehouse, plan.SKU=spec.component
        set plan.OnHand=stock.onHand, plan.Reserved=stock.reserved, plan.StockTimestamp=stock.stamp
        if spec.packingDate'="" { set plan.PackingDate=spec.packingDate,plan.DestinationStamp=stamp,plan.SourceExpiry=stock.expiry,plan.SourceLot=stock.lotId }
        if spec.impactEvent="BR14-ETA" { set plan.SourceLot=stock.lotId,plan.SourceExpiry=stock.expiry }
        set plan.Quantity=comparison.transfer.proposedBoxes, plan.Fee=comparison.transfer.freightCNY
        set sc=plan.%Save()
        $$$ThrowOnError(sc)
        set result.status="quoted", result.planId=plan.%Id(), result.quantity=plan.Quantity
        set result.latestDepartureMinute=comparison.latestDepartureMinutes
    }
    quit result
}

/// Serialize confirmations per order and commit the reservation and receipt together. On error, roll back this operation.
ClassMethod Confirm(planId As %Integer, minute As %Integer, spec As %DynamicObject) As %DynamicObject
{
    if (minute'?1.7N) { throw ##class(%Exception.General).%New("Expected nonnegative scenario minutes") }
    set plan=##class(BasketRescue.TransferPlan).%OpenId(planId,0)
    if '$isobject(plan) { throw ##class(%Exception.General).%New("Unknown transfer plan") }
    set key=plan.OrderKey, plan=""
    lock +^BasketRescueConfirm(key):10
    if '$test { throw ##class(%Exception.General).%New("Order confirmation busy; retry") }
    tstart
    try {
        set result=..Apply(planId,minute,spec,key)
        tcommit
    } catch error {
        trollback 1
        lock -^BasketRescueConfirm(key)
        throw error
    }
    lock -^BasketRescueConfirm(key)
    quit result
}

/// Return an existing receipt before checking the quote. The conditional update prevents competing orders from claiming the same stock.
ClassMethod Apply(planId As %Integer, minute As %Integer, spec As %DynamicObject, key As %String) As %DynamicObject [ Private ]
{
    set receipt=##class(BasketRescue.Reservation).OrderKeyIdxOpen(key)
    if $isobject(receipt) { quit receipt.Receipt($select(receipt.PlanId=planId:"replayed",1:"already-confirmed")) }
    set plan=##class(BasketRescue.TransferPlan).%OpenId(planId)
    set result={}, result.status="requote", result.planId=planId
    set result.message="Recalculate the dispatch plan before confirming."
    if (key'=spec.orderId)!(plan.ScenarioClock'=spec.clock)!(plan.SourceWarehouse'=spec.fromWarehouse)!(plan.Destination'=spec.toWarehouse)!(plan.SKU'=spec.component)!(plan.PackingDate'=spec.packingDate) {
        set result.reason="route-changed" quit result
    }
    if plan.RescueDecisionKey'="" {
        set check=##class(BasketRescue.RescueDecision).Check(plan.RescueDecisionKey,key)
        if 'check.current { set result.reason="decision-changed" quit result }
        set spec.rescueComponents=check.components
    } elseif plan.RescueVersion'="",plan.RescueVersion'=##class(BasketRescue.RescueDecision).Version() {
        set result.reason="decision-changed" quit result
    }
    set inv=plan.InventoryUID, stock=..Stock(inv,spec)
    if $isobject(stock) { set result.available=stock.free }
    if plan.Invalidated { set result.reason="stock-changed" quit result }
    if '$isobject(stock) || ((plan.PackingDate'="")&&((stock.expiry'=plan.SourceExpiry)||(stock.lotId'=plan.SourceLot))) || (stock.onHand'=plan.OnHand) || (stock.reserved'=plan.Reserved) || (stock.stamp'=plan.StockTimestamp) {
        set plan.Invalidated=1, sc=plan.%Save()
        $$$ThrowOnError(sc)
        set result.reason="stock-changed" quit result
    }
    set route=..Route(spec), route.onHand=stock.onHand, route.reserved=stock.reserved,route.eligibleFree=stock.free
    if plan.PackingDate'="" {
        set snapshot=##class(BasketRescue.ShelfOrder).Inspect(key,.destStamp)
        if destStamp'=plan.DestinationStamp {
            set plan.Invalidated=1
            $$$ThrowOnError(plan.%Save())
            set result.reason="stock-changed" quit result
        }
    } elseif spec.impactEvent="BR14-ETA" { set snapshot=..DecisionInputs(spec) }
    else { set snapshot=##class(BasketRescue.Import).Inspect(key) }
    set comparison=##class(BasketRescue.Dispatch).Compare(snapshot,spec,route)
    set result.latestDepartureMinute=comparison.latestDepartureMinutes
    if minute>comparison.latestDepartureMinutes { set result.reason="cutoff-missed" quit result }
    if (comparison.recommendation'="transfer")!(comparison.transfer.proposedBoxes'=plan.Quantity)!(comparison.transfer.freightCNY'=plan.Fee) {
        set result.reason="plan-changed" quit result
    }

    // Increase the reserved quantity atomically. On-hand stock changes when the goods ship.
    set amount=plan.Quantity, onHand=plan.OnHand, reserved=plan.Reserved, wh=plan.SourceWarehouse, sku=plan.SKU, stamp=plan.StockTimestamp
    set shelf=+((plan.PackingDate'="")||(plan.RescueVersion'="")),lot=plan.SourceLot,expiry=plan.SourceExpiry
    &sql(UPDATE SC_Data.ProductInventory SET quantityReserved=quantityReserved+:amount
         WHERE uid=:inv AND siteLocationId=:wh AND productId=:sku AND quantityUom='Each' AND quantityReservedUom='Each'
           AND quantity=:onHand AND quantityReserved=:reserved AND quantity-quantityReserved>=:amount
           AND COALESCE(lastUpdatedTime,'')=:stamp AND (:shelf=0 OR (lotNumber=:lot AND expirationDate=CAST(NULLIF(:expiry,'') AS TIMESTAMP))))
    if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
    if %ROWCOUNT'=1 {
        set plan.Invalidated=1, sc=plan.%Save()
        $$$ThrowOnError(sc)
        set result.reason="stock-changed" quit result
    }
    set receipt=##class(BasketRescue.Reservation).%New(), receipt.OrderKey=key, receipt.PlanId=planId
    set receipt.Quantity=amount, receipt.ReservedBefore=reserved, receipt.ReservedAfter=reserved+amount
    set receipt.ConfirmedMinute=minute, receipt.LatestDeparture=comparison.latestDepartureMinutes
    set receipt.ArrivalMinute=minute+route.transitMinutes, receipt.RecordedUTC=$zdatetime($ztimestamp,3)
    set receipt.Reason=comparison.reason
    set receipt.Note="Waiting covers "_comparison.wait.readyBaskets_" of "_snapshot.basketsOrdered_" baskets on time. Transfer covers all "_comparison.transfer.readyBaskets_" baskets. Arrival minute "_receipt.ArrivalMinute_", ready to ship minute "_(receipt.ArrivalMinute+spec.assemblyMinutes)_", carrier cutoff minute "_spec.carrierCutoffMinutes_". Incremental freight CNY "_plan.Fee_"."
    set sc=receipt.%Save()
    $$$ThrowOnError(sc)
    // Freeze the alternatives and decision alongside the committed reservation.
    do ##class(BasketRescue.Lifecycle).Freeze(key,spec,snapshot,comparison,stock,receipt)
    quit receipt.Receipt("confirmed")
}
}
