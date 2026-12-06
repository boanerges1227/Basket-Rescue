/// Build a large transactional fixture to verify stable cursors, historical evidence, on-demand projections and response size.
Class BasketRescue.WorkspacePageTest Extends %RegisteredObject
{
/// Run against an acceptance instance and roll back all synthetic records afterward.
ClassMethod Run()
{
    tstart
    try {
        set plan=##class(BasketRescue.TransferPlan).%New(),plan.OrderKey="PAGE-BENCH",plan.InventoryUID="PAGE-BENCH"
        $$$ThrowOnError(plan.%Save())
        for i=1:1:1000 {
            set receipt=##class(BasketRescue.Reservation).%New(),receipt.OrderKey="PAGE-BENCH-"_i,receipt.PlanId=plan.%Id()
            $$$ThrowOnError(receipt.%Save())
            set expected(receipt.%Id())=1
            if i=1 { set first=receipt.%Id() }
        }
        set start=$zh,legacy=##class(BasketRescue.Workspace).Snapshot(),bytes=$length(legacy.%ToJSON()),elapsed=$zh-start
        set start=$zh,page=##class(BasketRescue.Workspace).Snapshot("records"),size=$length(page.%ToJSON()),time=$zh-start
        write !,"Legacy bytes=",bytes," seconds=",elapsed," page bytes=",size," seconds=",time,!
        if (size>=bytes)||(page.receipts.%Size()'=25) { throw ##class(%Exception.General).%New("Unbounded first page") }
        for {
            set it=page.receipts.%GetIterator()
            while it.%GetNext(.i,.row) {
                set id=row.reservationId
                if $data(seen(id)) { throw ##class(%Exception.General).%New("Duplicate receipt") }
                set seen(id)=1
                kill expected(id)
            }
            if page.nextCursor="" { quit }
            set page=##class(BasketRescue.Workspace).Snapshot("records","",page.nextCursor)
        }
        if $data(expected) { throw ##class(%Exception.General).%New("Missing receipts") }
        set old=##class(BasketRescue.Workspace).Snapshot("receipt",first).receipts.%Get(0)
        if old.reservationId'=first { throw ##class(%Exception.General).%New("Receipt link failed") }
        set risks=##class(BasketRescue.Workspace).Snapshot("risks"),it=risks.risks.%GetIterator()
        while it.%GetNext(.i,.row) {
            if row.scenarios.%Size() { throw ##class(%Exception.General).%New("List calculated routes") }
            if row.orderId="BR-DEMO-001" {
                set detail=##class(BasketRescue.Workspace).Snapshot("orders",row.orderId)
                if detail.risks.%Get(0).scenarios.%Size()'=3 { throw ##class(%Exception.General).%New("Order comparison missing") }
            }
        }
        // Create three pages of sales orders and native shortage Issues. Add a second Issue to one order to test deduplication.
        set baseCount=risks.openOrders
        set sample=##class(%DynamicObject).%FromJSONFile(##class(BasketRescue.Assets).DataFile("order.json"))
        for i=1:1:56 {
            set sample.orderId="BR-PAGE-RISK-"_i
            $$$ThrowOnError(##class(BasketRescue.Import).Load(sample))
            set expectedRisk(sample.orderId)=1
            for dup=1:1:$select(i=1:2,1:1) {
                set row=##class(%SQL.Statement).%ExecDirect(,"INSERT INTO SC_Data.Issue (uid,status,triggerType,triggerObjectId,impactedObjectType,impactedObjectId,severity) VALUES (?,'open','KPI','BasketRescueShortOrders','SalesOrder',?,1)",sample.orderId_"-"_dup,sample.orderId)
                if row.%SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(row.%SQLCODE,row.%Message) }
            }
        }
        set cursor=""
        for {
            set page=##class(BasketRescue.Workspace).Snapshot("risks","",cursor)
            if page.openOrders'=(baseCount+56) { throw ##class(%Exception.General).%New("Open order count not distinct") }
            set it=page.risks.%GetIterator()
            while it.%GetNext(.i,.row) {
                if $data(seenRisk(row.orderId)) { throw ##class(%Exception.General).%New("Repeated risk order") }
                set seenRisk(row.orderId)=1
                kill expectedRisk(row.orderId)
            }
            set cursor=page.nextCursor quit:cursor=""
        }
        if $data(expectedRisk) { throw ##class(%Exception.General).%New("Risk cursor skipped orders") }
    } catch err { trollback 1 throw err }
    trollback 1
    write !,"BR_PAGING_OK",!
}
}
