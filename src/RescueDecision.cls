/// Freeze multi-order decisions and retrieve subsequent SCO shipping and delivery evidence separately.
Class BasketRescue.RescueDecision Extends %Persistent
{
Property DecisionKey As %String(MAXLEN=64) [ Required ];
Property Actor As %String(MAXLEN=60);
Property SavedUTC As %String;
Property Strategy As %String;
Property Frozen As %Stream.GlobalCharacter;
Index KeyIdx On DecisionKey [ Unique ];

/// Hash the deterministic snapshot JSON for use in URLs and optimistic version checks.
ClassMethod Digest(value As %String) As %String
{
    set bytes=$system.Encryption.SHAHash(256,$zconvert(value,"O","UTF8")),out=""
    for i=1:1:$length(bytes) { set out=out_$extract($zhex($ascii(bytes,i)+256),2,3) }
    quit $zconvert(out,"L")
}

/// Validate bounded budgets and order identifiers for both previews and saved decisions.
ClassMethod Valid(budget As %String, pinned As %String) As %Boolean
{
    quit ((budget="")||($match(budget,"^(0|[1-9][0-9]{0,8})$")))&&((pinned="")||$match(pinned,"^[A-Za-z][A-Za-z0-9_-]{0,59}$"))
}

/// Use business inputs for the fingerprint so unchanged data keeps the same version between requests.
ClassMethod Version() As %String
{
    set snapshot=##class(BasketRescue.RescueImpact).Snapshot()
    quit ..Digest(snapshot.%ToJSON())
}

/// Compare both candidates against the same inputs, identifying synthetic benchmark data separately.
ClassMethod Preview(budget As %String = "", pinned As %String = "", bench As %Boolean = 0) As %DynamicObject
{
    if bench {
        set snapshot={},snapshot.spec=##class(BasketRescue.Allocation).Fixture("rescue-ten.json")
        set snapshot.impact={"source":"benchmark","lines":[],"eventId":"BR-BENCH","observedUTC":""}
    } else { set snapshot=##class(BasketRescue.RescueImpact).Snapshot() }
    set version=..Digest(snapshot.%ToJSON())
    set result=##class(BasketRescue.RescuePlanner).Compare(snapshot.spec,budget,pinned)
    set result.version=version,result.spec=snapshot.spec,result.impact=snapshot.impact,result.pinned=pinned
    if budget="" { do result.%Set("budget","","null") } else { set result.budget=+budget }
    quit result
}

/// Limit saves to an operator session for a participating order. Inventory changes use the order transaction.
ClassMethod Save(cmd As %DynamicObject, order As %String, actor As %String) As %DynamicObject
{
    set bad={"error":"Invalid decision parameters."}
    if cmd.%GetTypeOf("budget")="null" { set budget="" } else { set budget=cmd.budget }
    set pinned=cmd.pinned,strategy=cmd.strategy
    if '..Valid(budget,pinned)||('$match(cmd.version,"^[a-f0-9]{64}$")) { quit bad }
    if (strategy'="deadline")&&(strategy'="whole-orders") { quit bad }
    set key=..Digest(cmd.version_"|"_budget_"|"_pinned_"|"_strategy)
    lock +^BasketRescueSave(key):5
    if '$test { quit {"error":"Decision busy. Retry."} }
    try {
        set record=..KeyIdxOpen(key,0)
        if $isobject(record) {
            // Return the original decision on retry, including after stock changes, subject to order scope.
            set view=##class(%DynamicObject).%FromJSON(record.Frozen)
        } else { set view=..Preview(budget,pinned) }
        set result={"error":"Order is outside this decision."}
        if ..Contains(view.spec.orders,order) {
            if view.version'=cmd.version { set result={"error":"Decision inputs changed.","status":"requote","reason":"decision-changed"} }
            elseif '..Chosen(view,strategy) { set result={"error":"Candidate is not eligible."} }
            else {
                if '$isobject(record) {
                    set record=..%New(),record.DecisionKey=key,record.Actor=actor,record.Strategy=strategy
                    set record.SavedUTC=$zdatetime($ztimestamp,3,1,3)_"Z"
                    do view.%ToJSON(record.Frozen)
                    $$$ThrowOnError(record.%Save())
                }
                set result={},result.id=key,result.savedUTC=record.SavedUTC
            }
        }
    } catch err { lock -^BasketRescueSave(key) throw err }
    lock -^BasketRescueSave(key)
    quit result
}

