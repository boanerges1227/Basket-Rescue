/// Read-only projections of shortage alerts, simulated routes and saved transfer receipts.
Class BasketRescue.Workspace Extends %CSP.REST
{

Parameter UseSession As %Integer = 0;

XData UrlMap
{
<Routes>
  <Route Url="/dual.js" Method="GET" Call="DualScript"/>
  <Route Url="/dual.css" Method="GET" Call="DualStyle"/>
  <Route Url="/inbound.json" Method="GET" Call="InboundSnapshot"/>
  <Route Url="/coverage.js" Method="GET" Call="CoverageScript"/>
  <Route Url="/coverage-risk.js" Method="GET" Call="CoverageRiskScript"/>
  <Route Url="/coverage-review.js" Method="GET" Call="CoverageReviewScript"/>
  <Route Url="/coverage-view.js" Method="GET" Call="CoverageViewScript"/>
  <Route Url="/coverage.css" Method="GET" Call="CoverageStyle"/>
  <Route Url="/desk-rules.js" Method="GET" Call="DeskRules"/>
  <Route Url="/desk-ai.js" Method="GET" Call="DeskAI"/>
  <Route Url="/desk.js" Method="GET" Call="DeskScript"/>
  <Route Url="/desk.css" Method="GET" Call="DeskStyle"/>
  <Route Url="/sales.json" Method="GET" Call="SalesSnapshot"/>
  <Route Url="/docs" Method="GET" Call="Docs"/>
  <Route Url="/docs.js" Method="GET" Call="DocsScript"/>
  <Route Url="/docs.css" Method="GET" Call="DocsStyle"/>
  <Route Url="/openapi.json" Method="GET" Call="OpenAPI"/>
  <Route Url="/" Method="GET" Call="Index"/>
  <Route Url="/i18n.js" Method="GET" Call="LanguageScript"/>
  <Route Url="/i18n-command.js" Method="GET" Call="CommandLanguage"/>
  <Route Url="/i18n-purchase.js" Method="GET" Call="PurchaseLanguage"/>
  <Route Url="/i18n-warehouse.js" Method="GET" Call="WarehouseLanguage"/>
  <Route Url="/command.js" Method="GET" Call="CommandScript"/>
  <Route Url="/command.css" Method="GET" Call="CommandStyle"/>
  <Route Url="/forecast.js" Method="GET" Call="ForecastScript"/>
  <Route Url="/lifecycle.js" Method="GET" Call="LifecycleScript"/>
  <Route Url="/lifecycle" Method="GET" Call="Lifecycle"/>
  <Route Url="/forecast-data" Method="GET" Call="ForecastData"/>
  <Route Url="/suppliers.js" Method="GET" Call="SupplierScript"/>
  <Route Url="/suppliers" Method="GET" Call="Suppliers"/>
  <Route Url="/app.js" Method="GET" Call="Script"/>
  <Route Url="/styles.css" Method="GET" Call="Styles"/>
  <Route Url="/rescue.js" Method="GET" Call="RescueScript"/>
  <Route Url="/rescue" Method="GET" Call="RescuePreview"/>
  <Route Url="/rescue-decisions/:id/check" Method="GET" Call="RescueCheck"/>
  <Route Url="/rescue-decisions/:id" Method="GET" Call="RescueRead"/>
  <Route Url="/allocation" Method="GET" Call="Allocation"/>
  <Route Url="/lots/next" Method="GET" Call="NextLot"/>
  <Route Url="/data" Method="GET" Call="Data"/>
</Routes>
}

/// Serve the explorer with the console CSP. 复用工作台的安全策略和双语资源。
ClassMethod Docs() As %Status { quit ..Asset("docs.html","text/html; charset=utf-8") }
/// Load the interactive client. 加载交互式接口工具。
ClassMethod DocsScript() As %Status { quit ..Asset("docs.js","application/javascript; charset=utf-8") }
/// Load explorer styles. 加载操作面板样式。
ClassMethod DocsStyle() As %Status { quit ..Asset("docs.css","text/css; charset=utf-8") }
/// Resolve this dispatch class dynamically. 使用当前调度类获取最新接口定义。
ClassMethod OpenAPI() As %Status { quit ##class(BasketRescue.ApiDocs).Serve(..%ClassName(1)) }

/// Stream UTF-8 assets unchanged to avoid a second CSP character conversion.
ClassMethod Asset(name As %String, mime As %String) As %Status [ Private ]
{
    set %response.ContentType=mime,%response.NoCharSetConvert=1
    do %response.SetHeader("X-Content-Type-Options","nosniff")
    do %response.SetHeader("Cache-Control","no-cache")
    do %response.SetHeader("Content-Security-Policy","default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; object-src 'none'; base-uri 'none'; frame-ancestors 'self'")
    set file=##class(%Stream.FileBinary).%New()
    set sc=file.LinkToFile($system.Util.DataDirectory()_"basket-rescue-web/"_name)
    if $$$ISERR(sc) { quit sc }
    do file.OutputToDevice()
    quit $$$OK
}

/// 提供齐套决策台只读资源 coverage.js。
ClassMethod CoverageScript() As %Status { quit ..Asset("coverage.js","application/javascript; charset=utf-8") }

/// 双料只读试算器。
ClassMethod DualScript() As %Status { quit ..Asset("dual.js","application/javascript; charset=utf-8") }

/// 双料复核布局。
ClassMethod DualStyle() As %Status { quit ..Asset("dual.css","text/css; charset=utf-8") }

/// 采购跟进快照，未签收发运不抵扣库存。
ClassMethod InboundSnapshot() As %Status { quit ..Asset("inbound.json","application/json; charset=utf-8") }

/// 提供齐套决策台只读资源 coverage-risk.js。
ClassMethod CoverageRiskScript() As %Status { quit ..Asset("coverage-risk.js","application/javascript; charset=utf-8") }

/// 提供齐套决策台只读资源 coverage-review.js。
ClassMethod CoverageReviewScript() As %Status { quit ..Asset("coverage-review.js","application/javascript; charset=utf-8") }

/// 提供齐套决策台只读资源 coverage-view.js。
ClassMethod CoverageViewScript() As %Status { quit ..Asset("coverage-view.js","application/javascript; charset=utf-8") }

/// 提供齐套决策台只读资源 coverage.css。
ClassMethod CoverageStyle() As %Status { quit ..Asset("coverage.css","text/css; charset=utf-8") }

/// 只读提供决策台资源 desk-rules.js。
ClassMethod DeskRules() As %Status { quit ..Asset("desk-rules.js","application/javascript; charset=utf-8") }

/// 只读提供决策台资源 desk-ai.js。
ClassMethod DeskAI() As %Status { quit ..Asset("desk-ai.js","application/javascript; charset=utf-8") }

/// 只读提供决策台资源 desk.js。
ClassMethod DeskScript() As %Status { quit ..Asset("desk.js","application/javascript; charset=utf-8") }

/// 只读提供决策台资源 desk.css。
ClassMethod DeskStyle() As %Status { quit ..Asset("desk.css","text/css; charset=utf-8") }

/// 只读提供决策台资源 sales.json。
ClassMethod SalesSnapshot() As %Status { quit ..Asset("sales.json","application/json; charset=utf-8") }

/// Serve the multi-order rescue browser module.
ClassMethod RescueScript() As %Status { quit ..Asset("rescue.js","application/javascript; charset=utf-8") }
/// Compare both strategies using current native data.
ClassMethod RescuePreview() As %Status { quit ##class(BasketRescue.RescueDecision).Serve("preview") }
/// Read a saved decision and subsequent fulfillment evidence.
ClassMethod RescueRead(id As %String) As %Status { quit ##class(BasketRescue.RescueDecision).Serve("read",id) }
/// Check whether the selected order can still use its saved decision.
ClassMethod RescueCheck(id As %String) As %Status { quit ##class(BasketRescue.RescueDecision).Serve("check",id) }

/// Serve the workspace entry point.
ClassMethod Index() As %Status { quit ..Asset("index.html","text/html; charset=utf-8") }

/// Serve workspace language resources.
ClassMethod LanguageScript() As %Status { quit ..Asset("i18n.js","application/javascript; charset=utf-8") }

/// Serve command-center translations.
ClassMethod CommandLanguage() As %Status { quit ..Asset("i18n-command.js","application/javascript; charset=utf-8") }

/// Serve procurement translations.
ClassMethod PurchaseLanguage() As %Status { quit ..Asset("i18n-purchase.js","application/javascript; charset=utf-8") }

/// Serve warehouse translations.
ClassMethod WarehouseLanguage() As %Status { quit ..Asset("i18n-warehouse.js","application/javascript; charset=utf-8") }

/// Serve the command-center browser module.
ClassMethod CommandScript() As %Status { quit ..Asset("command.js","application/javascript; charset=utf-8") }

/// Serve the command-center stylesheet.
ClassMethod CommandStyle() As %Status { quit ..Asset("command.css","text/css; charset=utf-8") }

/// Serve the forecast module.
ClassMethod ForecastScript() As %Status { quit ..Asset("forecast.js","application/javascript; charset=utf-8") }

/// Serve the lifecycle module.
ClassMethod LifecycleScript() As %Status { quit ..Asset("lifecycle.js","application/javascript; charset=utf-8") }

/// Read ownership, actions and customer acceptance for one order.
ClassMethod Lifecycle() As %Status { quit ##class(BasketRescue.Lifecycle).Serve() }

/// Stream the complete daily forecast replay and holdout results.
ClassMethod ForecastData() As %Status
{
    set %response.ContentType="application/json; charset=utf-8",%response.NoCharSetConvert=1
    do %response.SetHeader("Cache-Control","no-cache")
    set stream=##class(%Stream.FileBinary).%New()
    set sc=stream.LinkToFile(##class(BasketRescue.Assets).DataFile("forecast-replay.json"))
    if $$$ISERR(sc) { quit sc }
    do stream.OutputToDevice()
    quit $$$OK
}

/// Serve the browser navigation and views.
ClassMethod Script() As %Status { quit ..Asset("app.js","application/javascript; charset=utf-8") }

/// Serve the procurement drill-down interface.
ClassMethod SupplierScript() As %Status { quit ..Asset("suppliers.js","application/javascript; charset=utf-8") }
/// Read native supplier, purchase order or product detail.
ClassMethod Suppliers() As %Status { quit ##class(BasketRescue.SupplierPerformance).Serve() }

/// Serve the workspace stylesheet.
ClassMethod Styles() As %Status { quit ..Asset("styles.css","text/css; charset=utf-8") }

/// Return the dated allocation replay without changing inventory or event history.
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
        set view=$get(%request.Data("view",1)),key=$get(%request.Data("key",1)),after=$get(%request.Data("after",1))
        if (view'="")&&($listfind($listbuild("home","risks","records","receipt","orders","warehouse","command"),view)=0) { set %response.Status="400 Bad Request" write "{}" quit }
        if ($length(key)>120)||($length(after)>120)||((view="records")&&(after'="")&&(after'?1.18N))||((view="receipt")&&(key'?1.18N)) { set %response.Status="400 Bad Request" write "{}" quit }
        if view="command" {
            set filter=$get(%request.Data("filter",1),"all")
            if ((after'="")&&(after'?1.9N))||('$listfind($listbuild("all","open","unassigned","exceptions"),filter)) { set %response.Status="400 Bad Request" write "{}" quit }
            set payload=##class(BasketRescue.Command).Project(key,+after,filter)
        } else { set payload=..Snapshot(view,key,after) }
        do payload.%ToJSON()
    } catch problem {
        set %response.Status="500 Internal Server Error"
        write "{""error"":""Unable to read the SCO workspace""}"
    }
    quit $$$OK
}

/// Join shortage issues to orders and transfers. Use stable cursors and calculate routes for the selected order.
ClassMethod Snapshot(view As %String = "", key As %String = "", after As %String = "") As %DynamicObject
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
    // Keep the original full projection for empty requests. Detail pages calculate routes on demand.
    set condition=" FROM BasketRescue.OpenShortages WHERE 1=1"
    set totals=##class(%SQL.Statement).%ExecDirect(,"SELECT COUNT(DISTINCT impactedObjectId) AS N"_condition)
    if totals.%Next() { set data.openOrders=+totals.N }
    set totals=##class(%SQL.Statement).%ExecDirect(,"SELECT COUNT(*) AS N, COUNT(DISTINCT CASE WHEN ShipmentUID IS NOT NULL AND DispatchMinute<=CutoffAtDispatch THEN OrderKey END) AS Saved FROM BasketRescue.Reservation")
    if totals.%Next() { set data.receiptCount=+totals.N,data.savedOrders=+totals.Saved }
    if view="warehouse" {
        // Read procurement, weather alerts and cube results from SCO.
        set data.suppliers=##class(BasketRescue.SupplierPerformance).Report("","",.code).suppliers
        set mode=$select(key="live":"live",1:"replay")
        set data.weather=##class(BasketRescue.Humidity).Report(mode)
        set data.shortLife=^BasketRescueWarehouseSummary("shortLife")
        quit data
    }
    if view="receipt" {
        set receipt=##class(BasketRescue.Reservation).%OpenId(key,0)
        if $isobject(receipt) { set order=receipt.OrderKey } else { set order="" }
    } else { set order=key }
    if (view="")||(view="risks")||(view="orders")||(view="receipt") {
        set sql="SELECT "_$select(view="risks":"TOP 26 ",1:"")_"impactedObjectId,MIN(uid) AS IssueId,MIN(severity) AS RiskLevel"_condition
        set sql=sql_$select((view="risks")&&(after=""):"",(view="risks"):" AND impactedObjectId>?",view'="":" AND impactedObjectId=?",1:"")_" GROUP BY impactedObjectId ORDER BY impactedObjectId"
        if (view="")||((view="risks")&&(after="")) { set rows=##class(%SQL.Statement).%ExecDirect(,sql) } else { set rows=##class(%SQL.Statement).%ExecDirect(,sql,$select(view="risks":after,1:order)) }
        while rows.%Next() {
            if (view="risks")&&(data.risks.%Size()=25) { set data.nextCursor=data.risks.%Get(24).orderId quit }
            set orderId=rows.impactedObjectId,issueId=rows.IssueId,severity=rows.RiskLevel
            set row=##class(BasketRescue.Import).Inspect(orderId,1)
            set row.issueId=issueId,row.severity=+severity,row.scenarios=[]
            set orderSpec=""
            if (view="")||(view="orders") { set orderSpec=##class(BasketRescue.Transfer).ForOrder(orderId,.inv) }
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
        if rows.%SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(rows.%SQLCODE,rows.%Message) }
    }
    if view="risks" { quit data }
    set sql="SELECT "_$select(view="records":"TOP 26 ",1:"")_"ID FROM BasketRescue.Reservation"
    set clause=$select(view="receipt":" WHERE ID=?",view="orders":" WHERE OrderKey=?",view="home":" WHERE OrderKey=?",view="records"&&(after'=""):" WHERE ID<?",1:"")
    set sql=sql_clause_" ORDER BY ID DESC"
    if clause="" { set rows=##class(%SQL.Statement).%ExecDirect(,sql) } else { set rows=##class(%SQL.Statement).%ExecDirect(,sql,$select(view="home":"BR-LOT-001",view="records":after,1:key)) }
    while rows.%Next() {
        if (view="records")&&(data.receipts.%Size()=25) { set data.nextCursor=data.receipts.%Get(24).reservationId quit }
        set id=rows.ID
        set reservation=##class(BasketRescue.Reservation).%OpenId(id,0)
        set receipt=reservation.Receipt("confirmed")
        set plan=##class(BasketRescue.TransferPlan).%OpenId(reservation.PlanId,0)
        set receipt.clock=plan.ScenarioClock
        do data.receipts.%Push(receipt)
    }
    if rows.%SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(rows.%SQLCODE,rows.%Message) }
    quit data
}
}
