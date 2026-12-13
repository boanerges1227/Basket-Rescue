Class BasketRescue.Demo Extends %RegisteredObject
{

/// Import the mounted order file, then report the saved shortage and the resulting SCO issue.
ClassMethod Run(file As %String = "")
{
    if file="" { set file=##class(BasketRescue.Assets).DataFile("order.json") }
    set sample = ##class(%DynamicObject).%FromJSONFile(file)
    set sc = ##class(BasketRescue.Import).Load(sample)
    $$$ThrowOnError(sc)
    set report = ##class(BasketRescue.Import).Inspect(sample.orderId,1)
    write !,report.%ToJSON(),!
    do ..Refresh()
    set issue = ..FindOpenIssue(sample.orderId)
    if $isobject(issue)'=(report.shortages.%Size()>0) {
        throw ##class(%Exception.General).%New("SCO issue disagrees with order shortage: "_sample.orderId)
    }
    if $isobject(issue) { write issue.%ToJSON(),! } else { write "No shortage issue for ",sample.orderId,! }
}

/// Rebuild order facts and let the issue-enabled SCO KPI open or close issues.
ClassMethod Refresh()
{
    // Serialize refreshes so concurrent imports cannot rebuild the cube or register the KPI twice.
    lock +^BasketRescueRefresh:30
    if '$test { throw ##class(%Exception.General).%New("KPI refresh is busy") }
    try {
        set sc = ##class(%DeepSee.Utils).%BuildCube("BasketRescueOrders")
        $$$ThrowOnError(sc)
        set spec = ##class(%DynamicObject).%FromJSONFile(##class(BasketRescue.Assets).DataFile("kpi.json"))
        if '##class(SC.Core.Analytics.KPI.KpiDefinition).nameIDXExists(spec.name) {
            do ##class(SC.Core.API.KPI.KpiApiImpl).CreateKpiDefinition(spec)
        }
        set kpi = ##class(SC.Core.API.KPI.KpiApiImpl).GetKpiDefinitionByName(spec.name)
        if '$isobject(kpi) { throw ##class(%Exception.General).%New("Missing SCO KPI definition") }
        set sc = ##class(SC.Core.Util.KpiIssueUtil).updateIssuesForKpi(kpi,.total,.created,.existing,.closed)
        $$$ThrowOnError(sc)
        write "KPI ",spec.name,": matched=",total,", created=",created,", existing=",existing,", closed=",closed,!
    } catch error {
        lock -^BasketRescueRefresh
        throw error
    }
    lock -^BasketRescueRefresh
}

/// Find the single open issue for this KPI and order. Return an empty value if none exists.
ClassMethod FindOpenIssue(orderKey As %String) As %DynamicObject
{
    set rows = ##class(%SQL.Statement).%ExecDirect(,"SELECT uid, status, severity, triggerObjectId, impactedObjectId FROM SC_Data.Issue WHERE triggerType='KPI' AND triggerObjectId='BasketRescueShortOrders' AND impactedObjectType='SalesOrder' AND impactedObjectId=? AND status='open'",orderKey)
    if rows.%SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(rows.%SQLCODE,rows.%Message) }
    if 'rows.%Next() { quit "" }
    set issue = {}, issue.uid = rows.uid, issue.status = rows.status, issue.severity = +rows.severity
    set issue.kpi = rows.triggerObjectId, issue.orderId = rows.impactedObjectId
    if rows.%Next() { throw ##class(%Exception.General).%New("Duplicate open SCO issues for "_orderKey) }
    quit issue
}
}