/// Find the eligible selected strategy for the order handoff.
ClassMethod Chosen(view As %DynamicObject, strategy As %String) As %DynamicObject
{
    set it=view.candidates.%GetIterator(),chosen=""
    while it.%GetNext(.i,.option) { if (option.strategy=strategy)&&option.eligible { set chosen=option quit } }
    quit chosen
}

/// Check membership in the input orders or the fulfilled rows of a selected strategy.
ClassMethod Contains(rows As %DynamicArray, order As %String, complete As %Boolean = 0) As %Boolean
{
    set it=rows.%GetIterator(),found=0
    while it.%GetNext(.i,.row) { if (row.orderId=order)&&('complete||row.fulfilled) { set found=1 quit } }
    quit found
}

/// Read the frozen inputs and live fulfillment evidence for the same native order IDs.
ClassMethod Read(id As %String) As %DynamicObject
{
    set record=..KeyIdxOpen(id,0)
    if '$isobject(record) { quit {"error":"Decision not found."} }
    set out={},out.id=id,out.preview=##class(%DynamicObject).%FromJSON(record.Frozen),out.strategy=record.Strategy
    set out.actor=record.Actor,out.savedUTC=record.SavedUTC,out.actual=[]
    set it=out.preview.spec.orders.%GetIterator()
    while it.%GetNext(.i,.row) { do out.actual.%Push(##class(BasketRescue.Lifecycle).Report(row.orderId)) }
    quit out
}

/// Recheck the selection, stock, lots, ETA and allocation version before quoting an order.
ClassMethod Check(id As %String, order As %String) As %DynamicObject
{
    set result={"current":false,"reason":"decision-changed"},result.order=order
    set record=..KeyIdxOpen(id,0)
    if '$isobject(record) { quit result }
    set view=##class(%DynamicObject).%FromJSON(record.Frozen),choice=..Chosen(view,record.Strategy)
    if '$isobject(choice) { quit result }
    if '..Contains(choice.orders,order,1) { set result.reason="order-not-selected" quit result }
    if view.version=..Version() {
        do result.%Set("current",1,"boolean")
        set result.reason="",result.version=view.version,it=choice.orders.%GetIterator()
        while it.%GetNext(.i,.row) { if row.orderId=order { set result.components=row.components quit } }
    }
    quit result
}

/// Expose read-only projections through SCO. Save and quote commands use the authenticated local session.
ClassMethod Serve(mode As %String, id As %String = "") As %Status
{
    set %response.ContentType="application/json"
    do %response.SetHeader("Cache-Control","no-store")
    set budget=$get(%request.Data("budget",1)),pinned=$get(%request.Data("pinned",1)),order=$get(%request.Data("order",1))
    if (mode="preview")&&('..Valid(budget,pinned)) { set %response.Status="400 Bad Request" write "{}" quit $$$OK }
    if (mode'="preview")&&('$match(id,"^[a-f0-9]{64}$")) { set %response.Status="404 Not Found" write "{}" quit $$$OK }
    try {
        if mode="preview" { set result=..Preview(budget,pinned,$get(%request.Data("benchmark",1))="1") }
        elseif mode="read" { set result=..Read(id) }
        else { set result=..Check(id,order) }
        if result.%IsDefined("error") { set %response.Status="404 Not Found" }
        do result.%ToJSON()
    } catch err { set %response.Status="503 Service Unavailable" write "{""error"":""Rescue data unavailable.""}" }
    quit $$$OK
}
}
