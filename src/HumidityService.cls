/// SCO 生产中的无适配器业务服务，同一入口供评审回放和实时值班调用。
Class BasketRescue.HumidityService Extends Ens.BusinessService
{
Parameter ADAPTER = "";

/// 通过固定的 Compose 内部 HTTP 服务拉取数据，不接受客户端提供的外部地址。
Method OnProcessInput(pInput As %RegisteredObject, Output pOutput As %RegisteredObject, ByRef pHint As %String) As %Status
{
    set sc=$$$OK
    try { set pOutput=##class(BasketRescue.Humidity).Fetch(pInput.step) }
    catch err { set sc=err.AsStatus() }
    quit sc
}
}
