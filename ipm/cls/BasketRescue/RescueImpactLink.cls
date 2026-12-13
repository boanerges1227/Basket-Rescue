/// An explicit purchase-line allocation to a sales component, effective from a native shipment ETA observation version.
Class BasketRescue.RescueImpactLink Extends %Persistent
{
Property EventKey As %String(MAXLEN=64) [ Required ];
Property OrderKey As %String(MAXLEN=60) [ Required ];
Property SalesLine As %String(MAXLEN=120) [ Required ];
Property PurchaseLine As %String(MAXLEN=120) [ Required ];
Property ComponentId As %Integer [ Required ];
Property SKU As %String(MAXLEN=60) [ Required ];
Property Destination As %String(MAXLEN=60) [ Required ];
Property Unit As %String(MAXLEN=24) [ Required ];
Property Quantity As %Integer(MINVAL=1) [ Required ];
Property EffectiveVersion As %Integer(MINVAL=1) [ Required ];
Index ByOrder On (EventKey,OrderKey) [ Unique ];
}
