/// Let the native inbound adapter wake once per configured interval. Replay installations start without background network access.
Class BasketRescue.HumidityLiveService Extends BasketRescue.HumidityService
{
Parameter ADAPTER = "Ens.InboundAdapter";

/// Retain production configuration outside live mode and let the adapter schedule its next cycle without fetching a reading.
Method OnProcessInput(pInput As %RegisteredObject, Output pOutput As %RegisteredObject, ByRef pHint As %String) As %Status
{
    if $system.Util.GetEnviron("BASKET_WEATHER_LIVE")'=1 { quit $$$OK }
    set request={},request.step="live"
    quit ##super(request,.pOutput,.pHint)
}
}
