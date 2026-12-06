/// Import hourly instrument readings for a bay and keep replay evidence separate from live readings.
Class BasketRescue.HumidityBay Extends %RegisteredObject
{

/// Register a bay's threshold, calibration evidence and operator for subsequent indoor readings.
ClassMethod Configure(bay As %String, openRH As %Numeric, closeRH As %Numeric, actor As %String, reason As %String, mode As %String = "live")
{
    do ..Validate(bay,mode)
    if (openRH'=+openRH)!(closeRH'=+closeRH)!(closeRH<0)!(openRH>100)!(closeRH>=openRH)!(actor="")!(reason="")!($length(actor)>80)!($length(reason)>320) {
        throw ##class(%Exception.General).%New("Bay calibration requires valid thresholds, operator and reason")
    }
    set site=##class(BasketRescue.Humidity).#Site
    lock +^BasketRescueHumidityLock(site):10
    if '$test { throw ##class(%Exception.General).%New("Weather update busy") }
    try {
        set s=..State(site,mode,bay),s.openRH=openRH,s.closeRH=closeRH,s.calibratedBy=actor,s.calibrationBasis=reason
        set s.calibratedUTC=##class(BasketRescue.Humidity).UTC(##class(BasketRescue.Humidity).Now())
        set ^BasketRescueHumidity(site,mode,"bay",bay)=s.%ToJSON()
    } catch err { lock -^BasketRescueHumidityLock(site) throw err }
    lock -^BasketRescueHumidityLock(site)
}

/// Store readings by their reported UTC hour. Reject conflicting duplicates, out-of-order readings and future live hours.
ClassMethod Record(bay As %String, observed As %Integer, rh As %Numeric, instrument As %String, mode As %String = "live")
{
    do ..Validate(bay,mode)
    set site=##class(BasketRescue.Humidity).#Site,now=##class(BasketRescue.Humidity).Now()
    if (observed'?10N)!(observed#3600)!(rh'=+rh)!(rh<0)!(rh>100)!(instrument="")!($length(instrument)>100) {
        throw ##class(%Exception.General).%New("A UTC hour, RH from 0 to 100 and instrument ID are required")
    }
    if (mode="live")&&(observed>now) { throw ##class(%Exception.General).%New("Future indoor observation") }
    set depth=$tlevel
    lock +^BasketRescueHumidityLock(site):10
    if '$test { throw ##class(%Exception.General).%New("Weather update busy") }
    try {
        tstart
        set s=..State(site,mode,bay)
        if observed<s.observed { throw ##class(%Exception.General).%New("Older indoor observation") }
        if (observed=s.observed)&&((rh'=s.rh)!(instrument'=s.instrument)) { throw ##class(%Exception.General).%New("Conflicting indoor observation") }
        if observed>s.observed {
            set s.observed=observed,s.observedUTC=##class(BasketRescue.Humidity).UTC(observed)
            set s.rh=+rh,s.instrument=instrument,s.receivedUTC=##class(BasketRescue.Humidity).UTC(now)
            if rh>=s.openRH { set s.aboveThreshold=1 }
            if rh<s.closeRH { set s.aboveThreshold=0 }
            set ^BasketRescueHumidity(site,mode,"indoor",bay,observed)=s.%ToJSON()
            set ^BasketRescueHumidity(site,mode,"bay",bay)=s.%ToJSON()
        }
        tcommit
    } catch err { if $tlevel>depth { trollback 1 } lock -^BasketRescueHumidityLock(site) throw err }
    lock -^BasketRescueHumidityLock(site)
}

/// Validate the bay identifier and channel before storing a reading.
ClassMethod Validate(bay As %String, mode As %String) [ Private ]
{
    if (bay="")!($length(bay)>60)!((mode'="live")&&(mode'="replay")) { throw ##class(%Exception.General).%New("Invalid bay or weather mode") }
}

/// Return the latest valid bay reading with its calibration rule.
ClassMethod State(site As %String, mode As %String, bay As %String) As %DynamicObject [ Private ]
{
    if $data(^BasketRescueHumidity(site,mode,"bay",bay)) { quit ##class(%DynamicObject).%FromJSON(^BasketRescueHumidity(site,mode,"bay",bay)) }
    set s={},s.bay=bay,s.openRH=75,s.closeRH=70,s.aboveThreshold=0,s.observed=0
    quit s
}

/// Compare indoor and outdoor readings for the same warehouse and UTC hour. Return indoor minus outdoor in percentage points.
ClassMethod Report(site As %String, mode As %String) As %DynamicArray
{
    set result=[],bay="",now=##class(BasketRescue.Humidity).Now()
    for {
        set bay=$order(^BasketRescueHumidity(site,mode,"bay",bay)) quit:bay=""
        set s=..State(site,mode,bay),s.paired=0
        if s.observed {
            set s.stale=(mode="live")&&((now-s.observed)>7200)
            if $data(^BasketRescueHumidity(site,mode,"reading",s.observed)) {
                set outdoor=##class(%DynamicObject).%FromJSON(^BasketRescueHumidity(site,mode,"reading",s.observed))
                set s.paired=1,s.outdoorRH=outdoor.rh,s.deltaPoints=s.rh-outdoor.rh
            }
        }
        do result.%Push(s)
    }
    quit result
}
}
