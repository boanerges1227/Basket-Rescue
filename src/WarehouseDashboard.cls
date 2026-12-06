/// Connect four native pivot widgets for lots, suppliers, environmental alerts and rescue operations to one warehouse dashboard.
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
      <control name="ChangeLanguage" location="widget" type="button" action="navigate" label="中文" targetProperty="/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=Basket%20Rescue/Warehouse-zh-CN.dashboard"/>
      <control name="ShowLots" location="widget" type="button" action="showListing" label="Show selected lots"/>
      <control name="FindLot" location="widget" type="button" action="navigate" label="Find PART004 lot" targetProperty="/basket-rescue/?lang=en#/lots/PART004"/>
    </widget>
    <widget name="Suppliers" type="pivot" subtype="pivot" title="Supplier delivery · 11 Dec 2026" dataSource="Basket Rescue/Supplier delivery.pivot"
      showToolbar="true" top="0" left="620" height="330" width="620" homeRowL="0" homeColL="4" colSpanL="4" rowSpanL="4">
      <control name="OpenSuppliers" location="widget" type="button" action="navigate" label="Purchase orders and receipts" targetProperty="/basket-rescue/?lang=en#/suppliers"/>
    </widget>
    <widget name="Humidity" type="pivot" subtype="pivot" title="Humidity alerts · outdoor replay" dataSource="Basket Rescue/Warehouse humidity.pivot"
      showToolbar="true" top="330" left="0" height="330" width="620" homeRowL="4" homeColL="0" colSpanL="4" rowSpanL="4">
      <control name="OpenHumidity" location="widget" type="button" action="navigate" label="LOC-WARE-001 alert history" targetProperty="/basket-rescue/?lang=en#/warehouse"/>
    </widget>
    <widget name="Orders" type="pivot" subtype="pivot" title="Basket orders · scenario clock" dataSource="Basket Rescue/Rescue progress.kpi"
      showToolbar="true" top="330" left="620" height="330" width="620" homeRowL="4" homeColL="4" colSpanL="4" rowSpanL="4">
      <control name="OpenRisks" location="widget" type="button" action="navigate" label="Open risk orders" targetProperty="/basket-rescue/?lang=en#/risks"/>
      <control name="OpenReceipts" location="widget" type="button" action="navigate" label="Shipment receipts" targetProperty="/basket-rescue/?lang=en#/records"/>
    </widget>
  </dashboard>
  <!-- Both pivot sets share MDX and listing definitions. Distinct display names let visitors switch dashboard languages. -->
  <pivot name="Shelf life-zh-CN" folderName="Basket Rescue" cubeName="BasketRescueWarehouse" shared="true" public="true" autoExecute="true" listing="LotsZH">
    <rowLevel spec="[ShelfLifeZH].[H1].[Window].Members" text="效期区间"/>
    <columnLevel spec="[Measures].[%COUNT]" text="批次数" levelCaption="批次数"/>
    <columnLevel spec="[Measures].[Share]" text="占官方批次比例" levelCaption="占官方批次比例"/>
    <columnLevel spec="[Measures].[OnHand]" text="在库数量（件）" levelCaption="在库数量（件）"/>
    <columnLevel spec="[Measures].[Shippable]" text="可发数量（件）" levelCaption="可发数量（件）"/>
  </pivot>
  <pivot name="Supplier delivery-zh-CN" folderName="Basket Rescue" cubeName="BasketRescueSupplier" shared="true" public="true" autoExecute="true" listing="OrdersZH">
    <rowLevel spec="[SupplierZH].[H1].[Supplier].Members" text="供应商"/>
    <columnLevel spec="[Measures].[Due]" text="已到期订单数" levelCaption="已到期订单数"/>
    <columnLevel spec="[Measures].[Outstanding]" text="欠交订单数" levelCaption="欠交订单数"/>
    <columnLevel spec="[Measures].[OnTimePct]" text="按时足量交付率（%）" levelCaption="按时足量交付率（%）"/>
  </pivot>
  <pivot name="Warehouse humidity-zh-CN" folderName="Basket Rescue" cubeName="BasketRescueHumidity" shared="true" public="true" autoExecute="true" listing="LocationsZH">
    <rowLevel spec="[ReplayZH].[H1].[State].Members" text="回放告警状态"/>
    <columnLevel spec="[Measures].[%COUNT]" text="地点数" levelCaption="地点数"/>
  </pivot>
  <dashboard name="Warehouse-zh-CN" folderName="Basket Rescue" title="仓库运营" shared="true" public="true" worklistCount="0" gridRows="8" gridCols="8">
    <widget name="Expiry" type="pivot" subtype="pivot" title="库存效期 · 2026 年 12 月 11 日" dataSource="Basket Rescue/Shelf life-zh-CN.pivot"
      showToolbar="true" top="0" left="0" height="330" width="620" homeRowL="0" homeColL="0" colSpanL="4" rowSpanL="4">
      <control name="ChangeLanguage" location="widget" type="button" action="navigate" label="English" targetProperty="/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=Basket%20Rescue/Warehouse.dashboard"/>
      <control name="ShowLots" location="widget" type="button" action="showListing" label="查看选中批次"/>
      <control name="FindLot" location="widget" type="button" action="navigate" label="查询 PART004 批次" targetProperty="/basket-rescue/?lang=zh-CN#/lots/PART004"/>
    </widget>
    <widget name="Suppliers" type="pivot" subtype="pivot" title="供应商交付 · 2026 年 12 月 11 日" dataSource="Basket Rescue/Supplier delivery-zh-CN.pivot"
      showToolbar="true" top="0" left="620" height="330" width="620" homeRowL="0" homeColL="4" colSpanL="4" rowSpanL="4">
      <control name="OpenSuppliers" location="widget" type="button" action="navigate" label="查看采购单和收货记录" targetProperty="/basket-rescue/?lang=zh-CN#/suppliers"/>
    </widget>
    <widget name="Humidity" type="pivot" subtype="pivot" title="湿度告警 · 室外数据回放" dataSource="Basket Rescue/Warehouse humidity-zh-CN.pivot"
      showToolbar="true" top="330" left="0" height="330" width="620" homeRowL="4" homeColL="0" colSpanL="4" rowSpanL="4">
      <control name="OpenHumidity" location="widget" type="button" action="navigate" label="查看 LOC-WARE-001 告警历史" targetProperty="/basket-rescue/?lang=zh-CN#/warehouse"/>
    </widget>
    <widget name="Orders" type="pivot" subtype="pivot" title="礼篮订单 · 演练时间" dataSource="Basket Rescue/Rescue progress-zh-CN.kpi"
      showToolbar="true" top="330" left="620" height="330" width="620" homeRowL="4" homeColL="4" colSpanL="4" rowSpanL="4">
      <control name="OpenRisks" location="widget" type="button" action="navigate" label="查看风险订单" targetProperty="/basket-rescue/?lang=zh-CN#/risks"/>
      <control name="OpenReceipts" location="widget" type="button" action="navigate" label="查看发运回执" targetProperty="/basket-rescue/?lang=zh-CN#/records"/>
    </widget>
  </dashboard>
</items>
}
}
