/// 在回滚事务内核验原生工单、凭据去重、版本与权限。
Class BasketRescue.CoverageReviewTest Extends %RegisteredObject
{
ClassMethod Check(ok As %Boolean, msg As %String)
{
    if 'ok { throw ##class(%Exception.General).%New(msg) }
}

/// 只读取项目专属的原生工单。
ClassMethod Status(uid As %String) As %String
{
    set rows=##class(%SQL.Statement).%ExecDirect(,"SELECT status FROM SC_Data.Issue WHERE uid=? AND triggerObjectId='BasketRescueCoverage'",uid)
    quit $select(rows.%Next():rows.status,1:"")
}

ClassMethod Run()
{
    tstart
    try {
        set tag=$translate($system.Util.CreateGUID(),"-{}","")
        set c={"kind":"create","target":108,"maxLoss":0,"basis":"requested","packDay":"2026-12-11","heldIds":[],"pinnedIds":[],"expectedRevision":0,"due":"2026-12-11T12:00Z"}
        set c.snapshotHash=$zconvert($system.Util.GetEnviron("BR_HASH"),"L"),c.requestId=tag_"-0"
        // 以一个必保的基线订单隔离重复验收与现场演示。
        do c.pinnedIds.%Push("d2713230-03fa-4f9d-a65d-225f15eae2aa")
        set rec=##class(BasketRescue.CoverageReview).Apply(c,"Alex")
        do ..Check(rec.remaining=5,"minimum must be five "_rec.%ToJSON())
        set id=rec.issueId
        do ..Check(..Status(id)="open","native open")
        do ..Check(##class(BasketRescue.CoverageReview).Apply(c,"Alex").receiptId=rec.receiptId,"retry")
        set c.target=109
        do ..Check(##class(BasketRescue.CoverageReview).Apply(c,"Alex").error'="","request replay mismatch")
        set a={"kind":"claim","expectedRevision":1},a.issueId=id,a.requestId=tag_"-1",a.snapshotHash=c.snapshotHash
        do ..Check(##class(BasketRescue.CoverageReview).Apply(a,"Alex").owner="Alex","claim")
        set a.requestId=tag_"-2"
        do ..Check(##class(BasketRescue.CoverageReview).Apply(a,"Bee").error'="","stale revision")
        set a.kind="receive",a.expectedRevision=2,a.qty=3,a.lotId="SIM-1",a.reference=tag_"-A",a.expires="2027-01-01"
        do ..Check(##class(BasketRescue.CoverageReview).Apply(a,"Alex").error'="","21 day rejection")
        // 快照已有的库存批次不能通过新凭据再次登记。
        set a.expires="2027-01-02",a.lotId="179458b8-4e8d-4c9a-9d5d-e45fe68c8012"
        do ..Check(##class(BasketRescue.CoverageReview).Apply(a,"Alex").error="duplicate","stock lot replay")
        set a.lotId=$zconvert(a.lotId,"U")
        do ..Check(##class(BasketRescue.CoverageReview).Apply(a,"Alex").error="duplicate","stock UUID case replay")
        set a.lotId="SIM-1"
        do ..Check(##class(BasketRescue.CoverageReview).Apply(a,"Alex").remaining=2,"partial")
        set a.expectedRevision=3,a.requestId=tag_"-3"
        do ..Check(##class(BasketRescue.CoverageReview).Apply(a,"Alex").error'="","duplicate reference")
        set b={"kind":"close","expectedRevision":3},b.issueId=id,b.requestId=tag_"-4",b.snapshotHash=c.snapshotHash
        do ..Check(##class(BasketRescue.CoverageReview).Apply(b,"Alex",1).error'="","premature close")
        set b.kind="handoff",b.to="Bee"
        do ..Check(##class(BasketRescue.CoverageReview).Apply(b,"Alex").owner="Bee","handoff")
        set a.expectedRevision=4,a.requestId=tag_"-5",a.reference=tag_"-B",a.qty=2,a.lotId="SIM-2"
        do ..Check(##class(BasketRescue.CoverageReview).Apply(a,"Alex").error'="","wrong owner")
        do ..Check(##class(BasketRescue.CoverageReview).Apply(a,"Bee").state="review","ready")
        set b.kind="close",b.requestId=tag_"-6",b.expectedRevision=5 do b.%Remove("to")
        do ..Check(##class(BasketRescue.CoverageReview).Apply(b,"Bee").error'="","supervisor required")
        set b.snapshotHash="stale"
        do ..Check(##class(BasketRescue.CoverageReview).Apply(b,"Lead",1).error'="","hash")
        set b.snapshotHash=c.snapshotHash
        do ..Check(##class(BasketRescue.CoverageReview).Apply(b,"Lead",1).state="closed","closed")
        do ..Check(..Status(id)="closed","native close")
        trollback 1
        do ..Check(..Status(id)="","transaction isolation")
    } catch e { if $tlevel { trollback 1 } throw e }
    write !,"BR17_REVIEW_OK",!
}
}
