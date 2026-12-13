/// Compare two allocation strategies from the same warehouse snapshot and retain immutable event receipts.
Class BasketRescue.Allocation Extends %RegisteredObject
{

/// Load the synthetic scenario shipped with Compose and IPM.
ClassMethod Fixture(name As %String = "allocation.json") As %DynamicObject
{
    if '$match(name,"^[A-Za-z0-9_-]+[.]json$") { do ##class(BasketRescue.AllocationSchema).Fail("Expected an allocation JSON filename") }
    quit ##class(%DynamicObject).%FromJSONFile(##class(BasketRescue.Assets).DataFile(name))
}

/// Read the sample decision and indicate whether the same event has already been recorded.
ClassMethod Preview(spec As %DynamicObject = "") As %DynamicObject
{
    if '$isobject(spec) { set spec=..Fixture() }
    set result=..Compare(spec)
    set record=##class(BasketRescue.AllocationEvent).EventIdxOpen(spec.event.eventId,0)
    if $isobject(record) {
        do record.InputJSON.Rewind()
        do result.%Set("recorded",record.InputJSON.Read(record.InputJSON.Size)=##class(BasketRescue.AllocationSchema).Canonical(spec),"boolean")
    }
    quit result
}

/// Compare original and revised arrival times; each branch receives a new private set of balances.
ClassMethod Compare(spec As %DynamicObject) As %DynamicObject
{
    do ##class(BasketRescue.AllocationSchema).Validate(spec)
    set event=spec.event,result=..Alternatives(spec,event.revisedMinute)
    set result.before=..Alternatives(spec,event.expectedMinute)
    set result.scenarioId=spec.scenarioId,result.version=spec.version,result.eventId=event.eventId
    set result.component=event.sku,result.expectedMinute=event.expectedMinute,result.revisedMinute=event.revisedMinute
    set result.source=spec.source,result.destination=spec.destination,result.inboundUnits=event.quantity
    set result.donorAvailable=spec.route.onHand-spec.route.reserved
    set result.transferArrivalMinute=spec.route.departureMinute+spec.route.transitMinutes
    do result.%Set("recorded",0,"boolean")
    quit result
}

/// Prefer more on-time whole orders; waiting wins the cost tie because it never incurs transfer freight.
ClassMethod Alternatives(spec As %DynamicObject, eta As %Integer) As %DynamicObject [ Private ]
{
    set result={},result.wait=..Plan(spec,eta,0),result.transfer=..Plan(spec,eta,1)
    set result.recommendation=$select(result.transfer.wholeOrders>result.wait.wholeOrders:"transfer",1:"wait")
    if spec.%IsDefined("network") {
        set result.network=..Plan(spec,eta,1,1),baseline=result.%Get(result.recommendation),candidate=result.network
        set better=(candidate.wholeOrders>baseline.wholeOrders)||((candidate.wholeOrders=baseline.wholeOrders)&&(candidate.freightCNY<baseline.freightCNY))
        set result.recommendedStrategy=$select(better:"network",1:result.recommendation)
    }
    quit result
}

/// Time the original and multi-route strategies on the same orders without changing inventory or receipts.
ClassMethod Benchmark(spec As %DynamicObject, iterations As %Integer = 100) As %DynamicObject
{
    do ##class(BasketRescue.AllocationSchema).Validate(spec)
    if 'spec.%IsDefined("network") { do ##class(BasketRescue.AllocationSchema).Fail("Benchmark requires a network scenario") }
    if (iterations<1)!(iterations>1000)!(iterations\1'=iterations) { do ##class(BasketRescue.AllocationSchema).Fail("Expected 1 to 1000 iterations") }
    set baseline=##class(%DynamicObject).%FromJSON(spec.%ToJSON())
    do baseline.%Remove("network")
    set eta=spec.event.revisedMinute,original=..Alternatives(baseline,eta),extended=..Alternatives(spec,eta)
    set originalPlan=original.%Get(original.recommendation),networkPlan=extended.%Get(extended.recommendedStrategy)
    set r={},r.iterations=iterations,r.scenarioId=spec.scenarioId,r.orders=spec.orders.%Size()
    set r.originalStrategy=original.recommendation,r.extendedStrategy=extended.recommendedStrategy
    set r.originalWholeOrders=originalPlan.wholeOrders,r.extendedWholeOrders=networkPlan.wholeOrders,r.additionalWholeOrders=networkPlan.wholeOrders-originalPlan.wholeOrders
    set r.originalFreightCNY=originalPlan.freightCNY,r.extendedFreightCNY=networkPlan.freightCNY,r.additionalFreightCNY=networkPlan.freightCNY-originalPlan.freightCNY
    // Warm both paths, then alternate measurements covering only the allocation decisions.
    set oldTime=0,newTime=0
    for i=1:1:iterations {
        set t=$ztimestamp,original=..Alternatives(baseline,eta),oldTime=oldTime+..Elapsed(t,$ztimestamp)
        set t=$ztimestamp,extended=..Alternatives(spec,eta),newTime=newTime+..Elapsed(t,$ztimestamp)
    }
    set r.originalMeanMs=oldTime*1000/iterations,r.extendedMeanMs=newTime*1000/iterations
    quit r
}

/// Convert the difference between two IRIS timestamps to seconds, including a midnight rollover.
ClassMethod Elapsed(start As %String, finish As %String) As %Numeric [ Private ]
{
    quit (($piece(finish,",",1)-$piece(start,",",1))*86400)+($piece(finish,",",2)-$piece(start,",",2))
}

/// Allocate by latest assembly start, then descending priority, then ascending order ID.
ClassMethod Plan(spec As %DynamicObject, eta As %Integer, transfer As %Boolean, network As %Boolean = 0) As %DynamicObject [ Private ]
{
    set route=spec.route,event=spec.event,arrival=route.departureMinute+route.transitMinutes
    set parts=spec.stock.%GetIterator()
    while parts.%GetNext(.sku,.value) { set local(sku)=value }
    set inbound(event.sku)=event.quantity,donor(route.sku)=$select(transfer:route.onHand-route.reserved,1:0)
    if network { do ##class(BasketRescue.AllocationNetwork).Init(spec,.networkState) }
    set result={"wholeOrders":0,"onTimeBaskets":0,"transferUnits":0,"freightCNY":0,"orders":[]}
    set iter=spec.orders.%GetIterator()
    while iter.%GetNext(.idx,.order) {
        set byPromise=order.promisedMinute-order.deliveryMinutes
        set latest=$select(byPromise<order.carrierCutoffMinute:byPromise,1:order.carrierCutoffMinute)-order.assemblyMinutes
        set queue(latest,-order.priority,order.orderId)=order
    }
    set latest=""
    for {
        set latest=$order(queue(latest)) quit:latest=""
        set priority=""
        for {
            set priority=$order(queue(latest,priority)) quit:priority=""
            set id=""
            for {
                set id=$order(queue(latest,priority,id)) quit:id=""
                set order=queue(latest,priority,id),recipe=spec.recipes.%Get(order.basketType)
                set row=..Allocate(order,recipe,latest,eta,arrival,.local,.inbound,.donor,.taken,network,.networkState)
                do result.orders.%Push(row)
                if row.fulfilled {
                    set result.wholeOrders=result.wholeOrders+1,result.onTimeBaskets=result.onTimeBaskets+row.baskets
                    set result.transferUnits=result.transferUnits+taken
                }
            }
        }
    }
    if network { do ##class(BasketRescue.AllocationNetwork).Finish(result,.networkState) }
    elseif result.transferUnits { set result.freightCNY=route.fixedFreightCNY+(route.unitFreightCNY*result.transferUnits) }
    quit result
}

/// Stage component requirements for one order. Debit shared balances only when every component fits.
ClassMethod Allocate(order As %DynamicObject, recipe As %DynamicObject, deadline As %Integer, eta As %Integer, arrival As %Integer, ByRef local, ByRef inbound, ByRef donor, Output taken As %Integer, network As %Boolean, ByRef networkState, own As %DynamicObject = "", supplierLimit As %String = "") As %DynamicObject
{
    set row={},row.orderId=order.orderId,row.basketType=order.basketType,row.baskets=order.baskets,row.priority=order.priority
    set row.latestAssemblyMinute=deadline,row.readyBaskets=order.baskets,row.components=[]
    set row.carrierCutoffMinute=order.carrierCutoffMinute,row.promisedMinute=order.promisedMinute
    set row.assemblyMinutes=order.assemblyMinutes,row.deliveryMinutes=order.deliveryMinutes
    // Sort SKU keys because each route's first allocation incurs a fixed charge and may affect the next route choice.
    if network { set recipe=##class(%DynamicObject).%FromJSON(##class(BasketRescue.AllocationSchema).Canonical(recipe)) }
    set iter=recipe.%GetIterator(),reason="",taken=0
    while iter.%GetNext(.sku,.per) {
        set part={},part.sku=sku,part.perBasket=per,part.required=per*order.baskets
        set part.localAvailable=$select(deadline<0:0,1:local(sku))
        set part.supplierAvailable=$select(eta<=deadline:$get(inbound(sku)),1:0)
        if (supplierLimit'="")&&(part.supplierAvailable>supplierLimit) { set part.supplierAvailable=+supplierLimit }
        if network {
            set part.transferAvailable=##class(BasketRescue.AllocationNetwork).Available(sku,deadline,.networkState),part.transfers=[]
        }
        else { set part.transferAvailable=$select(arrival<=deadline:$get(donor(sku)),1:0) }
        set part.available=part.localAvailable+part.supplierAvailable+part.transferAvailable
        // Order-owned reservations were excluded from shared stock. Only this order can consume these units.
        if $isobject(own) {
            set part.reservedAvailable=+own.%Get(sku),part.fromReserved=0
            set part.available=part.available+part.reservedAvailable
        }
        set part.shortage=$select(part.required>part.available:part.required-part.available,1:0)
        set possible=part.available\per
        if possible<row.readyBaskets { set row.readyBaskets=possible }
        if part.shortage {
            if reason'="" { set reason=reason_", " }
            set reason=reason_sku_" short by "_part.shortage
        }
        set part.allocated=0,part.fromLocal=0,part.fromSupplier=0,part.fromTransfer=0
        do row.components.%Push(part)
    }
    do row.%Set("fulfilled",row.readyBaskets=row.baskets,"boolean")
    if 'row.fulfilled {
        set row.reason=$select(deadline<0:"Insufficient time to assemble and deliver.",1:reason_". No components allocated.")
        quit row
    }
    // Spend order-owned reservations and assigned inbound first, then free destination stock, shared inbound and paid donor units.
    set iter=row.components.%GetIterator()
    while iter.%GetNext(.idx,.part) {
        set sku=part.sku,qty=part.required
        if $isobject(own) {
            set part.fromReserved=$select(qty<part.reservedAvailable:qty,1:part.reservedAvailable),qty=qty-part.fromReserved
        }
        // An on-time purchase allocation belongs to this order. Draw it before spending shared local stock.
        if supplierLimit'="" {
            set part.fromSupplier=$select(qty<part.supplierAvailable:qty,1:part.supplierAvailable)
            set qty=qty-part.fromSupplier
        }
        set part.fromLocal=$select(qty<part.localAvailable:qty,1:part.localAvailable)
        set qty=qty-part.fromLocal,local(sku)=local(sku)-part.fromLocal
        if supplierLimit="" {
            set part.fromSupplier=$select(qty<part.supplierAvailable:qty,1:part.supplierAvailable)
            set qty=qty-part.fromSupplier
        }
        if part.fromSupplier { set inbound(sku)=inbound(sku)-part.fromSupplier }
        set part.fromTransfer=qty
        if part.fromTransfer {
            if network { set part.transfers=##class(BasketRescue.AllocationNetwork).Draw(sku,part.fromTransfer,deadline,.networkState) }
            else { set donor(sku)=donor(sku)-part.fromTransfer }
            set taken=taken+part.fromTransfer
        }
        set part.allocated=part.required
    }
    set row.reason=$select(taken:"Complete by deadline using "_taken_" transferred units.",1:"Complete by deadline from destination stock and on-time inbound supply.")
    quit row
}

/// Serialize receipt creation on the event and scenario; both indexes and the saved result commit together.
ClassMethod Replay(spec As %DynamicObject) As %DynamicObject
{
    do ##class(BasketRescue.AllocationSchema).Validate(spec)
    set scenario=spec.scenarioId,id=spec.event.eventId,canonical=##class(BasketRescue.AllocationSchema).Canonical(spec)
    lock +^BasketRescueAllocationEventLock(id):10
    if '$test { do ##class(BasketRescue.AllocationSchema).Fail("Event busy; retry") }
    lock +^BasketRescueAllocationScenarioLock(scenario):10
    if '$test { lock -^BasketRescueAllocationEventLock(id) do ##class(BasketRescue.AllocationSchema).Fail("Scenario busy; retry") }
    tstart
    try {
        set result=..Record(spec,canonical)
        tcommit
    } catch error {
        trollback 1
        lock -^BasketRescueAllocationScenarioLock(scenario),-^BasketRescueAllocationEventLock(id)
        throw error
    }
    lock -^BasketRescueAllocationScenarioLock(scenario),-^BasketRescueAllocationEventLock(id)
    quit result
}

/// Return the original result on retries. A later event revises only the ETA on the same scenario.
ClassMethod Record(spec As %DynamicObject, canonical As %String) As %DynamicObject [ Private ]
{
    set event=spec.event,record=##class(BasketRescue.AllocationEvent).EventIdxOpen(event.eventId,0)
    if $isobject(record) {
        do record.InputJSON.Rewind()
        if record.InputJSON.Read(record.InputJSON.Size)'=canonical { do ##class(BasketRescue.AllocationSchema).Fail("Event ID already used with different input") }
        do record.ResultJSON.Rewind()
        set result=##class(%DynamicObject).%FromJSON(record.ResultJSON),result.status="replayed"
        quit result
    }
    if ##class(BasketRescue.AllocationEvent).VersionIdxExists(spec.scenarioId,spec.version) {
        do ##class(BasketRescue.AllocationSchema).Fail("Scenario version already assigned to another event")
    }
    if spec.version>1 {
        set previous=##class(BasketRescue.AllocationEvent).VersionIdxOpen(spec.scenarioId,spec.version-1,0)
        if '$isobject(previous) { do ##class(BasketRescue.AllocationSchema).Fail("Scenario version must follow its predecessor") }
        do previous.InputJSON.Rewind()
        set prior=##class(%DynamicObject).%FromJSON(previous.InputJSON)
        if prior.event.revisedMinute'=event.expectedMinute { do ##class(BasketRescue.AllocationSchema).Fail("Event must start at the previous supplier ETA") }
        set prior.version=spec.version,prior.event.eventId=event.eventId
        set prior.event.expectedMinute=event.expectedMinute,prior.event.revisedMinute=event.revisedMinute
        if ##class(BasketRescue.AllocationSchema).Canonical(prior)'=canonical { do ##class(BasketRescue.AllocationSchema).Fail("A supplier delay can change only the ETA") }
    }
    set result=..Compare(spec),result.status="recorded"
    do result.%Set("recorded",1,"boolean")
    set record=##class(BasketRescue.AllocationEvent).%New(),record.ScenarioKey=spec.scenarioId
    set record.EventKey=event.eventId,record.Revision=spec.version
    set sc=record.InputJSON.Write(canonical)
    $$$ThrowOnError(sc)
    do result.%ToJSON(record.ResultJSON)
    set sc=record.%Save()
    $$$ThrowOnError(sc)
    quit result
}
}
