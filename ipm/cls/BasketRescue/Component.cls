/// Capture recipe quantities and available stock at import so the order's shortage can be reproduced.
Class BasketRescue.Component Extends %Persistent
{

Property OrderKey As %String(MAXLEN = 60) [ Required ];
Property SKU As %String(MAXLEN = 60) [ Required ];
Property Warehouse As %String(MAXLEN = 60) [ Required ];
Property PerBasket As %Integer(MINVAL = 1) [ Required ];
Property Available As %Integer(MINVAL = 0) [ Required ];

Property Consumed As %Integer;
Property OnHandAfterAssembly As %Integer;

Index OrderSKU On (OrderKey, SKU) [ Unique ];
}
