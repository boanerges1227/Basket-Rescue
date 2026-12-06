/// Store the inventory snapshot and freight quote used to propose a single transfer.
Class BasketRescue.TransferPlan Extends %Persistent
{
Property OrderKey As %String(MAXLEN=60) [ Required ];
Property InventoryUID As %String(MAXLEN=120) [ Required ];
Property SourceWarehouse As %String(MAXLEN=60);
Property Destination As %String(MAXLEN=60);
Property SKU As %String(MAXLEN=60);
Property ScenarioClock As %String;
Property OnHand As %Integer;
Property Reserved As %Integer;
Property StockTimestamp As %String;
Property Quantity As %Integer;
Property Fee As %Integer;
Property Invalidated As %Boolean [ InitialExpression = 0 ];
Property DestinationStamp As %String;
Property PackingDate As %String;
Property SourceLot As %String(MAXLEN=120);
Property SourceExpiry As %String;
/// Snapshot fingerprint for linked quotes. Historical storage slots stay stable.
Property RescueVersion As %String(MAXLEN=64);
Property RescueDecisionKey As %String(MAXLEN=64);

/// Keep the published v1 list slots stable across upgrades. Append new values at the end.
Storage Default
{
<Data name="TransferPlanDefaultData">
<Value name="1"><Value>%%CLASSNAME</Value></Value>
<Value name="2"><Value>OrderKey</Value></Value>
<Value name="3"><Value>InventoryUID</Value></Value>
<Value name="4"><Value>SourceWarehouse</Value></Value>
<Value name="5"><Value>Destination</Value></Value>
<Value name="6"><Value>SKU</Value></Value>
<Value name="7"><Value>ScenarioClock</Value></Value>
<Value name="8"><Value>OnHand</Value></Value>
<Value name="9"><Value>Reserved</Value></Value>
<Value name="10"><Value>StockTimestamp</Value></Value>
<Value name="11"><Value>Quantity</Value></Value>
<Value name="12"><Value>Fee</Value></Value>
<Value name="13"><Value>Invalidated</Value></Value>
<Value name="14"><Value>DestinationStamp</Value></Value>
<Value name="15"><Value>PackingDate</Value></Value>
<Value name="16"><Value>SourceLot</Value></Value>
<Value name="17"><Value>SourceExpiry</Value></Value>
<Value name="18"><Value>RescueVersion</Value></Value>
<Value name="19"><Value>RescueDecisionKey</Value></Value>
</Data>
<DataLocation>^BasketRescue.TransferPlanD</DataLocation>
<DefaultData>TransferPlanDefaultData</DefaultData>
<IdLocation>^BasketRescue.TransferPlanD</IdLocation>
<IndexLocation>^BasketRescue.TransferPlanI</IndexLocation>
<StreamLocation>^BasketRescue.TransferPlanS</StreamLocation>
<Type>%Storage.Persistent</Type>
}
}
