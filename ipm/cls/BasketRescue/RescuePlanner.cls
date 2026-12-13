/// Compare two order sequences against one eligible-stock and ETA snapshot, retaining per-component sources and shortages.
Class BasketRescue.RescuePlanner Extends %RegisteredObject
{

/// Prefer the eligible candidate with the most whole orders, then the least freight, then the smallest strategy ID.
ClassMethod Compare(spec As %DynamicObject, budget As %String = "", pinned As %String = "") As %DynamicObject
{
    do ##class(BasketRescue.AllocationSchema).Validate(spec,1)
    if (budget'="")&&('$match(budget,"^[0-9]{1,12}([.][0-9]{1,2})?$")) { do ##class(BasketRescue.AllocationSchema).Fail("Expected a nonnegative freight budget in CNY") }
    do ##class(BasketRescue.AllocationNetwork).Init(spec,.initial)
    set iter=spec.orders.%GetIterator()
    while iter.%GetNext(.idx,.order) {
        set id=order.orderId,recipe=spec.recipes.%Get(order.basketType)
        set byPromise=order.promisedMinute-order.deliveryMinutes
        set deadline=$select(byPromise<order.carrierCutoffMinute:byPromise,1:order.carrierCutoffMinute)-order.assemblyMinutes
        set evidence(id)=..Inputs(spec,order,recipe,deadline,.initial)
        set inputs=evidence(id)
        // Keep the baseline priority tie-break. Break equal shared-demand ratios by deadline and order ID.
        set queue("deadline",$select(id=pinned:-1,1:0),deadline,-order.priority,id)=order
        set queue("whole-orders",$select(id=pinned:-1,1:inputs.ratio),deadline,0,id)=order
    }
    set result={"candidates":[],"recommended":""},best=""
    for strategy="deadline","whole-orders" {
        set plan=..Project(spec,strategy,.queue,.evidence,.initial,budget,pinned)
        do result.candidates.%Push(plan)
        if 'plan.eligible { continue }
        if '$isobject(best) { set best=plan }
        elseif (plan.wholeOrders>best.wholeOrders)||((plan.wholeOrders=best.wholeOrders)&&(plan.freightCNY<best.freightCNY)) { set best=plan }
    }
    if $isobject(best) { set result.recommended=best.strategy }
    quit result
}

/// Describe the SKU, arrival time and ownership of a source. Shared units can be claimed by other orders.
ClassMethod Source(kind As %String, source As %String, sku As %String, units As %Numeric, minute As %Integer, shared As %Boolean, route As %String = "") As %DynamicObject [ Private ]
{
    set row={},row.kind=kind,row.source=source,row.sku=sku,row.units=units,row.arrivalMinute=minute
    do row.%Set("shared",shared,"boolean")
    if route'="" { set row.routeId=route }
    quit row
}

/// Compute each order's maximum net-demand ratio across SKUs and record eligible sources before any candidate spends stock.
ClassMethod Inputs(spec As %DynamicObject, order As %DynamicObject, recipe As %DynamicObject, deadline As %Integer, ByRef initial) As %DynamicObject [ Private ]
{
    set out={"own":{},"minutes":{},"available":{},"ratio":0},id=order.orderId
    set own={},minutes={},limit="",event=spec.event
    if spec.%IsDefined("reservations") && spec.reservations.%IsDefined(id) { set own=spec.reservations.%Get(id) }
    if spec.%IsDefined("reservationMinutes") && spec.reservationMinutes.%IsDefined(id) { set minutes=spec.reservationMinutes.%Get(id) }
    if spec.%IsDefined("inboundAllocations") { set limit=+spec.inboundAllocations.%Get(id) }
    set out.supplierLimit=limit,out.deadline=deadline,parts=recipe.%GetIterator()
    while parts.%GetNext(.sku,.per) {
        set sources=[],reserved=+own.%Get(sku),minute=+minutes.%Get(sku)
        if minute>deadline { set reserved=0 }
        if reserved {
            do out.own.%Set(sku,reserved),out.minutes.%Set(sku,minute)
            do sources.%Push(..Source("reserved",id,sku,reserved,minute,0))
        }
        set local=$select(deadline<0:0,1:spec.stock.%Get(sku)),inbound=0
        if local { do sources.%Push(..Source("local",spec.destination,sku,local,0,1)) }
        if (sku=event.sku)&&(event.revisedMinute<=deadline) {
            set inbound=$select(limit="":event.quantity,1:limit)
            if inbound { do sources.%Push(..Source("supplier",event.eventId,sku,inbound,event.revisedMinute,limit="")) }
        }
        set laneId=""
        for {
            set laneId=$order(initial("lane",laneId)) quit:laneId=""
            set lane=initial("lane",laneId),source=$list(lane,1),arrival=$list(lane,2),qty=$get(initial("balance",source,sku))
            if (qty>0)&&(arrival<=deadline) { do sources.%Push(..Source("transfer",source,sku,qty,arrival,1,laneId)) }
        }
        do out.available.%Set(sku,sources)
        set ownInbound=$select(limit="":0,1:inbound)
        set shared=local+(inbound-ownInbound)+##class(BasketRescue.AllocationNetwork).Available(sku,deadline,.initial)
        set needed=(per*order.baskets)-reserved-ownInbound
        // A fully covered order needs no shared stock. Unmet demand with a zero denominator sorts after every finite ratio.
        set ratio=$select(needed<=0:0,shared>0:needed/shared,1:10000000000000)
        if ratio>out.ratio { set out.ratio=ratio }
    }
    quit out
}

/// Read the numeric queue in protected-order, demand-ratio, deadline, priority and order-ID sequence.
ClassMethod Ordered(strategy As %String, ByRef queue) As %DynamicArray [ Private ]
{
    set orders=[],rank=""
    for {
        set rank=$order(queue(strategy,rank)) quit:rank=""
        set deadline=""
        for {
            set deadline=$order(queue(strategy,rank,deadline)) quit:deadline=""
            set priority=""
            for {
                set priority=$order(queue(strategy,rank,deadline,priority)) quit:priority=""
                set id=""
                for {
                    set id=$order(queue(strategy,rank,deadline,priority,id)) quit:id=""
                    do orders.%Push(queue(strategy,rank,deadline,priority,id))
                }
            }
        }
    }
    quit orders
}

/// Copy balances per candidate and use the same whole-order allocator and route costing for both queues.
ClassMethod Project(spec As %DynamicObject, strategy As %String, ByRef queue, ByRef evidence, ByRef initial, budget As %String, pinned As %String) As %DynamicObject [ Private ]
{
    set plan={"wholeOrders":0,"onTimeBaskets":0,"transferUnits":0,"freightCNY":0,"orders":[]},plan.strategy=strategy
    merge state=initial
    set iter=spec.stock.%GetIterator()
    while iter.%GetNext(.sku,.qty) { set local(sku)=qty }
    set event=spec.event,inbound(event.sku)=event.quantity,arrival=spec.route.departureMinute+spec.route.transitMinutes
    set orders=..Ordered(strategy,.queue),iter=orders.%GetIterator(),pinnedRow=""
    while iter.%GetNext(.idx,.order) {
        set id=order.orderId,inputs=evidence(id),deadline=inputs.deadline,recipe=spec.recipes.%Get(order.basketType)
        set row=##class(BasketRescue.Allocation).Allocate(order,recipe,deadline,event.revisedMinute,arrival,.local,.inbound,.donor,.taken,1,.state,inputs.own,inputs.supplierLimit)
        do ..Explain(spec,row,inputs)
        do plan.orders.%Push(row)
        if id=pinned { set pinnedRow=row }
        if row.fulfilled {
            set plan.wholeOrders=plan.wholeOrders+1,plan.onTimeBaskets=plan.onTimeBaskets+row.baskets,plan.transferUnits=plan.transferUnits+taken
        }
    }
    do ##class(BasketRescue.AllocationNetwork).Finish(plan,.state)
    set over=(budget'="")&&(plan.freightCNY>budget),missed=0,plan.reason="",plan.pinnedOrderId=pinned,plan.pinnedReason=""
    if pinned'="" {
        if '$isobject(pinnedRow) { set missed=1,plan.pinnedReason="Order is absent from this snapshot." }
        elseif 'pinnedRow.fulfilled { set missed=1,plan.pinnedReason=pinnedRow.reason }
        if missed { set plan.reason=pinned_": "_plan.pinnedReason }
    }
    if budget'="" { set plan.budgetCNY=+budget }
    if over { set plan.reason=plan.reason_$select(missed:" ",1:"")_"Freight "_plan.freightCNY_" CNY exceeds budget "_budget_" CNY." }
    set plan.reasonCode=$select(missed&&over:"pinned-budget",missed:"pinned",over:"budget",1:"eligible")
    do plan.%Set("eligible",('missed)&&('over)&&(plan.orders.%Size()>0),"boolean")
    if plan.orders.%Size()=0 {
        if pinned="" { set plan.reasonCode="empty",plan.reason="No verified outstanding orders in this snapshot." }
    }
    quit plan
}

/// Record each source used. Readiness is the last required arrival, or null when the order cannot be completed.
ClassMethod Explain(spec As %DynamicObject, row As %DynamicObject, inputs As %DynamicObject) [ Private ]
{
    set row.reasonCode=$select(row.fulfilled:"complete",row.latestAssemblyMinute<0:"deadline",1:"shortage"),ready=0
    set iter=row.components.%GetIterator()
    while iter.%GetNext(.idx,.part) {
        set sku=part.sku,sources=[],part.sources=sources,part.availableSources=inputs.available.%Get(sku)
        if part.fromReserved { do sources.%Push(..Source("reserved",row.orderId,sku,part.fromReserved,+inputs.minutes.%Get(sku),0)) }
        if part.fromLocal { do sources.%Push(..Source("local",spec.destination,sku,part.fromLocal,0,1)) }
        if part.fromSupplier { do sources.%Push(..Source("supplier",spec.event.eventId,sku,part.fromSupplier,spec.event.revisedMinute,inputs.supplierLimit="")) }
        set legs=part.transfers.%GetIterator()
        while legs.%GetNext(.i,.leg) { do sources.%Push(..Source("transfer",leg.source,sku,leg.units,leg.arrivalMinute,1,leg.routeId)) }
        set used=sources.%GetIterator()
        while used.%GetNext(.i,.source) { if source.arrivalMinute>ready { set ready=source.arrivalMinute } }
    }
    if row.fulfilled { set row.readyMinute=ready }
    else { do row.%Set("readyMinute","","null") }
}

/// Load the fixed ten-order, three-route fixture for reproducible end-to-end performance measurements.
ClassMethod BenchmarkSpec() As %DynamicObject
{
    quit ##class(BasketRescue.Allocation).Fixture("rescue-ten.json")
}
}
