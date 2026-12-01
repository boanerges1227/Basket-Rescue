/// Read-only projections of shortage alerts, simulated routes and saved transfer receipts.
Class BasketRescue.Workspace Extends %CSP.REST
{

Parameter UseSession As %Integer = 0;

XData UrlMap
{
<Routes>
  <Route Url="/" Method="GET" Call="Index"/>
  <Route Url="/app.js" Method="GET" Call="Script"/>
  <Route Url="/styles.css" Method="GET" Call="Styles"/>
  <Route Url="/allocation" Method="GET" Call="Allocation"/>
  <Route Url="/lots/next" Method="GET" Call="NextLot"/>
  <Route Url="/data" Method="GET" Call="Data"/>
</Routes>
}

/// Serve one of the three fixed assets installed alongside the durable database.
ClassMethod Asset(name As %String, mime As %String) As %Status [ Private ]
{
    set %response.ContentType=mime
    do %response.SetHeader("X-Content-Type-Options","nosniff")
    do %response.SetHeader("Cache-Control","no-cache")
    do %response.SetHeader("Content-Security-Policy","default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; object-src 'none'; base-uri 'none'; frame-ancestors 'self'")
    set file=##class(%Stream.FileBinary).%New()
    set sc=file.LinkToFile($system.Util.DataDirectory()_"basket-rescue-web/"_name)
    if $$$ISERR(sc) { quit sc }
    do file.OutputToDevice()
    quit $$$OK
}

/// Serve the workspace entry point.
ClassMethod Index() As %Status { quit ..Asset("index.html","text/html; charset=utf-8") }

/// Serve the browser navigation and views.
ClassMethod Script() As %Status { quit ..Asset("app.js","application/javascript; charset=utf-8") }

/// Serve the workspace stylesheet.
ClassMethod Styles() As %Status { quit ..Asset("styles.css","text/css; charset=utf-8") }

/// Return the dated allocation replay without changing inventory or event history.
/// 按场景快照比较等待与调货，查询不修改库存或事件。
ClassMethod Allocation() As %Status
{
    set %response.ContentType="application/json"
    do %response.SetHeader("Cache-Control","no-store")
    try {
        set preview=##class(BasketRescue.Allocation).Preview()
        do preview.%ToJSON()
    } catch problem {
        set %response.Status="503 Service Unavailable"
        write "{""error"":""Shared-stock inputs are unavailable.""}"
    }
    quit $$$OK
}

/// Find a shippable CrunchCo lot in the official inventory snapshot.
/// 在官方库存中查询满足剩余保质期要求的下一批货品。
ClassMethod NextLot() As %Status
{
    quit ##class(BasketRescue.CrunchCoLots).Serve()
}

/// Return a fresh projection on each request. Asset routes cannot invoke database commands.
ClassMethod Data() As %Status
{
    set %response.ContentType="application/json"
    do %response.SetHeader("Cache-Control","no-store")
    try {
        set payload=..Snapshot()
        do payload.%ToJSON()
    } catch problem {
        set %response.Status="500 Internal Server Error"
        write "{""error"":""Unable to read the SCO workspace""}"
    }
    quit $$$OK
}

/// Join open KPI issues to immutable order snapshots; compute comparisons using the CLI's decision engine.
ClassMethod Snapshot() As %DynamicObject
{
    set data={}, data.risks=[], data.receipts=[]
    set spec=##class(BasketRescue.Transfer).Config()
    set shelf=##class(BasketRescue.ShelfOrder).Project()
    if $isobject(shelf) { set data.shelfOrder=shelf }
    set data.clock=spec.clock, data.cutoff=spec.carrierCutoffMinutes
    set data.dispatchMinute=spec.webDispatchMinute
    set data.supplierArrival=spec.supplierArrivalMinutes, data.supplierQuantity=spec.supplierQuantity
    set inventory=##class(SC.Data.ProductInventory).uidIndexOpen(##class(BasketRescue.Transfer).#DemoInventory,0)
    if $isobject(inventory) {
        set stock={}, stock.warehouse=inventory.siteLocationId,stock.sku=inventory.productId
        set stock.onHand=+inventory.quantity,stock.reserved=+inventory.quantityReserved
        set data.stock=stock
    }
    &sql(DECLARE risks CURSOR FOR SELECT uid, impactedObjectId, severity FROM SC_Data.Issue
        WHERE triggerType='KPI' AND triggerObjectId='BasketRescueShortOrders'
        AND impactedObjectType='SalesOrder' AND status='open' ORDER BY severity, impactedObjectId)
    &sql(OPEN risks)
    while SQLCODE=0 {
        &sql(FETCH risks INTO :issueId,:orderId,:severity)
        if SQLCODE'=0 { quit }
        set row=##class(BasketRescue.Import).Inspect(orderId,1)
        set row.issueId=issueId,row.severity=+severity,row.scenarios=[]
        set orderSpec=##class(BasketRescue.Transfer).ForOrder(orderId,.inv)
        if $isobject(orderSpec) {
            set row.clock=orderSpec.clock,row.source=orderSpec.fromWarehouse, row.confirmMinute=orderSpec.webConfirmationMinute
            do ##class(BasketRescue.Transfer).PreviewRoutes(orderSpec,inv)
            set it=orderSpec.scenarios.%GetIterator()
            while it.%GetNext(.i,.route) {
                do row.scenarios.%Push(##class(BasketRescue.Dispatch).Compare(row,orderSpec,route))
            }
        }
        do data.risks.%Push(row)
    }
    if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
    &sql(CLOSE risks)

    &sql(DECLARE receipts CURSOR FOR SELECT ID FROM BasketRescue.Reservation ORDER BY ID DESC)
    &sql(OPEN receipts)
    while SQLCODE=0 {
        &sql(FETCH receipts INTO :id)
        if SQLCODE'=0 { quit }
        set reservation=##class(BasketRescue.Reservation).%OpenId(id,0)
        set receipt=reservation.Receipt("confirmed")
        set plan=##class(BasketRescue.TransferPlan).%OpenId(reservation.PlanId,0)
        set receipt.clock=plan.ScenarioClock
        do data.receipts.%Push(receipt)
    }
    if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
    &sql(CLOSE receipts)
    quit data
}
}
