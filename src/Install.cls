/// Configure the read-only Gateway application for source and IPM installations.
Class BasketRescue.Install Extends %RegisteredObject
{

/// Install the viewer role and route, returning any security or SQL error to the installer.
/// 在 SC 命名空间安装只读角色和网关路由，并把角色配置或 SQL 授权错误返回给安装器。
ClassMethod ConfigureWeb() As %Status
{
    set sc=$$$OK
    try {
        if $namespace'="SC" { throw ##class(%Exception.General).%New("Install Basket Rescue in the SCO SC namespace") }
        set role="BasketRescueViewer", app="/basket-rescue"
        new $namespace
        set $namespace="%SYS"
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
        set rows=##class(%SQL.Statement).%ExecDirect(,"GRANT SELECT ON BasketRescue.Component TO BasketRescueViewer")
        if rows.%SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(rows.%SQLCODE,rows.%Message) }
    } catch problem { set sc=problem.AsStatus() }
    quit sc
}

/// Import the review inputs and build their native issue, stock and allocation projections.
/// 导入礼篮订单并刷新原生缺料问题，再初始化调出仓库存、重放分配事件和导入官方批次。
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
/// 初始化隔离的批次订单，再按实际可发库存刷新原生缺料问题。
ClassMethod LoadShelfOrder()
{
    do ##class(BasketRescue.ShelfOrder).Seed()
    do ##class(BasketRescue.Demo).Refresh()
}
}
