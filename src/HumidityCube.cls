/// 每个仓库为一个原生 Location 事实，回放和实时采用独立规则，避免相互影响。
Class BasketRescue.HumidityCube Extends %DeepSee.CubeDefinition
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="BasketRescueHumidity" sourceClass="SC.Data.Location" defaultListing="Locations">
  <dimension name="Replay"><hierarchy name="H1">
    <level name="State" sourceExpression="%cube.State(%source.uid,&quot;replay&quot;)"/>
  </hierarchy></dimension>
  <dimension name="Live"><hierarchy name="H1">
    <level name="State" sourceExpression="%cube.State(%source.uid,&quot;live&quot;)"/>
  </hierarchy></dimension>
  <listing name="Locations" listingType="table" fieldList="uid,name,city"/>
</cube>
}

/// 只把已连续两小时确认的状态送给 Business KPI，缺测不改变活动 Issue。
ClassMethod State(site As %String, mode As %String) As %String
{
    quit $select($get(^BasketRescueHumidity(site,mode,"active")):"Alert",1:"Normal")
}
}
