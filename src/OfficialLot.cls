/// Track membership in the pinned CrunchCo file. SCO inventory rows hold current quantities.
Class BasketRescue.OfficialLot Extends %Persistent
{
Property LotUID As %String(MAXLEN = 120) [ Required ];
Index ByLot On LotUID [ IdKey ];
}
