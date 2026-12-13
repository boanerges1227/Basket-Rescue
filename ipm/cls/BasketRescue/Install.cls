/// Configure the read-only Gateway application for source and IPM installations.
Class BasketRescue.Install Extends %RegisteredObject
{

/// Install the viewer role and route, returning any security or SQL error to the installer.
ClassMethod ConfigureWeb() As %Status
{
    set sc=$$$OK
    try {
        if $namespace'="SC" { throw ##class(%Exception.General).%New("Install Basket Rescue in the SCO SC namespace") }
        set role="BasketRescueViewer", app="/basket-rescue"
        new $namespace
        set $namespace="%SYS"
        // Enable native BI pages under the existing portal authentication settings.
        set bi("DeepSeeEnabled")=1
        $$$ThrowOnError(##class(Security.Applications).Modify("/csp/sc",.bi))
        if '##class(Security.Roles).Exists(role) {
            set sc=##class(Security.Roles).Create(role,"Read local Basket Rescue projections","%DB_SC:R,%DB_SCSECONDARY:R")
            $$$ThrowOnError(sc)
        }
        set props("NameSpace")="SC",props("DispatchClass")="BasketRescue.Workspace",props("AutheEnabled")=64
        set props("MatchRoles")=":"_role,props("Enabled")=1,props("ServeFiles")=0,props("CSPZENEnabled")=1
        if ##class(Security.Applications).Exists(app) { set sc=##class(Security.Applications).Modify(app,.props) }
        else { set sc=##class(Security.Applications).Create(app,.props) }
        $$$ThrowOnError(sc)
        set $namespace="SC"
        // Grant access only to the shortage projection scoped to this application.
        do ..ExecuteSQL("CREATE OR REPLACE VIEW BasketRescue.OpenShortages AS SELECT impactedObjectId,uid,severity FROM SC_Data.Issue WHERE triggerType='KPI' AND triggerObjectId='BasketRescueShortOrders' AND impactedObjectType='SalesOrder' AND status='open'")
        for table="Component","Reservation","OpenShortages" {
            do ..ExecuteSQL("GRANT SELECT ON BasketRescue."_table_" TO BasketRescueViewer")
        }
    } catch problem { set sc=problem.AsStatus() }
    quit sc
}

/// Execute installation SQL and propagate database errors.
ClassMethod ExecuteSQL(sql As %String)
{
    set rs=##class(%SQL.Statement).%ExecDirect(,sql)
    if rs.%SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE,rs.%Message) }
}

/// Import the review inputs and build their native issue, stock and allocation projections.
ClassMethod LoadSample()
{
    do ##class(BasketRescue.Demo).Run()
    set config=##class(BasketRescue.Transfer).Config()
    do ##class(BasketRescue.Transfer).Seed(config,##class(BasketRescue.Transfer).#DemoInventory)
    set event=##class(BasketRescue.Allocation).Replay(##class(BasketRescue.Allocation).Fixture())
    write !,"Allocation event: ",event.eventId,!
    write "CrunchCo lots: ",##class(BasketRescue.CrunchCoLots).ImportFile(),!
    do ..LoadShelfOrder()
}

/// Seed the isolated lot-controlled order and recalculate its native shortage issue.
ClassMethod LoadShelfOrder()
{
    do ..RefreshWarehouse()
    do ##class(BasketRescue.SupplierPerformance).Refresh()
    do ##class(BasketRescue.Humidity).Seed()
    do ##class(BasketRescue.ShelfOrder).Seed()
    do ##class(BasketRescue.Lifecycle).Seed()
    do ##class(BasketRescue.RescueImpact).Seed()
    do ##class(BasketRescue.Demo).Refresh()
}

/// Build inventory facts and register the shelf-life KPI idempotently.
ClassMethod RefreshWarehouse()
{
    lock +^BasketRescueWarehouseRefresh:30
    if '$test { throw ##class(%Exception.General).%New("Warehouse refresh is busy") }
    try {
        set sc=##class(%DeepSee.Utils).%BuildCube("BasketRescueWarehouse")
        $$$ThrowOnError(sc)
        set spec=##class(%DynamicObject).%FromJSONFile(##class(BasketRescue.Assets).DataFile("warehouse-kpi.json"))
        if '##class(SC.Core.Analytics.KPI.KpiDefinition).nameIDXExists(spec.name) {
            do ##class(SC.Core.API.KPI.KpiApiImpl).CreateKpiDefinition(spec)
        }
        if '##class(SC.Core.Analytics.KPI.KpiDefinition).nameIDXExists(spec.name) {
            throw ##class(%Exception.General).%New("Missing warehouse KPI: "_spec.name)
        }
        // Calculate the summary at installation so the viewer does not need BI execution privileges.
        set rs=##class(%DeepSee.ResultSet).%New()
        $$$ThrowOnError(rs.%PrepareMDX("SELECT [Measures].[%COUNT] ON 0 FROM BasketRescueWarehouse WHERE ([ShelfLife].[H1].[Window].&[short-life])"))
        $$$ThrowOnError(rs.%Execute())
        set ^BasketRescueWarehouseSummary("shortLife")=+rs.%GetOrdinalValue(1,1)
    } catch err {
        lock -^BasketRescueWarehouseRefresh
        throw err
    }
    lock -^BasketRescueWarehouseRefresh
}
}
