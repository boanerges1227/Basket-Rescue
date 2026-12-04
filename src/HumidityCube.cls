/// 每个仓库为一个原生 Location 事实，回放和实时采用独立规则，避免相互影响。
Class BasketRescue.HumidityCube Extends %DeepSee.CubeDefinition [ DependsOn = BasketRescue.BILabels ]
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
  <dimension name="ReplayZH" displayName="湿度回放"><hierarchy name="H1">
    <level name="State" displayName="告警状态" sourceExpression="%cube.State(%source.uid,&quot;replay&quot;)">
      <property name="Label" isName="true" sourceExpression="%cube.ReplayLabel(%source.uid)"/>
    </level>
  </hierarchy></dimension>
  <listing name="Locations" listingType="table" fieldList="uid,name,city"/>
  <!-- 中文明细使用同一组源字段，仅替换结果列标题。 -->
  <listing name="LocationsZH" displayName="地点明细" listingType="table" fieldList="uid AS 地点编号,name AS 地点名称,city AS 城市"/>
</cube>
}

/// 中文层级与回放状态使用同一判断，仅转换告警的显示名称。
ClassMethod ReplayLabel(site As %String) As %String
{
    quit ##class(BasketRescue.BILabels).Chinese(..State(site,"replay"))
}

/// 只把已连续两小时确认的状态送给 Business KPI，缺测不改变活动 Issue。
ClassMethod State(site As %String, mode As %String) As %String
{
    quit $select($get(^BasketRescueHumidity(site,mode,"active")):"Alert",1:"Normal")
}
}
