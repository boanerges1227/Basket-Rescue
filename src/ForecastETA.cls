/// 原生运输 ETA 的观测版本。接入后用实际观测 UTC 标记变化，离线训练仍使用固定采购事实。
Class BasketRescue.ForecastETA Extends %RegisteredObject
{

/// 样例刷新只记录关联本应用采购单的运输，重复导入相同 ETA 不增加版本。
ClassMethod CaptureLinked()
{
    set rows=##class(%SQL.Statement).%ExecDirect(,"SELECT DISTINCT l.supplyShipmentId AS Ship FROM SC_Data.SupplyShipmentLine l JOIN BasketRescue.SupplierOrder o ON l.purchaseOrderId=o.OrderUID")
    while rows.%Next() { do ..Observe(rows.Ship) }
    if rows.%SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(rows.%SQLCODE,rows.%Message) }
}

/// 运输更新方可在持久化新 ETA 的同一事务调用本方法。未发生变化时返回已有版本号。
ClassMethod Observe(shipment As %String) As %Integer
{
    if (shipment="")||($length(shipment)>120) { throw ##class(%Exception.General).%New("Invalid shipment identifier") }
    // 原生 uid 使用不区分大小写的 SQL 排序规则，DISTINCT 与详情需使用同一索引键。
    set shipment=$zconvert(shipment,"U")
    lock +^BasketRescueETA(shipment):10
    if '$test { throw ##class(%Exception.General).%New("Shipment ETA busy") }
    set depth=$tlevel
    try {
        tstart
        set item=##class(SC.Data.SupplyShipment).uidIndexOpen(shipment,0)
        if '$isobject(item) { throw ##class(%Exception.General).%New("Shipment missing for ETA observation") }
        set eta=item.estimatedTimeOfArrival,version=+$get(^BasketRescueETA(shipment))
        if (version=0)||(eta'=$get(^BasketRescueETA(shipment,version,"eta"))) {
            set version=version+1,^BasketRescueETA(shipment,version,"eta")=eta
            set ^BasketRescueETA(shipment,version,"utc")=$zdatetime($ztimestamp,3,1,3)_"Z"
            set ^BasketRescueETA(shipment)=version
        }
        tcommit
    } catch problem {
        if $tlevel>depth { trollback 1 }
        lock -^BasketRescueETA(shipment)
        throw problem
    }
    lock -^BasketRescueETA(shipment)
    quit version
}

/// 最近 25 次实际观测按版本倒序返回；空 ETA 的清除操作也有自己的版本。
ClassMethod History(shipment As %String) As %DynamicArray
{
    set shipment=$zconvert(shipment,"U")
    set result=[],latest=+$get(^BasketRescueETA(shipment))
    for version=latest:-1:1 {
        if result.%Size()=25 { quit }
        set row={},row.version=version,row.observedUTC=$get(^BasketRescueETA(shipment,version,"utc")),row.eta=$get(^BasketRescueETA(shipment,version,"eta"))
        do result.%Push(row)
    }
    quit result
}

/// 仅在采购单详情按已验证的运输编号填入版本历史，避免全仓报表加载所有日志。
ClassMethod Enrich(detail As %DynamicObject)
{
    set lines=detail.lines.%GetIterator()
    while lines.%GetNext(.i,.line) {
        set receipts=line.receipts.%GetIterator()
        while receipts.%GetNext(.j,.receipt) {
            set receipt.etaObservations=..History(receipt.shipment)
        }
    }
}
}
