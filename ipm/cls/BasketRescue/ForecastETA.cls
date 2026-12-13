/// Version observed changes to native shipment ETAs with UTC timestamps. Offline training uses frozen purchase facts.
Class BasketRescue.ForecastETA Extends %RegisteredObject
{

/// Record shipments linked to application purchase orders. Importing the same ETA again keeps its existing version.
ClassMethod CaptureLinked()
{
    set rows=##class(%SQL.Statement).%ExecDirect(,"SELECT DISTINCT l.supplyShipmentId AS Ship FROM SC_Data.SupplyShipmentLine l JOIN BasketRescue.SupplierOrder o ON l.purchaseOrderId=o.OrderUID")
    while rows.%Next() { do ..Observe(rows.Ship) }
    if rows.%SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(rows.%SQLCODE,rows.%Message) }
}

/// Call this in the shipment update transaction. An unchanged ETA returns the existing version.
ClassMethod Observe(shipment As %String) As %Integer
{
    if (shipment="")||($length(shipment)>120) { throw ##class(%Exception.General).%New("Invalid shipment identifier") }
    // Use the same index key for DISTINCT and detail queries because the native UID collation is case-insensitive.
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

/// Return the 25 most recent observations in descending version order, including changes that clear the ETA.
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

/// Attach history only to verified shipment IDs in the selected PO detail, avoiding a warehouse-wide history scan.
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
