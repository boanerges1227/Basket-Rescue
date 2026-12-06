/// Link rescue decisions, operators, customer receipts and exceptions to demo sales orders using native transfer and shipment records.
Class BasketRescue.Lifecycle Extends %RegisteredObject
{

/// Seed finished-goods stock for replacement shipments and preserve the remaining balance on reinstall.
ClassMethod Seed()
{
    set order="BR-LOT-001",r=##class(BasketRescue.ShelfOrder).OrderIdxOpen(order,0)
    if '$isobject(r) { quit }
    do ..SeedReplacement(order,r.Warehouse,40)
}

/// Store replacement goods in a dedicated native inventory row, separate from component balances and official stock.
ClassMethod SeedReplacement(order As %String, wh As %String, amount As %Integer)
{
    set uid="BR-SPARE-"_order,line=##class(SC.Data.SalesOrderLine).uidIndexOpen(order_"-1",0)
    if '$isobject(line) { quit }
    lock +^BasketRescueLC(order):10
    if '$test { throw ##class(%Exception.General).%New("Replacement inventory busy") }
    try {
        if '##class(SC.Data.ProductInventory).uidIndexExists(uid) {
            set stock=##class(SC.Data.ProductInventory).%New(),stock.uid=uid,stock.siteLocationId=wh,stock.productId=line.productId
            set stock.quantity=amount,stock.quantityReserved=0,stock.quantityUom=line.unitOfMeasure,stock.quantityReservedUom=line.unitOfMeasure
            $$$ThrowOnError(stock.%Save())
        }
    } catch err { lock -^BasketRescueLC(order) throw err }
    lock -^BasketRescueLC(order)
}

/// Include application-imported sales orders that have both a sales line and a bill of materials.
ClassMethod Exists(order As %String) As %Boolean
{
    if (order="")||($length(order)>60) { quit 0 }
    &sql(SELECT TOP 1 1 INTO :found FROM BasketRescue.Component WHERE OrderKey=:order)
    quit (SQLCODE=0)&&##class(SC.Data.SalesOrderLine).uidIndexExists(order_"-1")
}

/// Read the current owner for the command queue.
ClassMethod Owner(order As %String) As %String { quit $get(^BasketRescueLC(order,"owner")) }

/// Update delivery, replacement and write-off states atomically with the customer action.
ClassMethod QueueStage(order As %String) As %String
{
    set stage=$get(^BasketRescueLC(order,"stage"))
    // If assignment preceded shipment, use the latest native dispatch evidence to determine the awaiting-receipt state.
    quit $select((stage="Open")||(stage="In fulfillment"):"",1:stage)
}

/// Count on-time customer delivery only when the entire order was signed for by the promise time.
ClassMethod CustomerOnTime(order As %String) As %Integer { quit +$get(^BasketRescueLC(order,"onTime")) }

