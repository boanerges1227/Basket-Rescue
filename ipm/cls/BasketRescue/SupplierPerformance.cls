/// Report on-time, in-full purchase orders by supplier using native line receipt evidence from the official snapshot.
Class BasketRescue.SupplierPerformance Extends %RegisteredObject
{

/// Commit the four tables and snapshot facts together, build the cube and register the business KPI idempotently through SCO.
ClassMethod Refresh()
{
    lock +^BasketRescueSupplierRefresh:60
    if '$test { throw ##class(%Exception.General).%New("Supplier refresh is busy") }
    set depth=$tlevel
    try {
        tstart
        // Rebuild application-owned facts only. Retain native purchase orders and shipments and validate their fields.
        &sql(DELETE FROM BasketRescue.SupplierOrder)
        if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
        do ##class(BasketRescue.SupplierImport).LoadNative(##class(BasketRescue.Assets).DataFile("crunchco/supplier-sources.json"))
        do ##class(BasketRescue.ForecastETA).CaptureLinked()
        tcommit
        $$$ThrowOnError(##class(%DeepSee.Utils).%BuildCube("BasketRescueSupplier"))
        set spec=##class(%DynamicObject).%FromJSONFile(##class(BasketRescue.Assets).DataFile("supplier-kpi.json"))
        if '##class(SC.Core.Analytics.KPI.KpiDefinition).nameIDXExists(spec.name) {
            do ##class(SC.Core.API.KPI.KpiApiImpl).CreateKpiDefinition(spec)
        }
        if '##class(SC.Core.Analytics.KPI.KpiDefinition).nameIDXExists(spec.name) {
            throw ##class(%Exception.General).%New("Missing supplier KPI "_spec.name)
        }
    } catch problem {
        if $tlevel>depth { trollback 1 }
        lock -^BasketRescueSupplierRefresh
        throw problem
    }
    lock -^BasketRescueSupplierRefresh
}

/// Return supplier summaries, orders or native receipt details. Put outstanding orders first for warehouse follow-up.
ClassMethod Report(supplier As %String, order As %String, Output code As %Integer) As %DynamicObject
{
    set code=200,result={},result.asOf=##class(BasketRescue.CrunchCoLots).#SnapshotDate
    if ((supplier'="")&&(supplier'?1"SUP-"4N))||((order'="")&&((supplier="")||($length(order)>80))) {
        set code=400
        quit {"error":"Invalid supplier or order context"}
    }
    if order'="" {
        &sql(SELECT Detail INTO :detail FROM BasketRescue.SupplierOrder WHERE Supplier=:supplier AND OrderUID=:order)
        if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
        if SQLCODE=100 { set code=404 quit {"error":"Purchase order not found for supplier"} }
        set purchase=##class(%DynamicObject).%FromJSON(detail)
        do ##class(BasketRescue.ForecastETA).Enrich(purchase)
        quit purchase
    }
    if supplier'="" {
        set result.supplier=supplier,result.orders=[]
        &sql(DECLARE orderList CURSOR FOR SELECT OrderUID,Requested,Outcome,Warehouse FROM BasketRescue.SupplierOrder
            WHERE Supplier=:supplier ORDER BY CASE Outcome WHEN 'outstanding' THEN 0 WHEN 'late' THEN 1 WHEN 'on-time' THEN 2 ELSE 3 END,Requested,OrderUID)
        &sql(OPEN orderList)
        if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
        while 1 {
            &sql(FETCH orderList INTO :uid,:requested,:status,:warehouse)
            if SQLCODE'=0 { quit }
            set row={},row.order=uid,row.requested=requested,row.status=status,row.warehouse=warehouse
            do result.orders.%Push(row)
        }
        if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
        &sql(CLOSE orderList)
        if 'result.orders.%Size() { set code=404 quit {"error":"Supplier not found"} }
        quit result
    }
    set result.suppliers=[],total={"due":0,"onTime":0,"late":0,"outstanding":0,"future":0}
    &sql(DECLARE supplierTotals CURSOR FOR SELECT Supplier,SUM(CASE WHEN Outcome='on-time' THEN 1 ELSE 0 END),
        SUM(CASE WHEN Outcome='late' THEN 1 ELSE 0 END),SUM(CASE WHEN Outcome='outstanding' THEN 1 ELSE 0 END),
        SUM(CASE WHEN Outcome='future' THEN 1 ELSE 0 END) FROM BasketRescue.SupplierOrder GROUP BY Supplier ORDER BY Supplier)
    &sql(OPEN supplierTotals)
    if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
    while 1 {
        &sql(FETCH supplierTotals INTO :id,:onTime,:late,:open,:future)
        if SQLCODE'=0 { quit }
        set row={},row.supplier=id,row.onTime=+onTime,row.late=+late,row.outstanding=+open,row.future=+future
        set row.due=onTime+late+open
        if row.due { set row.onTimePct=+$justify(100*onTime/row.due,0,2) }
        for name="due","onTime","late","outstanding","future" { do total.%Set(name,total.%Get(name)+row.%Get(name)) }
        do result.suppliers.%Push(row)
    }
    if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
    &sql(CLOSE supplierTotals)
    if total.due { set total.onTimePct=+$justify(100*total.onTime/total.due,0,2) }
    set result.totals=total
    quit result
}

/// Open the oldest outstanding purchase at the warehouse, resolving ties by the native order key.
ClassMethod FollowUp(warehouse As %String) As %DynamicObject
{
    &sql(SELECT TOP 1 Supplier,OrderUID,Requested INTO :supplier,:order,:due
         FROM BasketRescue.SupplierOrder WHERE Warehouse=:warehouse AND Outcome='outstanding'
         ORDER BY Requested,OrderUID)
    if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
    if SQLCODE=100 { quit {} }
    set row={},row.supplier=supplier,row.order=order,row.requested=due
    quit row
}

/// Serve read-only queries. Return 400 for duplicate or invalid parameters and 404 for a supplier/order mismatch.
ClassMethod Serve() As %Status
{
    set %response.ContentType="application/json"
    do %response.SetHeader("Cache-Control","no-store")
    try {
        if $data(%request.Data("supplier",2))||$data(%request.Data("order",2)) {
            set result={"error":"Duplicate query parameter"},code=400
        } else {
            set result=..Report($get(%request.Data("supplier",1)),$get(%request.Data("order",1)),.code)
        }
        if code=400 { set %response.Status="400 Bad Request" }
        if code=404 { set %response.Status="404 Not Found" }
    } catch problem {
        set %response.Status="500 Internal Server Error",result={"error":"Unable to read supplier performance"}
    }
    do result.%ToJSON()
    quit $$$OK
}
}
