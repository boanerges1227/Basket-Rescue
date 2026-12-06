/// Use one native Location fact per warehouse. Evaluate replay and live readings with independent rules.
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
  <!-- The Chinese listing uses the same source fields with translated column headings. -->
  <listing name="LocationsZH" displayName="地点明细" listingType="table" fieldList="uid AS 地点编号,name AS 地点名称,city AS 城市"/>
</cube>
}

/// Use the same replay classification for the Chinese hierarchy and translate its alert name for display.
ClassMethod ReplayLabel(site As %String) As %String
{
    quit ##class(BasketRescue.BILabels).Chinese(..State(site,"replay"))
}

/// Send confirmed two-hour runs to the Business KPI. Missing readings leave the active Issue open.
ClassMethod State(site As %String, mode As %String) As %String
{
    quit $select($get(^BasketRescueHumidity(site,mode,"active")):"Alert",1:"Normal")
}
}