/// Use the identity supplied by the server, or identify direct native commands as local IRIS actions.
ClassMethod Actor() As %String
{
    set actor=$system.Util.GetEnviron("BR_ACTOR")
    quit $select(actor'="":actor,1:"Local IRIS session")
}

/// Record the operator on the first successful posting and preserve that identity on reads and retries.
ClassMethod RecordActor(order As %String, action As %String)
{
    set ^BasketRescueLC(order,"movementActor",action)=..Actor()
}

/// Combine action times, operators and scenario minutes from native records. Leave unknown historical actors unspecified.
ClassMethod WarehouseEvents(r As BasketRescue.Reservation) As %DynamicArray [ Private ]
{
    set events=[],utc=$lb(r.RecordedUTC,r.ShippedUTC,r.ReceivedUTC,r.AssembledUTC,r.DispatchedUTC)
    set names=$lb("confirm","ship","receive","assemble","dispatch"),minutes=$lb(r.ConfirmedMinute,"",r.ArrivalMinute,r.AssemblyEndMinute,r.DispatchMinute)
    for i=1:1:5 {
        if $li(utc,i)="" { continue }
        set e={},e.action=$li(names,i),e.utc=$li(utc,i),e.source="SCO warehouse receipt",e.receiptId=r.%Id()
        set e.actor=$get(^BasketRescueLC(r.OrderKey,"movementActor",e.action),"Operator not recorded")
        if $li(minutes,i)'="" { set e.minute=+$li(minutes,i) }
        if e.action="dispatch" { set e.shipment=r.ShipmentUID }
        do events.%Push(e)
    }
    quit events
}

/// Read native creation times for this order's shortage Issues, including closed ones.
ClassMethod ShortageEvents(order As %String) As %DynamicArray [ Private ]
{
    set events=[],last="",initial=1
    for {
        &sql(SELECT TOP 1 uid,status,recordCreatedTime INTO :uid,:status,:created FROM SC_Data.Issue
             WHERE impactedObjectId=:order AND impactedObjectType='SalesOrder'
               AND triggerType='KPI' AND triggerObjectId='BasketRescueShortOrders' AND (:initial=1 OR uid>:last) ORDER BY uid)
        if SQLCODE=100 { quit }
        if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
        set e={},e.action="alert",e.id=uid,e.status=status,e.utc=created,e.actor="SCO KPI",e.source="SC_Data.Issue.recordCreatedTime"
        do events.%Push(e)
        set last=uid,initial=0
    }
    quit events
}

/// Freeze the observed stock, three alternatives and promise in the reservation transaction. Use available evidence for older orders.
ClassMethod Freeze(order As %String, spec As %DynamicObject, snapshot As %DynamicObject, chosen As %DynamicObject, stock As %DynamicObject, r As BasketRescue.Reservation)
{
    set d={},d.capturedUTC=r.RecordedUTC,d.clock=spec.clock,d.dueMinute=spec.deliveryDueMinutes,d.scenario="on-time",d.chosen=chosen
    set d.reason=r.Note,d.available=stock.free,d.shortages=snapshot.shortages,d.alternatives=[],d.source="Dispatch scenario estimate",d.planId=r.PlanId
    set it=spec.scenarios.%GetIterator()
    while it.%GetNext(.i,.route) {
        if route.id="on-time" { do d.alternatives.%Push(chosen) }
        else {
            if spec.packingDate'="" { set route.eligibleFree=stock.free }
            do d.alternatives.%Push(##class(BasketRescue.Dispatch).Compare(snapshot,spec,route))
        }
    }
    set d.actor=..Actor(),^BasketRescueLC(order,"decision")=d.%ToJSON()
    do ..RecordActor(order,"confirm")
}

/// Read customer receipts by shipment line, with at most one completed delivery attempt per line.
ClassMethod Line(order As %String, lineId As %String) As %DynamicObject
{
    set line=##class(SC.Data.SalesShipmentLine).uidIndexOpen(lineId,0)
    if '$isobject(line) || (line.salesOrderId'=order) { throw ##class(%Exception.General).%New("Shipment evidence is missing") }
    set out={},out.id=line.uid,out.orderLine=line.salesOrderLineId,out.shipment=line.salesShipmentId,out.sku=line.productId,out.quantity=+line.quantityShipped
    set out.pod=$get(^BasketRescueLC(order,"pod",lineId)),out.signed=+$get(^BasketRescueLC(order,"signed",lineId))
    quit out
}

/// Reconcile initial shipments, replacements and customer receipts. A historical shipment without a receipt still awaits acceptance.
ClassMethod Report(order As %String) As %DynamicObject
{
    // Use the order lock to read events and quantities consistently across replacement and write-off transactions.
    if (order="")||($length(order)>60) { set result={},result.error="Order not found" quit result }
    lock +^BasketRescueLC(order):10
    if '$test { throw ##class(%Exception.General).%New("Order busy") }
    try { set result=..Project(order) } catch err { lock -^BasketRescueLC(order) throw err }
    lock -^BasketRescueLC(order)
    quit result
}

/// Summarize native shipments and customer receipts at one event version.
ClassMethod Project(order As %String) As %DynamicObject [ Private ]
{
    set p={},p.order=order,p.owner=..Owner(order),p.version=+$get(^BasketRescueLC(order,"version")),p.events=[],p.movements=[],p.lines=[]
    if '..Exists(order) { set p.error="Order not found" quit p }
    set p.alerts=..ShortageEvents(order)
    set r=##class(BasketRescue.Reservation).OrderKeyIdxOpen(order,0)
    set p.stage="Open",p.receiptId="",p.shipmentId="",p.shippedOnTime="",p.customerOnTime="",p.dueMinute="",p.dispatchMinute="",p.clock=""
    set p.receivedQty=0,p.writtenOff=+$get(^BasketRescueLC(order,"writtenOff")),p.awaitingQty=0,p.exceptionQty=0
    set p.decision={},d=$get(^BasketRescueLC(order,"decision"))
    if d'="" { set p.decision=##class(%DynamicObject).%FromJSON(d),p.dueMinute=p.decision.dueMinute }
    if $isobject(r) {
        set p.receiptId=r.%Id(),p.shipmentId=r.ShipmentUID,plan=##class(BasketRescue.TransferPlan).%OpenId(r.PlanId,0),p.clock=plan.ScenarioClock,p.stage="In fulfillment"
        set p.movements=..WarehouseEvents(r)
        if d="" { set p.decision.source="Historical reservation",p.decision.reason=r.Note,p.decision.planId=r.PlanId }
    }
    set line=##class(SC.Data.SalesOrderLine).uidIndexOpen(order_"-1",0),p.orderedQty=+line.quantity,p.remainingQty=p.orderedQty
    if p.shipmentId'="" {
        set p.dispatchMinute=+r.DispatchMinute,p.shippedOnTime=+(r.DispatchMinute<=r.CutoffAtDispatch)
        do p.lines.%Push(..Line(order,p.shipmentId_"-1"))
        set i=""
        for  { set i=$order(^BasketRescueLC(order,"replacement",i)) quit:i=""  do p.lines.%Push(..Line(order,i)) }
        set it=p.lines.%GetIterator()
        while it.%GetNext(.i,.l) {
            if l.pod="" { set p.awaitingQty=p.awaitingQty+l.quantity }
            else { set p.receivedQty=p.receivedQty+l.signed }
        }
        set p.remainingQty=p.orderedQty-p.receivedQty-p.writtenOff,p.exceptionQty=p.remainingQty-p.awaitingQty
        set p.stage=$select(p.exceptionQty>0:"Exception",p.awaitingQty>0:"Awaiting customer",p.writtenOff>0:"Closed with write-off",1:"Delivered")
        if (p.stage="Delivered")&&(p.dueMinute'="") { set p.customerOnTime=+($get(^BasketRescueLC(order,"lastMinute"))<=p.dueMinute) }
        if p.stage="Closed with write-off" { set p.customerOnTime=0 }
    }
    set stock=##class(SC.Data.ProductInventory).uidIndexOpen("BR-SPARE-"_order,0),p.replacementStock=0
    if $isobject(stock) { set p.replacementStock=stock.quantity-stock.quantityReserved }
    set p.lastMinute=+$get(^BasketRescueLC(order,"lastMinute"),p.dispatchMinute)
    set p.next=$select(p.stage="Exception":"Resolve delivery discrepancy",p.stage="Awaiting customer":"Collect proof of delivery",p.remainingQty=0:"Review closed order",p.owner="":"Claim order",1:"Review rescue plan")
    set i=0
    for  { set i=$order(^BasketRescueLC(order,"event",i)) quit:i=""  do p.events.%Push(##class(%DynamicObject).%FromJSON(^BasketRescueLC(order,"event",i))) }
    quit p
}

/// Serve read-only documents through the gateway. Only the order-bound local operator session accepts write actions.
ClassMethod Serve() As %Status
{
    set %response.ContentType="application/json"
    do %response.SetHeader("Cache-Control","no-store")
    set p=..Report($get(%request.Data("order",1)))
    if p.%IsDefined("error") { set %response.Status="404 Not Found" }
    do p.%ToJSON()
    quit $$$OK
}

/// Reject invalid commands and roll back this operation within the caller's transaction.
ClassMethod Fail(message As %String) [ Private ]
{
    throw ##class(%Exception.General).%New(message)
}

/// Require a version and request ID. Replay a duplicate event only for the same request and actor.
ClassMethod Post(order As %String, body As %DynamicObject, actor As %String, allowWriteoff As %Boolean = 0) As %DynamicObject
{
    set result={}
    if '$isobject(body) { set result.error="Expected an action object" quit result }
    if 'body.%IsA("%Library.DynamicObject") { set result.error="Expected an action object" quit result }
    set op=body.action,id=body.requestId
    if (actor="")||($length(actor)>80)||(body.%GetTypeOf("action")'="string")||(body.%GetTypeOf("requestId")'="string")||($length(id)>80)||($translate(id,"-_.","")'?1.80AN) { set result.error="Invalid operator or request identifier" quit result }
    if '$listfind($listbuild("claim","handoff","pod","replace","writeoff"),op) { set result.error="Unknown lifecycle action" quit result }
    set allowed=$listbuild("requestId","action","expectedVersion")
    if op="handoff" { set allowed=allowed_$listbuild("owner","reason") }
    if (op="pod")||(op="replace")||(op="writeoff") { set allowed=allowed_$listbuild("minute","quantity","line","reference","reason") }
    if op="pod" { set allowed=allowed_$listbuild("outcome") }
    set it=body.%GetIterator()
    while it.%GetNext(.i,.value) {
        if '$listfind(allowed,i) { set result.error="Unexpected action field" quit }
        set num=$listfind($listbuild("expectedVersion","minute","quantity"),i)>0,type=body.%GetTypeOf(i)
        if (num&&(type'="number"))||('num&&(type'="string")) { set result.error="Invalid field type" quit }
        if 'num&&(value'="")&&($zstrip(value,"<>W")="") { set result.error="Blank text field" quit }
    }
    if result.%IsDefined("error") { quit result }
    if (op="writeoff")&&'allowWriteoff { set result.error="Supervisor authorization required" quit result }
    if '..Exists(order) { set result.error="Unknown order" quit result }
    lock +^BasketRescueLC(order):10
    if '$test { set result.error="Order busy. Retry the request." quit result }
    tstart
    try {
        // Compare JSON values and types for replay while allowing object fields in a different order.
        set signature=[]
        for field="action","expectedVersion","owner","reason","line","quantity","minute","outcome","reference" {
            do signature.%Push(body.%GetTypeOf(field)),signature.%Push(body.%Get(field))
        }
        set payload=signature.%ToJSON(),seen=$get(^BasketRescueLC(order,"request",id)),p=..Report(order)
        if seen'="" {
            if (payload'=^BasketRescueLC(order,"payload",id))||(actor'=^BasketRescueLC(order,"actor",id)) { do ..Fail("Conflicting replay of a previous request") }
            set result.status="replayed",result.eventId=seen
        } else {
            if (body.%GetTypeOf("expectedVersion")'="number")||(body.expectedVersion'=p.version) { do ..Fail("Order changed. Refresh before submitting.") }
            set seq=p.version+1,e={},e.id="BR-CASE-"_order_"-"_seq,e.action=op,e.actor=actor,e.utc=$zdatetime($ztimestamp,3,1,3),e.reason=body.reason,e.beforeOwner=p.owner
            if $length(e.reason)>500 { do ..Fail("Reason exceeds 500 characters") }
            if (p.stage="Delivered")||(p.stage="Closed with write-off") { do ..Fail("Order is already closed") }
            if op="claim" {
                if p.owner'="" { do ..Fail("Order already claimed") }
                set ^BasketRescueLC(order,"owner")=actor
            } elseif op="handoff" {
                if (actor'=p.owner)||(body.owner="")||($length(body.owner)>80)||(body.owner=p.owner)||(e.reason="") { do ..Fail("Current owner, new owner and handoff reason are required") }
                set ^BasketRescueLC(order,"owner")=body.owner
            } else {
                if (actor'=p.owner)&&'((op="writeoff")&&allowWriteoff) { do ..Fail("Claim the order or sign in as its current owner") }
                do ..Delivery(order,body,p,e,seq)
            }
            set e.owner=..Owner(order),^BasketRescueLC(order,"event",seq)=e.%ToJSON(),^BasketRescueLC(order,"version")=seq
            set ^BasketRescueLC(order,"payload",id)=payload,^BasketRescueLC(order,"actor",id)=actor,^BasketRescueLC(order,"request",id)=e.id
            set updated=..Report(order),^BasketRescueLC(order,"stage")=updated.stage,^BasketRescueLC(order,"onTime")=+updated.customerOnTime
            set result.status="posted",result.eventId=e.id
        }
        tcommit
    } catch err { trollback 1 set result={},result.error=err.DisplayString() }
    lock -^BasketRescueLC(order)
    quit result
}

/// Settle each shipment line against its actual receipt. Track refusal, damage or short delivery against the original sales line.
ClassMethod Delivery(order As %String, b As %DynamicObject, p As %DynamicObject, e As %DynamicObject, seq As %Integer) [ Private ]
{
    if p.shipmentId="" { do ..Fail("Dispatch the sales order first") }
    if (b.%GetTypeOf("minute")'="number")||(b.minute'?1.7N)||(b.minute<p.lastMinute) { do ..Fail("Enter a scenario minute at or after the previous movement") }
    if (b.%GetTypeOf("quantity")'="number")||(b.quantity'?1.9N) { do ..Fail("Enter a whole quantity") }
    set e.minute=+b.minute,e.quantity=+b.quantity,e.line=b.line,e.reference=b.reference,e.source="Manual scenario entry"
    if (e.reference="")||($length(e.reference)>120) { do ..Fail("A delivery or approval reference is required") }
    if $data(^BasketRescueLC(order,"reference",b.action,e.reference)) { do ..Fail("This external reference has already been posted") }
    if b.action="pod" {
        set it=p.lines.%GetIterator(),found=0
        while it.%GetNext(.i,.l) { if b.line=l.id { set found=1 quit } }
        if 'found { do ..Fail("Select a shipment line from this order") }
        if l.pod'="" { do ..Fail("This shipment line already has proof of delivery") }
        if (b.quantity>l.quantity)||('$listfind($listbuild("accepted","short","rejected","damaged"),b.outcome)) { do ..Fail("Invalid outcome or signed quantity") }
        if ((b.outcome="accepted")'=(b.quantity=l.quantity))||((b.outcome="rejected")&&(b.quantity'=0)) { do ..Fail("Signed quantity conflicts with delivery outcome") }
        if (b.outcome'="accepted")&&(e.reason="") { do ..Fail("Record the delivery discrepancy") }
        set e.outcome=b.outcome,e.orderLine=l.orderLine,e.shipment=l.shipment,e.discrepancy=l.quantity-b.quantity
        set ^BasketRescueLC(order,"signed",b.line)=e.quantity,^BasketRescueLC(order,"pod",b.line)=e.id
    } elseif (b.action="replace")||(b.action="writeoff") {
        if (b.line'=(order_"-1"))||(b.quantity<1)||(b.quantity>p.exceptionQty)||(e.reason="") { do ..Fail("Select the order line and an unresolved quantity with a reason") }
        if b.action="replace" { do ..Replace(order,b,p,e,seq) }
    } else { do ..Fail("Unknown lifecycle action") }
    if b.action="writeoff" { set ^BasketRescueLC(order,"writtenOff")=p.writtenOff+e.quantity }
    set ^BasketRescueLC(order,"reference",b.action,e.reference)=e.id,^BasketRescueLC(order,"lastMinute")=e.minute
}

/// Debit unreserved finished goods in the same warehouse and commit replacement headers, lines and customer discrepancies together.
ClassMethod Replace(order As %String, b As %DynamicObject, p As %DynamicObject, e As %DynamicObject, seq As %Integer) [ Private ]
{
    set orig=##class(SC.Data.SalesShipment).uidIndexOpen(p.shipmentId,0)
    set line=##class(SC.Data.SalesOrderLine).uidIndexOpen(b.line,0)
    set wh=orig.originLocationId,sku=line.productId,unit=line.unitOfMeasure,uid="BR-SPARE-"_order,amount=+b.quantity
    &sql(UPDATE SC_Data.ProductInventory SET quantity=quantity-:amount WHERE uid=:uid AND siteLocationId=:wh AND productId=:sku AND quantityUom=:unit AND (COALESCE(quantityReserved,0)=0 OR quantityReservedUom=:unit) AND quantity-COALESCE(quantityReserved,0)>=:amount)
    if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
    if %ROWCOUNT'=1 { do ..Fail("Insufficient unreserved finished baskets for replacement") }
    set ship=##class(SC.Data.SalesShipment).%New(),ship.uid="BR-REPL-"_p.receiptId_"-"_seq,ship.status="Shipped",ship.originLocationId=wh
    set start=$zdatetimeh($piece(p.clock," ",1,2)_":00",3),seconds=$piece(start,",",2)+(e.minute*60)
    set ship.actualShipDate=$zdatetime(($piece(start,",",1)+(seconds\86400))_","_(seconds#86400),3)
    $$$ThrowOnError(ship.%Save())
    set item=##class(SC.Data.SalesShipmentLine).%New(),item.uid=ship.uid_"-1",item.salesShipmentId=ship.uid,item.lineNumber=1
    set item.salesOrderId=order,item.salesOrderLineId=line.uid,item.salesOrderLineNumber=line.lineNumber,item.productId=sku,item.quantityShipped=amount,item.unitOfMeasure=unit
    $$$ThrowOnError(item.%Save())
    set ^BasketRescueLC(order,"replacement",item.uid)=1,e.shipment=ship.uid,e.shipmentLine=item.uid
}
}
