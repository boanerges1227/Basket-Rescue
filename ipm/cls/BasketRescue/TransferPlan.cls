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
}
