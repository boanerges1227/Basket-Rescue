/// Track purchase-order performance at the official snapshot date, including native receipt and open shipment IDs.
Class BasketRescue.SupplierOrder Extends %Persistent
{
Property OrderUID As %String(MAXLEN = 80) [ Required ];
Index OrderIdx On OrderUID [ Unique ];
Property Supplier As %String(MAXLEN = 80);
Property Warehouse As %String(MAXLEN = 80);
Property Requested As %String(MAXLEN = 10);
Property Outcome As %String(MAXLEN = 16);
Property Detail As %String(MAXLEN = 32000);
Index SupplierIdx On (Supplier, Outcome, Requested);
}
