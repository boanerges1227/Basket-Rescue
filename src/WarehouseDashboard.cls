/// 四个原生透视部件共享一个仓库看板，分别连接批次、供应商、环境告警和救单操作。
Class BasketRescue.WarehouseDashboard Extends %DeepSee.UserLibrary.Container
{

XData Contents [ XMLNamespace = "http://www.intersystems.com/deepsee/library" ]
{
<items>
  <pivot name="Shelf life" folderName="Basket Rescue" cubeName="BasketRescueWarehouse" shared="true" public="true" autoExecute="true" listing="Lots">
    <rowLevel spec="[ShelfLife].[H1].[Window].Members" text="Expiry window"/>
    <columnLevel spec="[Measures].[%COUNT]" text="Lots"/>
    <columnLevel spec="[Measures].[Share]" text="Share of official lots"/>
    <columnLevel spec="[Measures].[OnHand]" text="On hand (Each)"/>
    <columnLevel spec="[Measures].[Shippable]" text="Shippable (Each)"/>
  </pivot>
  <pivot name="Supplier delivery" folderName="Basket Rescue" cubeName="BasketRescueSupplier" shared="true" public="true" autoExecute="true" listing="Orders">
    <rowLevel spec="[Supplier].[H1].[Supplier].Members" text="Supplier"/>
    <columnLevel spec="[Measures].[Due]" text="Due orders"/>
    <columnLevel spec="[Measures].[Outstanding]" text="Still short"/>
    <columnLevel spec="[Measures].[OnTimePct]" text="On-time in-full (%)"/>
  </pivot>
  <pivot name="Warehouse humidity" folderName="Basket Rescue" cubeName="BasketRescueHumidity" shared="true" public="true" autoExecute="true" listing="Locations">
    <rowLevel spec="[Replay].[H1].[State].Members" text="Replay alert state"/>
    <columnLevel spec="[Measures].[%COUNT]" text="Locations"/>
  </pivot>
  <dashboard name="Warehouse" folderName="Basket Rescue" title="Warehouse operations" shared="true" public="true" worklistCount="0" gridRows="8" gridCols="8">
    <widget name="Expiry" type="pivot" subtype="pivot" title="Shelf life · 11 Dec 2026" dataSource="Basket Rescue/Shelf life.pivot"
      showToolbar="true" top="0" left="0" height="330" width="620" homeRowL="0" homeColL="0" colSpanL="4" rowSpanL="4">
      <control name="ShowLots" location="widget" type="button" action="showListing" label="Show selected lots"/>
      <control name="FindLot" location="widget" type="button" action="navigate" label="Find PART004 lot" targetProperty="/basket-rescue/#/lots/PART004"/>
    </widget>
    <widget name="Suppliers" type="pivot" subtype="pivot" title="Supplier delivery · 11 Dec 2026" dataSource="Basket Rescue/Supplier delivery.pivot"
      showToolbar="true" top="0" left="620" height="330" width="620" homeRowL="0" homeColL="4" colSpanL="4" rowSpanL="4">
      <control name="OpenSuppliers" location="widget" type="button" action="navigate" label="Purchase orders and receipts" targetProperty="/basket-rescue/#/suppliers"/>
    </widget>
    <widget name="Humidity" type="pivot" subtype="pivot" title="Humidity alerts · outdoor replay" dataSource="Basket Rescue/Warehouse humidity.pivot"
      showToolbar="true" top="330" left="0" height="330" width="620" homeRowL="4" homeColL="0" colSpanL="4" rowSpanL="4">
      <control name="OpenHumidity" location="widget" type="button" action="navigate" label="LOC-WARE-001 alert history" targetProperty="/basket-rescue/#/warehouse"/>
    </widget>
    <widget name="Orders" type="pivot" subtype="pivot" title="Basket orders · scenario clock" dataSource="Basket Rescue/Rescue progress.kpi"
      showToolbar="true" top="330" left="620" height="330" width="620" homeRowL="4" homeColL="4" colSpanL="4" rowSpanL="4">
      <control name="OpenRisks" location="widget" type="button" action="navigate" label="Open risk orders" targetProperty="/basket-rescue/#/risks"/>
      <control name="OpenReceipts" location="widget" type="button" action="navigate" label="Shipment receipts" targetProperty="/basket-rescue/#/records"/>
    </widget>
  </dashboard>
</items>
}
}
