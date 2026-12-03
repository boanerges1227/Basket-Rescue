/// Membership of the pinned CrunchCo file. 官方快照批次标识；数量仍由 SCO 原生库存维护。
Class BasketRescue.OfficialLot Extends %Persistent
{
Property LotUID As %String(MAXLEN = 120) [ Required ];
Index ByLot On LotUID [ IdKey ];
}
