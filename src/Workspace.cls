/// Read-only projections of shortage alerts, simulated routes and saved transfer receipts.
Class BasketRescue.Workspace Extends %CSP.REST
{

Parameter UseSession As %Integer = 0;

XData UrlMap
{
<Routes>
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
  <Route Url="/allocation" Method="GET" Call="Allocation"/>
  <Route Url="/lots/next" Method="GET" Call="NextLot"/>
  <Route Url="/data" Method="GET" Call="Data"/>
</Routes>
}

/// 静态文件已编码为 UTF-8，直接输出原始字节可避免 CSP 对文本样式表二次编码。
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

/// Serve the workspace entry point.
ClassMethod Index() As %Status { quit ..Asset("index.html","text/html; charset=utf-8") }

/// 从固定路径读取 i18n 双语界面资源。
ClassMethod LanguageScript() As %Status { quit ..Asset("i18n.js","application/javascript; charset=utf-8") }

/// 从固定路径读取 i18n-command 双语界面资源。
ClassMethod CommandLanguage() As %Status { quit ..Asset("i18n-command.js","application/javascript; charset=utf-8") }

/// 从固定路径读取 i18n-purchase 双语界面资源。
ClassMethod PurchaseLanguage() As %Status { quit ..Asset("i18n-purchase.js","application/javascript; charset=utf-8") }

/// 从固定路径读取 i18n-warehouse 双语界面资源。
ClassMethod WarehouseLanguage() As %Status { quit ..Asset("i18n-warehouse.js","application/javascript; charset=utf-8") }

/// 提供仓库指挥台的固定资源 command.js。
ClassMethod CommandScript() As %Status { quit ..Asset("command.js","application/javascript; charset=utf-8") }

/// 提供仓库指挥台的固定资源 command.css。
ClassMethod CommandStyle() As %Status { quit ..Asset("command.css","text/css; charset=utf-8") }

/// 提供仓库指挥台的固定资源 forecast.js。
ClassMethod ForecastScript() As %Status { quit ..Asset("forecast.js","application/javascript; charset=utf-8") }

/// 提供仓库指挥台的固定资源 lifecycle.js。
ClassMethod LifecycleScript() As %Status { quit ..Asset("lifecycle.js","application/javascript; charset=utf-8") }

/// 读取一张订单的职责、处置与签收历史。
ClassMethod Lifecycle() As %Status { quit ##class(BasketRescue.Lifecycle).Serve() }

/// 以文件流返回离线回放，保留全部逐日预测和留出集结果。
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

/// 提供采购绩效的只读下钻界面与数据。
ClassMethod SupplierScript() As %Status { quit ..Asset("suppliers.js","application/javascript; charset=utf-8") }
/// 读取正式采购数据的供应商、采购订单或商品明细。
ClassMethod Suppliers() As %Status { quit ##class(BasketRescue.SupplierPerformance).Serve() }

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

/// 关联缺料 Issue、订单与调拨凭据。列表按稳定游标分页，打开订单后计算备选运输方案。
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
    // 空参数保留原接口。网页使用定长游标分页，只在单据详情计算候选运输路线。
    set condition=" FROM BasketRescue.OpenShortages WHERE 1=1"
    set totals=##class(%SQL.Statement).%ExecDirect(,"SELECT COUNT(DISTINCT impactedObjectId) AS N"_condition)
    if totals.%Next() { set data.openOrders=+totals.N }
    set totals=##class(%SQL.Statement).%ExecDirect(,"SELECT COUNT(*) AS N, COUNT(DISTINCT CASE WHEN ShipmentUID IS NOT NULL AND DispatchMinute<=CutoffAtDispatch THEN OrderKey END) AS Saved FROM BasketRescue.Reservation")
    if totals.%Next() { set data.receiptCount=+totals.N,data.savedOrders=+totals.Saved }
    if view="warehouse" {
        // 读取实际采购事实、SCO 气象告警及已构建立方体，不在页面中硬编码指标。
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
