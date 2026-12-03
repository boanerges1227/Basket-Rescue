/// 官方入站适配器每个配置周期只唤醒一次；默认回放安装不启用后台联网。
Class BasketRescue.HumidityLiveService Extends BasketRescue.HumidityService
{
Parameter ADAPTER = "Ens.InboundAdapter";

/// 切换到非实时模式后仍保留生产配置；跳过联网，下一周期由适配器安排。
Method OnProcessInput(pInput As %RegisteredObject, Output pOutput As %RegisteredObject, ByRef pHint As %String) As %Status
{
    if $system.Util.GetEnviron("BASKET_WEATHER_LIVE")'=1 { quit $$$OK }
    set request={},request.step="live"
    quit ##super(request,.pOutput,.pHint)
}
}
