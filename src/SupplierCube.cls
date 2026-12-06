/// Use one fact per purchase order and drill down by supplier to due, on-time, late, outstanding and future orders.
Class BasketRescue.SupplierCube Extends %DeepSee.CubeDefinition [ DependsOn = (BasketRescue.SupplierOrder, BasketRescue.BILabels) ]
{
XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="BasketRescueSupplier" sourceClass="BasketRescue.SupplierOrder" defaultListing="Orders">
  <dimension name="Supplier"><hierarchy name="H1">
    <level name="Supplier" sourceProperty="Supplier"/><level name="Order" sourceProperty="OrderUID"/>
  </hierarchy></dimension>
  <dimension name="Outcome"><hierarchy name="H1"><level name="Status" sourceProperty="Outcome"/></hierarchy></dimension>
  <dimension name="SupplierZH" displayName="供应商"><hierarchy name="H1">
    <level name="Supplier" displayName="供应商" sourceProperty="Supplier"/>
    <level name="Order" displayName="采购单编号" sourceProperty="OrderUID"/>
  </hierarchy></dimension>
  <measure name="Due" sourceExpression='%source.Outcome&#39;="future"' aggregate="SUM"/>
  <measure name="OnTime" sourceExpression='%source.Outcome="on-time"' aggregate="SUM"/>
  <measure name="Late" sourceExpression='%source.Outcome="late"' aggregate="SUM"/>
  <measure name="Outstanding" sourceExpression='%source.Outcome="outstanding"' aggregate="SUM"/>
  <measure name="Future" sourceExpression='%source.Outcome="future"' aggregate="SUM"/>
  <calculatedMember dimension="Measures" name="OnTimePct" displayName="On-time in-full (%)" valueExpression="100*[Measures].[OnTime]/[Measures].[Due]" formatString="0.00"/>
  <listing name="Orders" listingType="table" fieldList="Supplier,OrderUID,Warehouse,Requested,Outcome"/>
  <!-- Keep the original PO identifier in the Chinese listing and translate the delivery status. -->
  <listing name="OrdersZH" displayName="采购单明细" listingType="table" fieldList="Supplier AS 供应商,OrderUID AS 采购单编号,Warehouse AS 仓库,Requested AS 要求到货日,(BasketRescue.BILabels_Chinese(source.Outcome)) AS 交付结果"/>
</cube>
}
}
