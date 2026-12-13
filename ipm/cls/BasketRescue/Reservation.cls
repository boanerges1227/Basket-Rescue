/// Record the confirmed transfer and its rationale. Each order can have one reservation.
Class BasketRescue.Reservation Extends %Persistent
{
Property OrderKey As %String(MAXLEN=60) [ Required ];
Property PlanId As %Integer [ Required ];
Property Quantity As %Integer;
Property ReservedBefore As %Integer;
Property ReservedAfter As %Integer;
Property ConfirmedMinute As %Integer;
Property LatestDeparture As %Integer;
Property ArrivalMinute As %Integer;
Property Reason As %String;
Property Note As %String(MAXLEN=500);
Property RecordedUTC As %TimeStamp;
Property ShippedUTC As %TimeStamp;
Property ReceivedUTC As %TimeStamp;
Property SourceAfter As %Integer;
Property SourceReservedAfter As %Integer;
Property DestinationAfter As %Integer;
Property DestinationUID As %String(MAXLEN=120);
Property IssueUID As %String(MAXLEN=120);
Property AssembledUTC As %TimeStamp;
Property AssembledBaskets As %Integer;
Property AssemblyEndMinute As %Integer;
Property DispatchedUTC As %TimeStamp;
Property DispatchMinute As %Integer;
Property CutoffAtDispatch As %Integer;
Property ShipmentUID As %String;
Index OrderKeyIdx On OrderKey [ Unique ];

/// Build the receipt from the saved decision and its original quote so retries return the same details.
Method Receipt(status As %String) As %DynamicObject
{
    set plan=##class(BasketRescue.TransferPlan).%OpenId(..PlanId)
    set result={}, result.status=status, result.reservationId=..%Id(), result.planId=..PlanId
    set result.orderId=..OrderKey, result.fromWarehouse=plan.SourceWarehouse, result.toWarehouse=plan.Destination
    set result.sku=plan.SKU, result.quantity=..Quantity, result.freightCNY=plan.Fee
    set result.reservedBefore=..ReservedBefore, result.reservedAfter=..ReservedAfter
    set result.confirmedMinute=..ConfirmedMinute, result.arrivalMinute=..ArrivalMinute
    set result.latestDepartureMinute=..LatestDeparture, result.reason=..Reason, result.note=..Note
    set result.recordedUTC=..RecordedUTC
    set result.stage=$select(..DispatchedUTC'="":"Dispatched",..AssembledUTC'="":"Assembled",..ReceivedUTC'="":"Received",..ShippedUTC'="":"Shipped",1:"Reserved")
    set result.shippedUTC=..ShippedUTC,result.receivedUTC=..ReceivedUTC
    if ..ShippedUTC'="" { set result.sourceAfter=+..SourceAfter,result.sourceReservedAfter=+..SourceReservedAfter }
    if ..ReceivedUTC'="" { set result.destinationAfter=+..DestinationAfter,result.destinationUID=..DestinationUID }
    if ..ReceivedUTC'="" {
        set line=##class(SC.Data.SalesOrderLine).uidIndexOpen(..OrderKey_"-1",0)
        set result.basketsOrdered=+line.quantity
    }
    if ..AssembledUTC'="" {
        set result.assembledUTC=..AssembledUTC,result.basketsAssembled=..AssembledBaskets
        set result.assemblyEndMinute=..AssemblyEndMinute,result.materials=[]
        set rows=##class(%SQL.Statement).%ExecDirect(,"SELECT SKU,Consumed,OnHandAfterAssembly FROM BasketRescue.Component WHERE OrderKey=? ORDER BY SKU",..OrderKey)
        if rows.%SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(rows.%SQLCODE,rows.%Message) }
        while rows.%Next() {
            set item={},item.sku=rows.SKU,item.used=+rows.Consumed,item.remaining=+rows.OnHandAfterAssembly
            do result.materials.%Push(item)
        }
    }
    if ..DispatchedUTC'="" {
        set result.dispatchedUTC=..DispatchedUTC,result.dispatchMinute=..DispatchMinute
        set result.cutoffAtDispatch=..CutoffAtDispatch,result.shipmentId=..ShipmentUID
    }
    if ..IssueUID'="" {
        set issue=##class(SC.Data.Issue).uidIndexOpen(..IssueUID,0)
        set result.issueId=..IssueUID
        if $isobject(issue) { set result.issueStatus=issue.status }
    }
    quit result
}
}
