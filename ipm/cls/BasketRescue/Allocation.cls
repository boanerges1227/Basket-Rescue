/// Compare two allocation strategies from the same warehouse snapshot and retain immutable event receipts.
Class BasketRescue.Allocation Extends %RegisteredObject
{

/// Load the synthetic scenario shipped with Compose and IPM.
/// 按文件名读取 Compose 或 IPM 安装的合成场景，只接受数据目录中的 JSON 文件。
ClassMethod Fixture(name As %String = "allocation.json") As %DynamicObject
{
    if '$match(name,"^[A-Za-z0-9_-]+[.]json$") { do ##class(BasketRescue.AllocationSchema).Fail("Expected an allocation JSON filename") }
    quit ##class(%DynamicObject).%FromJSONFile(##class(BasketRescue.Assets).DataFile(name))
}

/// Read the sample decision and indicate whether the same event has already been recorded.
/// 试算当前输入，并核对相同事件编号下保存的输入，以判断此场景是否已记录。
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
/// 使用同一库存快照，分别按原定与延迟到货时间试算等待和调拨，两种策略独立扣减库存。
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
/// 只有调拨能增加按时交付的整单数时才推荐调拨；整单数相同则等待，以节省运费。
ClassMethod Alternatives(spec As %DynamicObject, eta As %Integer) As %DynamicObject [ Private ]
{
    set result={},result.wait=..Plan(spec,eta,0),result.transfer=..Plan(spec,eta,1)
    set result.recommendation=$select(result.transfer.wholeOrders>result.wait.wholeOrders:"transfer",1:"wait")
    quit result
}

/// Allocate by latest assembly start, then descending priority, then ascending order ID.
/// 先按最晚装配时间升序处理，再按优先级降序、订单号升序分配共享库存，最终只汇总可整单交付的订单。
ClassMethod Plan(spec As %DynamicObject, eta As %Integer, transfer As %Boolean) As %DynamicObject [ Private ]
{
    set route=spec.route,event=spec.event,arrival=route.departureMinute+route.transitMinutes
    set parts=spec.stock.%GetIterator()
    while parts.%GetNext(.sku,.value) { set local(sku)=value }
    set inbound(event.sku)=event.quantity,donor(route.sku)=$select(transfer:route.onHand-route.reserved,1:0)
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
                set row=..Allocate(order,recipe,latest,eta,arrival,.local,.inbound,.donor,.taken)
                do result.orders.%Push(row)
                if row.fulfilled {
                    set result.wholeOrders=result.wholeOrders+1,result.onTimeBaskets=result.onTimeBaskets+row.baskets
                    set result.transferUnits=result.transferUnits+taken
                }
            }
        }
    }
    if result.transferUnits { set result.freightCNY=route.fixedFreightCNY+(route.unitFreightCNY*result.transferUnits) }
    quit result
}

/// Stage component requirements for one order. Debit shared balances only when every component fits.
/// 按配方逐项核对截点前可用的数量。整单齐套才扣减共享库存；缺任一组件则将全部库存留给后续订单。
ClassMethod Allocate(order As %DynamicObject, recipe As %DynamicObject, deadline As %Integer, eta As %Integer, arrival As %Integer, ByRef local, ByRef inbound, ByRef donor, Output taken As %Integer) As %DynamicObject [ Private ]
{
    set row={},row.orderId=order.orderId,row.basketType=order.basketType,row.baskets=order.baskets,row.priority=order.priority
    set row.latestAssemblyMinute=deadline,row.readyBaskets=order.baskets,row.components=[]
    set row.carrierCutoffMinute=order.carrierCutoffMinute,row.promisedMinute=order.promisedMinute
    set row.assemblyMinutes=order.assemblyMinutes,row.deliveryMinutes=order.deliveryMinutes
    set iter=recipe.%GetIterator(),reason="",taken=0
    while iter.%GetNext(.sku,.per) {
        set part={},part.sku=sku,part.perBasket=per,part.required=per*order.baskets
        set part.localAvailable=$select(deadline<0:0,1:local(sku))
        set part.supplierAvailable=$select(eta<=deadline:$get(inbound(sku)),1:0)
        set part.transferAvailable=$select(arrival<=deadline:$get(donor(sku)),1:0)
        set part.available=part.localAvailable+part.supplierAvailable+part.transferAvailable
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
    // Consume destination stock and on-time inbound supply before drawing any paid donor units.
    // 齐套后先扣目的仓现货，再扣能按时到达的供应商库存，最后才使用需付运费的调拨库存。
    set iter=row.components.%GetIterator()
    while iter.%GetNext(.idx,.part) {
        set sku=part.sku,qty=part.required
        set part.fromLocal=$select(qty<part.localAvailable:qty,1:part.localAvailable)
        set qty=qty-part.fromLocal,local(sku)=local(sku)-part.fromLocal
        set part.fromSupplier=$select(qty<part.supplierAvailable:qty,1:part.supplierAvailable)
        if part.fromSupplier { set inbound(sku)=inbound(sku)-part.fromSupplier }
        set part.fromTransfer=qty-part.fromSupplier
        if part.fromTransfer { set donor(sku)=donor(sku)-part.fromTransfer,taken=taken+part.fromTransfer }
        set part.allocated=part.required
    }
    set row.reason=$select(taken:"Complete by deadline using "_taken_" transferred units.",1:"Complete by deadline from destination stock and on-time inbound supply.")
    quit row
}

/// Serialize receipt creation on the event and scenario; both indexes and the saved result commit together.
/// 依次锁住事件和场景，在同一事务中写入回执及唯一索引，避免并发重放产生两条结果。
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
/// 相同事件和输入重放时返回原结果；新版本须承接上一次预计到货时间，且只能修改此次延迟信息。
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
