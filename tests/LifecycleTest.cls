/// Verify native shipments, customer receipts, replacements and authorized write-offs inside an isolated rollback transaction.
Class BasketRescue.LifecycleTest Extends %RegisteredObject
{

/// Assert that the operation produced a new event or rejected invalid input.
ClassMethod Check(condition As %Boolean, label As %String)
{
    if 'condition { throw ##class(%Exception.General).%New(label) }
}

/// Use isolated orders and finished-goods inventory for each case, including retries and denied authorization.
ClassMethod Run()
{
    for mode="normal","replacement","writeoff" {
        tstart
        try { do ..Exercise(mode) trollback 1 } catch err { trollback 1 throw err }
    }
    write !,"BR_LIFECYCLE_OK",!
}

/// Create documents through the normal transfer, assembly and dispatch entry points, then attempt competing writes at the same order version.
ClassMethod Exercise(mode As %String)
{
    set order="BR-CASE-TEST-"_$job,spec=##class(BasketRescue.Transfer).ForOrder("BR-LOT-001",.unused)
    set spec.orderId=order,spec.fromWarehouse=order_"-B",spec.toWarehouse=order_"-A",inventory=order_"-STOCK"
    do ##class(BasketRescue.ShelfOrder).Seed(spec,inventory)
    do ##class(BasketRescue.Lifecycle).SeedReplacement(order,spec.toWarehouse,40)
    // Read the actual native creation time of a closed Issue and verify an empty list for orders without alerts.
    set p=##class(BasketRescue.Lifecycle).Report(order)
    do ..Check(p.alerts.%Size()=0,"unknown alert source remains empty")
    set uid=order_"-ISSUE"
    set rs=##class(%SQL.Statement).%ExecDirect(,"INSERT INTO SC_Data.Issue(uid,status,triggerType,triggerObjectId,impactedObjectType,impactedObjectId,severity) VALUES (?,'closed','KPI','BasketRescueShortOrders','SalesOrder',?,1)",uid,order)
    if rs.%SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE,rs.%Message) }
    set native=##class(SC.Data.Issue).uidIndexOpen(uid,0),p=##class(BasketRescue.Lifecycle).Report(order)
    do ..Check((p.alerts.%Size()=1)&&(p.alerts.%Get(0).id=uid)&&(p.alerts.%Get(0).utc=native.recordCreatedTime),"exact native closed issue timestamp")
    // Reject invalid JSON types, empty requests and forged authorization before changing state.
    for sample="{}","[]","null" {
        set bad=$select(sample="[]":[],sample="{}":{},1:"")
        set rejected=##class(BasketRescue.Lifecycle).Post(order,bad,"Alex")
        do ..Check(rejected.%IsDefined("error"),"reject invalid command body")
    }
    set bad={"action":"claim","requestId":"bad","expectedVersion":"0"}
    set rejected=##class(BasketRescue.Lifecycle).Post(order,bad,"Alex")
    do ..Check(rejected.%IsDefined("error"),"reject string version")
    set bad.expectedVersion=0,bad.allowWriteoff=1,rejected=##class(BasketRescue.Lifecycle).Post(order,bad,"Alex")
    do ..Check(rejected.%IsDefined("error"),"reject client privilege field")
    set b={"action":"claim","requestId":"claim-1","expectedVersion":0}
    set result=##class(BasketRescue.Lifecycle).Post(order,b,"Alex")
    do ..Check(result.status="posted","claim "_result.error)
    set result=##class(BasketRescue.Lifecycle).Post(order,b,"Alex")
    do ..Check(result.status="replayed","repeated claim")
    set reordered={"expectedVersion":0,"requestId":"claim-1","action":"claim"},again=##class(BasketRescue.Lifecycle).Post(order,reordered,"Alex")
    do ..Check(again.status="replayed","same semantic request with different key order")
    set wrong=##class(BasketRescue.Lifecycle).Post(order,reordered,"Other")
    do ..Check(wrong.%IsDefined("error"),"replay must match original operator")
    set b={"action":"handoff","owner":"Pat","reason":"shift change","expectedVersion":0,"requestId":"handoff"}
    set result=##class(BasketRescue.Lifecycle).Post(order,b,"Alex")
    do ..Check(result.%IsDefined("error"),"stale write rejected")
    set b.expectedVersion=1,result=##class(BasketRescue.Lifecycle).Post(order,b,"Alex")
    do ..Check(result.status="posted","handoff "_result.error)
    set q=##class(BasketRescue.Transfer).Quote(spec,inventory),r=##class(BasketRescue.Transfer).Confirm(q.planId,10,spec)
    set id=r.reservationId
    for action="ship","receive","assemble","dispatch" { set r=##class(BasketRescue.Fulfillment).Post(order,id,action,spec) }
    set p=##class(BasketRescue.Lifecycle).Report(order)
    do ..Check((p.stage="Awaiting customer")&&(p.shippedOnTime=1)&&(p.customerOnTime="")&&(p.decision.alternatives.%Size()=3),"separate ship and POD / frozen estimate")
    do ..Check((p.movements.%Size()=5)&&(p.movements.%Get(4).actor'="Operator not recorded")&&(##class(BasketRescue.Lifecycle).QueueStage(order)=""),"native stage and actor after claim then dispatch")
    set original=p.shipmentId,qty=$select(mode="normal":273,1:260)
    set b={"action":"pod","expectedVersion":2,"requestId":"cust-1","minute":230,"reference":"POD-A"}
    set b.line=original_"-1",b.quantity=qty,b.outcome=$select(mode="normal":"accepted",1:"short"),b.reason="Customer count"
    set wrong=##class(%DynamicObject).%FromJSON(b.%ToJSON()),wrong.line="BR-OUT-OTHER-1"
    set rejected=##class(BasketRescue.Lifecycle).Post(order,wrong,"Pat")
    do ..Check(rejected.%IsDefined("error"),"reject other order shipment line")
    set wrong.line=b.line,wrong.quantity="260",rejected=##class(BasketRescue.Lifecycle).Post(order,wrong,"Pat")
    do ..Check(rejected.%IsDefined("error"),"reject numeric string")
    set result=##class(BasketRescue.Lifecycle).Post(order,b,"Alex")
    do ..Check(result.%IsDefined("error"),"old assignee cannot sign")
    set result=##class(BasketRescue.Lifecycle).Post(order,b,"Pat")
    do ..Check(result.status="posted","initial POD "_result.error)
    set first=result.eventId,result=##class(BasketRescue.Lifecycle).Post(order,b,"Pat")
    do ..Check((first=result.eventId)&&(result.status="replayed"),"POD idempotency")
    set b.reference="conflicting",result=##class(BasketRescue.Lifecycle).Post(order,b,"Pat")
    do ..Check(result.%IsDefined("error"),"changed replay rejected")
    set p=##class(BasketRescue.Lifecycle).Report(order)
    do ..Check((p.receivedQty=qty)&&(p.events.%Size()=3),"POD evidence")
    if mode="normal" {
        do ..Check((p.stage="Delivered")&&(p.customerOnTime=1)&&(p.exceptionQty=0),"on-time normal close")
        quit
    }
    do ..Check((p.stage="Exception")&&(p.exceptionQty=13)&&(p.awaitingQty=0),"short receipt remains open")
    set b={"action":"writeoff","requestId":"resolution","expectedVersion":3,"quantity":13,"minute":235,"reference":"AUTH-1","reason":"Customer disposition"}
    set b.line=order_"-1"
    if mode="writeoff" {
        set result=##class(BasketRescue.Lifecycle).Post(order,b,"Pat")
        do ..Check(result.%IsDefined("error"),"writeoff permission")
        set result=##class(BasketRescue.Lifecycle).Post(order,b,"Supervisor",1),p=##class(BasketRescue.Lifecycle).Report(order)
        do ..Check((result.status="posted")&&(p.writtenOff=13)&&(p.receivedQty=260)&&(p.customerOnTime=0)&&(p.stage="Closed with write-off"),"authorized loss close")
        quit
    }
    set b.action="replace",b.quantity=14,rejected=##class(BasketRescue.Lifecycle).Post(order,b,"Pat"),before=##class(BasketRescue.Lifecycle).Report(order)
    do ..Check(rejected.%IsDefined("error")&&(before.replacementStock=40)&&(before.exceptionQty=13)&&(before.version=3),"failed overship rolls back version and stock")
    set b.quantity=13,result=##class(BasketRescue.Lifecycle).Post(order,b,"Pat")
    do ..Check(result.status="posted","post replacement "_result.error)
    set duplicate=##class(BasketRescue.Lifecycle).Post(order,b,"Pat"),p=##class(BasketRescue.Lifecycle).Report(order)
    do ..Check((duplicate.status="replayed")&&(p.replacementStock=27)&&(p.exceptionQty=0)&&(p.awaitingQty=13)&&(p.lines.%Size()=2),"one replacement shipment and debit")
    set b={"action":"pod","requestId":"cust-2","expectedVersion":4,"quantity":13,"outcome":"accepted","minute":245,"reference":"POD-B"}
    set b.line=p.lines.%Get(1).id,result=##class(BasketRescue.Lifecycle).Post(order,b,"Pat"),p=##class(BasketRescue.Lifecycle).Report(order)
    do ..Check((result.status="posted")&&(p.receivedQty=273)&&(p.remainingQty=0)&&(p.customerOnTime=0)&&(p.shippedOnTime=1)&&(p.stage="Delivered"),"late customer receipt after on-time dispatch")
    write !,"Replacement receipt: ",p.lines.%Get(1).shipment,"; 260 + 13 signed; remaining spare stock ",p.replacementStock,!
}
}
