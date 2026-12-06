/// Provide one adapterless SCO production entry point for replay and live operations.
Class BasketRescue.HumidityService Extends Ens.BusinessService
{
Parameter ADAPTER = "";

/// Fetch readings from the fixed internal Compose endpoint.
Method OnProcessInput(pInput As %RegisteredObject, Output pOutput As %RegisteredObject, ByRef pHint As %String) As %Status
{
    set sc=$$$OK
    try { set pOutput=##class(BasketRescue.Humidity).Fetch(pInput.step) }
    catch err { set sc=err.AsStatus() }
    quit sc
}
}
