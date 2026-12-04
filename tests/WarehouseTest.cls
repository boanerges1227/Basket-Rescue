/// Reconcile facts in the real IRIS BI engine / 通过 MDX 查询核对真实 SCO 立方体。
Class BasketRescue.WarehouseTest Extends %RegisteredObject
{

/// Assert a scalar MDX value / 强制检查查询执行状态与返回单元格，空结果不能冒充零。
ClassMethod CheckCell(measure As %String, window As %String, expected As %Numeric)
{
    set query="SELECT [Measures].["_measure_"] ON 0 FROM BasketRescueWarehouse"
    if window'="" { set query=query_" WHERE ([ShelfLife].[H1].[Window].&["_window_"])" }
    set rs=##class(%DeepSee.ResultSet).%New()
    $$$ThrowOnError(rs.%PrepareMDX(query))
    $$$ThrowOnError(rs.%Execute())
    set value=rs.%GetOrdinalValue(1,1)
    if (value="")||(+value'=expected) { throw ##class(%Exception.General).%New(query_" expected "_expected_" got "_value) }
}

/// Exercise the actual saved library items and SQL listing / 验证可见性并执行真实下钻查询，防止看板缺失时误报通过。
ClassMethod CheckDashboard()
{
    // 原生库应能找到两种语言的看板和全部六张透视表，检测安装遗漏或访问权限不一致。
    for suffix="","-zh-CN" {
        if ##class(%DeepSee.Dashboard.Utils).%DashboardExists("Basket Rescue/Warehouse"_suffix_".dashboard",.id)'=1 {
            throw ##class(%Exception.General).%New("Warehouse dashboard missing or inaccessible "_suffix)
        }
        for name="Shelf life","Supplier delivery","Warehouse humidity" {
            if ##class(%DeepSee.UserLibrary.Utils).%FolderItemExists("Basket Rescue/"_name_suffix_".pivot",.id)'=1 {
                throw ##class(%Exception.General).%New("Warehouse pivot missing "_name_suffix)
            }
        }
    }
    set rs=##class(%DeepSee.ResultSet).%New()
    set query="DRILLTHROUGH SELECT [Measures].[%COUNT] ON 0 FROM BasketRescueWarehouse WHERE ([ShelfLife].[H1].[Window].&[short-life]) %LISTING [Lots]"
    $$$ThrowOnError(rs.%PrepareMDX(query))
    $$$ThrowOnError(rs.%Execute())
    $$$ThrowOnError(rs.%GetListingResultSet(.rows,.fields))
    set hits=0,total=0
    while rows.%Next() {
        set total=total+1
        if rows.%Get("uid")'="d205327a-20e4-4eb7-a7a7-1fb601614e7a" { continue }
        if (rows.%Get("productId")="PART004")&&(+rows.%Get("quantity")=70)&&($piece(rows.%Get("expirationDate")," ",1)="2027-01-01")&&(rows.%Get("Disposition")="short-life") {
            set hits=hits+1
        }
    }
    if rows.%SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(rows.%SQLCODE,rows.%Message) }
    if (hits'=1)||(total'=54) { throw ##class(%Exception.General).%New("Warehouse drill-through failed") }
    // 中文清单通过列别名访问，而批次标识和到期日数据保持一致。
    set query=$replace(query,"%LISTING [Lots]","%LISTING [LotsZH]")
    set query=$replace(query,"[ShelfLife]","[ShelfLifeZH]")
    set rs=##class(%DeepSee.ResultSet).%New()
    $$$ThrowOnError(rs.%PrepareMDX(query))
    $$$ThrowOnError(rs.%Execute())
    $$$ThrowOnError(rs.%GetListingResultSet(.rows,.fields))
    set hits=0,total=0
    while rows.%Next() {
        set total=total+1
        if (rows.%Get("批次编号")="d205327a-20e4-4eb7-a7a7-1fb601614e7a")&&(rows.%Get("物料编号")="PART004")&&(rows.%Get("可发状态")="临期（21 天内）") { set hits=hits+1 }
    }
    if rows.%SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(rows.%SQLCODE,rows.%Message) }
    if (hits'=1)||(total'=54) { throw ##class(%Exception.General).%New("Chinese warehouse drill-through failed") }
}

/// Verify the snapshot after either installation path / 在源码或 IPM 初始化后核对批次及日期边界。
ClassMethod Run()
{
    do ..CheckDashboard()
    do ..CheckCell("%COUNT","",120)
    do ..CheckCell("%COUNT","expired",8)
    do ..CheckCell("%COUNT","short-life",54)
    do ..CheckCell("%COUNT","long-life",58)
    do ..CheckCell("Share","short-life",.45)
    do ..CheckCell("Shippable","short-life",0)
    if '##class(SC.Core.Analytics.KPI.KpiDefinition).nameIDXExists("BasketRescueShortLifeLots") {
        throw ##class(%Exception.General).%New("Warehouse business KPI missing")
    }
    // 通过实际的 SCO 指标 API 执行查询，并验证返回值。
    new %request set %request=##class(%CSP.Request).%New()
    set kpi=##class(SC.Core.API.KPI.KpiApiImpl).GetKpiValue("BasketRescueShortLifeLots")
    if kpi.values.%Get(0).value'=54 { throw ##class(%Exception.General).%New("Warehouse KPI value mismatch") }
    write !,"BR_WAREHOUSE_OK",!
}
}
