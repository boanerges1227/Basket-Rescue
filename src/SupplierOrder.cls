/// 官方数据在指定快照日的采购单绩效事实。明细保留原生收货凭据和未到货运输的编号。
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
