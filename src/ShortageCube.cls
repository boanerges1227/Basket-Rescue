/// Create one fact per native sales order so the KPI can select orders with component shortages.
Class BasketRescue.ShortageCube Extends %DeepSee.CubeDefinition
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="BasketRescueOrders" sourceClass="SC.Data.SalesOrder" defaultListing="orders">
  <dimension name="coverage">
    <hierarchy name="H1">
      <level name="status" sourceExpression="%cube.Coverage(%source.uid,%source.dataSource)"/>
    </hierarchy>
  </dimension>
  <listing name="orders" listingType="table" fieldList="uid,orderStatus,dataSource"/>
</cube>
}

/// Classify each order using the same shortage calculation as the order detail view.
ClassMethod Coverage(orderKey As %String, origin As %String) As %String
{
    if origin'="BasketRescue" { quit "Other" }
    set snapshot = ##class(BasketRescue.Import).Inspect(orderKey,1)
    quit $select(snapshot.shortages.%Size()>0:"Short",1:"Covered")
}
}
