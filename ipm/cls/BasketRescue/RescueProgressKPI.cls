/// Count distinct orders with active alerts or native shipments each time the dashboard opens.
Class BasketRescue.RescueProgressKPI Extends %DeepSee.KPI
{

XData KPI [ XMLNamespace = "http://www.intersystems.com/deepsee/kpi" ]
{
<kpi name="Basket Rescue/Rescue progress" sourceType="sql" caption="Basket order rescue"
     sql="SELECT 'Basket orders' AS Series, COUNT(DISTINCT impactedObjectId) AS OpenOrders, (SELECT COUNT(DISTINCT OrderKey) FROM BasketRescue.Reservation WHERE ShipmentUID IS NOT NULL AND DispatchMinute &lt;= CutoffAtDispatch) AS ShippedOnTime FROM BasketRescue.OpenShortages">
  <property name="OpenOrders" columnNo="2" displayName="Open shortage orders"/>
  <property name="ShippedOnTime" columnNo="3" displayName="Shipped by cutoff"/>
</kpi>
}
}
