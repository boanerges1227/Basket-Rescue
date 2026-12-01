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
Property LotPicks As %String(MAXLEN=32767);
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
    if plan.PackingDate'="" {
        set result.asOf=plan.PackingDate,result.sourceLotId=plan.SourceLot,result.sourceLotExpiresAt=plan.SourceExpiry
        set result.lotPicks=[]
        if ..LotPicks'="" { set result.lotPicks=##class(%DynamicArray).%FromJSON(..LotPicks) }
    }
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

/// Keep the published v1 list slots stable across upgrades. Append new values at the end.
/// 固定已发布 1.0.0 的存储槽位，新增字段只追加在尾部。
Storage Default
{
<Data name="ReservationDefaultData">
<Value name="1"><Value>%%CLASSNAME</Value></Value>
<Value name="2"><Value>OrderKey</Value></Value>
<Value name="3"><Value>PlanId</Value></Value>
<Value name="4"><Value>Quantity</Value></Value>
<Value name="5"><Value>ReservedBefore</Value></Value>
<Value name="6"><Value>ReservedAfter</Value></Value>
<Value name="7"><Value>ConfirmedMinute</Value></Value>
<Value name="8"><Value>LatestDeparture</Value></Value>
<Value name="9"><Value>ArrivalMinute</Value></Value>
<Value name="10"><Value>Reason</Value></Value>
<Value name="11"><Value>Note</Value></Value>
<Value name="12"><Value>RecordedUTC</Value></Value>
<Value name="13"><Value>ShippedUTC</Value></Value>
<Value name="14"><Value>ReceivedUTC</Value></Value>
<Value name="15"><Value>SourceAfter</Value></Value>
<Value name="16"><Value>SourceReservedAfter</Value></Value>
<Value name="17"><Value>DestinationAfter</Value></Value>
<Value name="18"><Value>DestinationUID</Value></Value>
<Value name="19"><Value>IssueUID</Value></Value>
<Value name="20"><Value>AssembledUTC</Value></Value>
<Value name="21"><Value>AssembledBaskets</Value></Value>
<Value name="22"><Value>AssemblyEndMinute</Value></Value>
<Value name="23"><Value>DispatchedUTC</Value></Value>
<Value name="24"><Value>DispatchMinute</Value></Value>
<Value name="25"><Value>CutoffAtDispatch</Value></Value>
<Value name="26"><Value>ShipmentUID</Value></Value>
<Value name="27"><Value>LotPicks</Value></Value>
</Data>
<DataLocation>^BasketRescue.ReservationD</DataLocation>
<DefaultData>ReservationDefaultData</DefaultData>
<IdLocation>^BasketRescue.ReservationD</IdLocation>
<IndexLocation>^BasketRescue.ReservationI</IndexLocation>
<StreamLocation>^BasketRescue.ReservationS</StreamLocation>
<Type>%Storage.Persistent</Type>
}
}
