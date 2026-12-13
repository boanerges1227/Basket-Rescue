/// Compare waiting with one warehouse transfer using the same order snapshot.
Class BasketRescue.Dispatch Extends %RegisteredObject
{

/// Read the order and recipe once so every route starts from the same quantities.
ClassMethod Run(file As %String = "")
{
    if file="" { set file=##class(BasketRescue.Assets).DataFile("dispatch.json") }
    set spec = ##class(%DynamicObject).%FromJSONFile(file)
    set snapshot = ##class(BasketRescue.Import).Inspect(spec.orderId)
    set result = {}, result.orderId = snapshot.orderId, result.basketsOrdered = snapshot.basketsOrdered
    set result.scenarioStart = spec.clock, result.component = spec.component
    set result.fromWarehouse = spec.fromWarehouse, result.toWarehouse = spec.toWarehouse
    set result.assemblyMinutes = spec.assemblyMinutes, result.carrierCutoffMinutes = spec.carrierCutoffMinutes
    set result.supplierQuantity = spec.supplierQuantity, result.supplierArrivalMinutes = spec.supplierArrivalMinutes
    set result.deliveryDueMinutes = spec.deliveryDueMinutes, result.lastMileMinutes = spec.lastMileMinutes
    set result.scenarios = []
    set routes = spec.scenarios.%GetIterator()
    while routes.%GetNext(.i,.route) {
        do result.scenarios.%Push(..Compare(snapshot,spec,route))
    }
    write !,result.%ToJSON(),!
}

/// Use minutes since the planning start. Rank options by whole orders delivered on time, then by additional freight.
ClassMethod Compare(snapshot As %DynamicObject, spec As %DynamicObject, route As %DynamicObject) As %DynamicObject
{
    for key="carrierCutoffMinutes","deliveryDueMinutes","lastMileMinutes","assemblyMinutes","supplierQuantity","supplierArrivalMinutes","transferFeeCNY" {
        do ##class(BasketRescue.Import).Quantity(spec,key,0)
    }
    for key="onHand","reserved","transitMinutes" { do ##class(BasketRescue.Import).Quantity(route,key,0) }
    if (spec.orderId'=snapshot.orderId)!(spec.component="")!(spec.fromWarehouse="")!(spec.toWarehouse="")!(spec.fromWarehouse=spec.toWarehouse) {
        throw ##class(%Exception.General).%New("Invalid order or warehouse route")
    }
    if route.reserved>route.onHand { throw ##class(%Exception.General).%New("Reserved quantity exceeds donor stock") }

    // Work back from the earlier of the carrier cutoff and the latest departure allowed by the delivery promise, allowing time for assembly.
    set deliveryShipBy = spec.deliveryDueMinutes - spec.lastMileMinutes
    set shipBy = $select(spec.carrierCutoffMinutes<deliveryShipBy:spec.carrierCutoffMinutes,1:deliveryShipBy)
    set assembleBy = shipBy - spec.assemblyMinutes
    set inbound = $select(spec.supplierArrivalMinutes<=assembleBy:spec.supplierQuantity,1:0)
    set gap = 0, gaps = snapshot.shortages.%GetIterator()
    while gaps.%GetNext(.i,.item) {
        if item.warehouse'=spec.toWarehouse { throw ##class(%Exception.General).%New("Route does not reach order warehouse") }
        if item.sku=spec.component { set gap = item.missing }
    }

    // Keep existing reservations at the source and move only the shortfall left after timely supplier receipts.
    set needed = $select(gap>inbound:gap-inbound,1:0)
    set free = route.onHand - route.reserved
    // A physically free donor lot must also qualify on the frozen packing day.
    if route.%IsDefined("eligibleFree") && (route.eligibleFree<free) { set free=route.eligibleFree }
    set move = $select(free<needed:free,1:needed)
    set arrived = $select(route.transitMinutes<=assembleBy:move,1:0)
    set result = {}, result.scenario = route.id, result.latestAssemblyMinutes = assembleBy
    set result.latestDepartureMinutes = assembleBy - route.transitMinutes
    set result.wait = ..Outcome(snapshot,spec.component,inbound,assembleBy,0)
    // Charge per-unit freight on the transferred quantity. Fixed charges apply only when goods move.
    set fee=0
    if move>0 { set fee=spec.transferFeeCNY+(move*spec.transferUnitFreightCNY) }
    set result.transfer = ..Outcome(snapshot,spec.component,inbound+arrived,assembleBy,fee)
    set result.transfer.freeAtB = free, result.transfer.proposedBoxes = move
    set result.transfer.arrivalMinutes = route.transitMinutes, result.transfer.boxesInTime = arrived

    set result.recommendation = "wait"
    if result.transfer.onTimeOrders>result.wait.onTimeOrders {
        set result.recommendation = "transfer", result.reason = "rescues-order"
    } elseif result.wait.onTimeOrders {
        set result.reason = "wait-sufficient"
    } elseif (move>0)&&(route.transitMinutes>assembleBy) {
        set result.reason = "late-transfer"
    } else {
        set result.reason = "insufficient-quantity"
    }
    quit result
}

/// For each short component, divide available units by units per basket. The smallest capacity limits the order.
ClassMethod Outcome(snapshot As %DynamicObject, sku As %String, extra As %Integer, assembleBy As %Integer, fee As %Integer) As %DynamicObject [ Private ]
{
    set ordered = snapshot.basketsOrdered, ready = ordered, gaps = snapshot.shortages.%GetIterator()
    while gaps.%GetNext(.i,.item) {
        set available = item.available + $select(item.sku=sku:extra,1:0)
        set perBasket = item.required / ordered
        set capacity = available \ perBasket
        if capacity<ready { set ready = capacity }
    }
    if assembleBy<0 { set ready = 0 }
    set plan = {}, plan.readyBaskets = ready, plan.onTimeOrders = +(ready=ordered), plan.freightCNY = fee
    quit plan
}
}
