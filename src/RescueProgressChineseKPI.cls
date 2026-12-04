/// 中文原生看板使用独立显示名称；SQL 计数口径及属性名与英文实时救单指标一致。
Class BasketRescue.RescueProgressChineseKPI Extends %DeepSee.KPI
{

XData KPI [ XMLNamespace = "http://www.intersystems.com/deepsee/kpi" ]
{
<kpi name="Basket Rescue/Rescue progress-zh-CN" sourceType="sql" caption="礼篮订单救援"
     sql="SELECT '礼篮订单' AS Series, COUNT(DISTINCT impactedObjectId) AS OpenOrders, (SELECT COUNT(DISTINCT OrderKey) FROM BasketRescue.Reservation WHERE ShipmentUID IS NOT NULL AND DispatchMinute &lt;= CutoffAtDispatch) AS ShippedOnTime FROM BasketRescue.OpenShortages">
  <property name="OpenOrders" columnNo="2" displayName="未结缺料订单"/>
  <property name="ShippedOnTime" columnNo="3" displayName="截止前已发运"/>
</kpi>
}
}
