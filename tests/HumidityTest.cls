/// Run threshold crossings, deduplication, shift actions, failures and native Issue recovery through the production HTTP path.
Class BasketRescue.HumidityTest Extends %RegisteredObject
{

/// Report each failed assertion by name, including missing expected Issues.
ClassMethod Check(value As %Boolean, message As %String)
{
    if 'value { throw ##class(%Exception.General).%New(message) }
}

/// Inspect the native SQL Issue row as well as the projected active flag.
ClassMethod Native(uid As %String, status As %String)
{
    &sql(SELECT COUNT(*) INTO :n FROM SC_Data.Issue WHERE uid=:uid AND status=:status AND impactedObjectType='Location' AND triggerType='KPI' AND triggerObjectId='BasketRescueHumidityReplay' AND impactedObjectId='LOC-WARE-001')
    if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
    do ..Check(n=1,"Missing native humidity issue: "_status)
}

/// Run in an isolated project. Advance replay to the next incident while preserving its history.
ClassMethod Run()
{
    set site=##class(BasketRescue.Humidity).#Site
    do ##class(BasketRescue.Humidity).Seed()
    do ##class(BasketRescue.Humidity).Configure(75,70)
    set last=$get(^BasketRescueHumidity(site,"replay","lastStep"),2)
    // Advance to a fresh six-hour boundary, verify a new incident from normal readings and leave an active alert for the demo.
    set base=((last\6)+1)*6
    for i=last+1:1:base { set s=##class(BasketRescue.Humidity).Poll(i) }
    do ..Check('s.active,"Expected normal state")
    set s=##class(BasketRescue.Humidity).Poll(base+1)
    do ..Check('s.active&&(s.highCount=1),"First 75% reading must not open")
    set s=##class(BasketRescue.Humidity).Poll(base+1)
    do ..Check('s.active&&(s.highCount=1),"Duplicate 75% advanced count")
    set s=##class(BasketRescue.Humidity).Poll(base+2),uid=s.issueId,episodes=s.metrics.episodes
    do ..Check(s.active&&(uid'="")&&(s.durationHours=1),"Second hour should open issue")
    do ..Native(uid,"open")
    set s=##class(BasketRescue.Humidity).Duty(uid,"ack","Alex")
    set s=##class(BasketRescue.Humidity).Duty(uid,"handoff","Alex","Pat")
    set s=##class(BasketRescue.Humidity).Duty(uid,"false-alarm","Pat","Indoor RH inspected")
    set ep=s.history.%Get(0)
    do ..Check((ep.owner="Pat")&&(ep.verdict="false-alarm")&&(ep.ackSeconds'=""),"Missing duty evidence")
    do ..Check((s.metrics.reviewed>0)&&(s.metrics.falseAlarms>0),"Missing duty metrics")
    set s=##class(BasketRescue.Humidity).Poll(base+3)
    do ..Check((s.issueId=uid)&&(s.metrics.episodes=episodes),"Persisting high created duplicate")
    for step="missing","stale","error" {
        set s=##class(BasketRescue.Humidity).Poll(step)
        do ..Check((s.issueId=uid)&&(s.dataStatus=$select(step="error":"service-error",1:step))&&(s.rh=84),"Invalid feed changed confirmed state")
    }
    set s=##class(BasketRescue.Humidity).Poll(base+4)
    do ..Check(s.active&&(s.lowCount=1),"Single low prematurely closed issue")
    set s=##class(BasketRescue.Humidity).Poll(base+4)
    do ..Check(s.active&&(s.lowCount=1),"Duplicate low closed issue")
    set s=##class(BasketRescue.Humidity).Poll(base+5)
    do ..Check('s.active&&(s.history.%Get(0).recoveredUTC=s.observedUTC),"Recovery missing")
    do ..Native(uid,"closed")
    set s=##class(BasketRescue.Humidity).Poll(base+2)
    do ..Check((s.dataStatus="out-of-order")&&('s.active),"Old report reopened issue")
    set s=##class(BasketRescue.Humidity).Poll(base+7)
    set s=##class(BasketRescue.Humidity).Poll(base+9)
    do ..Check('s.active&&(s.highCount=1),"Nonconsecutive high hours opened issue")
    for i=base+12:1:base+14 { set s=##class(BasketRescue.Humidity).Poll(i) }
    do ..Check(s.active&&(s.issueId'=uid),"New episode did not get its own native issue")
    do ##class(BasketRescue.HumidityBay).Configure("QA-BAY",68,60,"QA","Fixture calibration","replay")
    do ##class(BasketRescue.HumidityBay).Record("QA-BAY",s.lastEpoch,67,"QA replay meter","replay")
    set s=##class(BasketRescue.Humidity).Report(),it=s.bays.%GetIterator()
    while it.%GetNext(.index,.b) { quit:b.bay="QA-BAY" }
    do ..Check((b.paired=1)&&(b.deltaPoints=-14)&&(b.openRH=68),"Hourly indoor/outdoor comparison failed")
    write !,"BR_HUMIDITY_OK",!
}
}
