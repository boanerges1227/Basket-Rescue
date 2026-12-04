/// 从 SCO 原生 Cube 和独立的管理查询复核官方六家供应商；重复导入时核对单据数量。
Class BasketRescue.SupplierTest Extends %RegisteredObject
{

/// 使用固定的官方订单样本验证同日收齐、拆单累计、未到期和供应商隔离。
ClassMethod Run(replay As %Boolean = 1)
{
    if replay { do ##class(BasketRescue.SupplierPerformance).Refresh() }
    set table=##class(BasketRescue.SupplierPerformance).Report("","",.code)
    if (code'=200)||(table.suppliers.%Size()'=6) { throw ##class(%Exception.General).%New("Missing supplier groups") }
    set expected=$lb("219,14,4,34","128,87,6,38","178,23,8,51","173,14,8,50","111,85,3,30","197,6,3,40")
    for i=1:1:6 {
        set s=table.suppliers.%Get(i-1),tuple=s.onTime_","_s.late_","_s.outstanding_","_s.future
        if (s.supplier'=("SUP-000"_i))||(tuple'=$lg(expected,i)) { throw ##class(%Exception.General).%New("Wrong supplier totals: "_tuple) }
        do ..Cell("OnTime",s.supplier,s.onTime),..Cell("Due",s.supplier,s.due)
        do ..Cell("Late",s.supplier,s.late),..Cell("Outstanding",s.supplier,s.outstanding),..Cell("Future",s.supplier,s.future)
    }
    do ..Cell("OnTime","",1006),..Cell("Due","",1267),..Cell("Late","",229),..Cell("Outstanding","",32),..Cell("Future","",243)
    do ..Cell("OnTimePct","",79.4)
    // 通过 SCO Business KPI 服务读取已注册定义的结果，校验最终业务接口。
    set %request=##class(%CSP.Request).%New(),%response=##class(%CSP.Response).%New()
    set kpi=##class(SC.Core.API.KPI.KpiApiImpl).GetKpiValue("BasketRescueSupplierOnTime")
    set scalar=kpi.values.%Get(0)
    if (+$justify(scalar.value,0,2)'=79.4)||(table.totals.onTimePct'=79.40) { throw ##class(%Exception.General).%New("Supplier business KPI mismatch") }
    set split=##class(BasketRescue.SupplierPerformance).Report("SUP-0005","a3e77869-1944-4dfe-9697-b526aca2fc3f",.code)
    set line=split.lines.%Get(0)
    if (split.status'="on-time")||(line.receipts.%Size()<2)||(line.received'=300) { throw ##class(%Exception.General).%New("Split receipt mismatch") }
    set same=##class(BasketRescue.SupplierPerformance).Report("SUP-0006","7f7a6986-c12a-4e26-a4ce-8a9b1931ea10",.code)
    if (same.status'="on-time")||(same.completedOn'=same.requested) { throw ##class(%Exception.General).%New("Due-date equality failed") }
    set future=##class(BasketRescue.SupplierPerformance).Report("SUP-0002","216a7930-6ed8-47f2-b9d0-a5e9feb535ba",.code)
    if future.status'="future" { throw ##class(%Exception.General).%New("Future order counted as due") }
    set mismatch=##class(BasketRescue.SupplierPerformance).Report("SUP-0001",future.order,.code)
    if code'=404 { throw ##class(%Exception.General).%New("Supplier context ignored") }
    do ..ETA(line.receipts.%Get(0).shipment)
    write !,"BR_SUPPLIER_OK",!
}

/// 在回滚事务内变更真实运输 ETA，核对同值去重、改值产生新版本、回滚后原值与历史均保留。
ClassMethod ETA(shipment As %String)
{
    set before=##class(BasketRescue.ForecastETA).History(shipment)
    if 'before.%Size() { throw ##class(%Exception.General).%New("Missing initial ETA observation") }
    set last=before.%Get(0),depth=$tlevel
    try {
        tstart
        set current=##class(BasketRescue.ForecastETA).Observe(shipment)
        if current'=last.version { throw ##class(%Exception.General).%New("Duplicate ETA version") }
        set item=##class(SC.Data.SupplyShipment).uidIndexOpen(shipment,0)
        set item.estimatedTimeOfArrival="2030-01-02 09:00:00"
        $$$ThrowOnError(item.%Save())
        set updated=##class(BasketRescue.ForecastETA).Observe(shipment)
        if updated'=(current+1) { throw ##class(%Exception.General).%New("ETA revision not recorded") }
        if ##class(BasketRescue.ForecastETA).Observe(shipment)'=updated { throw ##class(%Exception.General).%New("ETA replay duplicated") }
        set entry=##class(BasketRescue.ForecastETA).History(shipment).%Get(0)
        if (entry.observedUTC="")||(entry.eta=last.eta) { throw ##class(%Exception.General).%New("ETA evidence missing") }
        trollback 1
    } catch error {
        if $tlevel>depth { trollback 1 }
        throw error
    }
    if ##class(BasketRescue.ForecastETA).History(shipment).%Get(0).version'=last.version { throw ##class(%Exception.General).%New("ETA transaction was not rolled back") }
    write !,"BR_ETA_OK",!
}

/// 执行真实 MDX，按供应商切片核对数值，百分比按前端展示精度比较。
ClassMethod Cell(measure As %String, supplier As %String, expected As %Numeric)
{
    set sql="SELECT [Measures].["_measure_"] ON 0 FROM BasketRescueSupplier"
    if supplier'="" { set sql=sql_" WHERE ([Supplier].[H1].[Supplier].&["_supplier_"])" }
    set rs=##class(%DeepSee.ResultSet).%New()
    $$$ThrowOnError(rs.%PrepareMDX(sql))
    $$$ThrowOnError(rs.%Execute())
    set v=rs.%GetOrdinalValue(1,1)
    if (v="")||($justify(v,0,2)'=$justify(expected,0,2)) { throw ##class(%Exception.General).%New(sql_" expected "_expected_" got "_v) }
}
}
