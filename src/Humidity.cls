/// Harrisburg 仓库室外相对湿度、SCO 原生 Issue 和值班记录。
Class BasketRescue.Humidity Extends %RegisteredObject
{

Parameter Site = "LOC-WARE-001";

/// 初始化官方地点以及无适配器业务服务；已有官方记录保持原样。
ClassMethod Install()
{
    set site=..#Site
    if '##class(SC.Data.Location).uidIndexExists(site) {
        set r=##class(SC.Data.Location).%New()
        set r.uid=site,r.name="CrunchCo Distribution Center",r.type="Warehouse",r.city="Harrisburg"
        set r.status="Active",r.street="1500 Sweetwater Rd",r.stateProvinceIso2="PA"
        set r.postalCode="17111",r.countryIso3="USA",r.latitude=40.264070,r.longitude=-76.795410
        set sc=r.%Save()
        $$$ThrowOnError(sc)
    }
    set production=##class(Ens.Director).GetActiveProductionName()
    if production="" { set production="SC.Core.BP.SCDefaultProduction" }
    do ..AddHost(production,"Basket Rescue Weather","BasketRescue.HumidityService",0)
    if $system.Util.GetEnviron("BASKET_WEATHER_LIVE")=1 {
        do ..AddHost(production,"Basket Rescue Live Weather","BasketRescue.HumidityLiveService",1)
    }
    set sc=##class(Ens.Director).UpdateProduction()
    $$$ThrowOnError(sc)
}

/// 使用 SCO 自带的生产配置 API，只安装本项目的业务主机。
ClassMethod AddHost(production As %String, name As %String, class As %String, pool As %Integer) [ Private ]
{
    set item=##class(Ens.Config.Production).OpenItemByConfigName(production_"||"_name,.status)
    if $isobject(item) {
        if item.ClassName'=class { throw ##class(%Exception.General).%New("Weather host name conflict") }
        quit
    }
    set sc=##class(SC.Core.Util.SCDefaultProductionUtil).AddBusinessItem(production,name,class,"Basket Rescue",1,0,pool,"Hourly outdoor humidity",$select(pool:900,1:""))
    $$$ThrowOnError(sc)
}

/// 初始化到 81% 的第一次确认告警；重复安装不得覆写后续值班和恢复记录。
ClassMethod Seed()
{
    do ..Install()
    set site=..#Site
    lock +^BasketRescueHumidityLock(site):30
    if '$test { throw ##class(%Exception.General).%New("Weather initialization busy") }
    try {
        for mode="replay","live" {
            set kpi=$select(mode="live":"BasketRescueHumidityLive",1:"BasketRescueHumidityReplay")
            if $get(^BasketRescueHumidity(site,mode,"dirty"))||('##class(SC.Core.Analytics.KPI.KpiDefinition).nameIDXExists(kpi)) { do ..Sync(site,mode) }
        }
    } catch err { lock -^BasketRescueHumidityLock(site) throw err }
    lock -^BasketRescueHumidityLock(site)
    set last=$get(^BasketRescueHumidity(site,"replay","lastStep"),-1)
    for i=last+1:1:2 {
        set report=..Poll(i)
        if report.dataStatus'="current" { throw ##class(%Exception.General).%New("Weather replay: "_report.dataStatus) }
    }
}

/// 通过正在运行的 SCO Data Integration 生产业务服务发起一次真实 HTTP 请求。
ClassMethod Poll(step As %String = "live") As %DynamicObject
{
    set sc=##class(Ens.Director).CreateBusinessService("Basket Rescue Weather",.service)
    $$$ThrowOnError(sc)
    set request={},request.step=step
    set sc=service.ProcessInput(request,.result)
    $$$ThrowOnError(sc)
    quit result
}

/// 转换 UTC 时间，避免运行主机时区影响小时去重和确认延迟的计算。
ClassMethod Now() As %Integer
{
    set ts=$ztimestamp
    quit (($piece(ts,",",1)-47117)*86400)+($piece(ts,",",2)\1)
}

/// 以 ISO 8601 UTC 展示有效时刻，缺失时刻保留为空。
ClassMethod UTC(epoch As %Integer) As %String
{
    if epoch="" { quit "" }
    quit $translate($zdatetime((47117+(epoch\86400))_","_(epoch#86400),3,1)," ","T")_"Z"
}

/// 网络延迟在加锁前发生；随后同一仓库的状态、值班记录与 KPI 更新串行处理。
ClassMethod Fetch(step As %String) As %DynamicObject
{
    set site=..#Site,mode=$select(step="live":"live",1:"replay")
    if (mode="replay")&&(step'?1.5N)&&(step'="stale")&&(step'="error")&&(step'="missing") {
        throw ##class(%Exception.General).%New("Invalid replay step")
    }
    set status="current",sample=""
    try {
        set client=##class(%Net.HttpRequest).%New(),client.Server="weather",client.Port=8080,client.Timeout=12
        set sc=client.Get($select(mode="live":"/v1/live",1:"/v1/replay/"_step))
        $$$ThrowOnError(sc)
        if client.HttpResponse.StatusCode'=200 { set status="service-error" }
        else { set sample=##class(%DynamicObject).%FromJSON(client.HttpResponse.Data) }
    } catch err { set status="service-error" }
    lock +^BasketRescueHumidityLock(site):30
    if '$test { throw ##class(%Exception.General).%New("Weather update busy") }
    try {
        if $get(^BasketRescueHumidity(site,mode,"dirty")) { do ..Sync(site,mode) }
        set state=..State(site,mode),now=..Now()
        if status="current" { set status=..Check(sample,state,mode,now) }
        set state.updatedUTC=..UTC(now),state.dataStatus=status
        if status="current" { do ..Apply(site,mode,sample,state,now,step) }
        else { set ^BasketRescueHumidity(site,mode,"state")=state.%ToJSON() }
        if $get(^BasketRescueHumidity(site,mode,"dirty")) { do ..Sync(site,mode) }
        set result=..Report(mode)
    } catch err { lock -^BasketRescueHumidityLock(site) throw err }
    lock -^BasketRescueHumidityLock(site)
    quit result
}

/// 拒绝格式错误、缺失、过期、倒序及同小时冲突读数，回放用场景时钟，实时用服务器时间。
ClassMethod Check(sample As %DynamicObject, state As %DynamicObject, mode As %String, now As %Integer) As %String [ Private ]
{
    if (sample.warehouse'=..#Site)!(sample.mode'=mode)!(sample.source="") { quit "invalid" }
    if (sample.%GetTypeOf("rh")="null")!(sample.%GetTypeOf("rh")="unassigned") { quit "missing" }
    if (sample.%GetTypeOf("rh")'="number")!(sample.rh<0)!(sample.rh>100) { quit "invalid" }
    if (sample.%GetTypeOf("observed")'="number")!(sample.observed'?10N)!(sample.observed#3600) { quit "invalid" }
    if sample.%GetTypeOf("clock")'="number" { quit "invalid" }
    set measured=sample.%Get("measured",sample.observed)
    if (measured'?10N)!(measured<sample.observed)!(measured>=(sample.observed+3600)) { quit "invalid" }
    set age=$select(mode="live":now,1:sample.clock)-measured
    if (age<0)!(age>7200) { quit "stale" }
    if sample.observed<state.lastEpoch { quit "out-of-order" }
    if sample.observed=state.lastEpoch { quit $select(sample.rh=state.rh:"current",1:"conflicting-hour") }
    quit "current"
}

/// 每个小时只接受一次；缺少中间小时则重置连续次数，活动事件仍保持打开。
ClassMethod Apply(site As %String, mode As %String, sample As %DynamicObject, state As %DynamicObject, now As %Integer, step As %String) [ Private ]
{
    if sample.observed=state.lastEpoch { set ^BasketRescueHumidity(site,mode,"state")=state.%ToJSON() quit }
    set depth=$tlevel
    try {
        tstart
        if sample.observed'=(state.lastEpoch+3600) { set state.highCount=0,state.lowCount=0 }
        set state.highCount=$select(sample.rh>=state.openRH:state.highCount+1,1:0)
        set state.lowCount=$select(sample.rh<state.closeRH:state.lowCount+1,1:0)
        set state.rh=sample.rh,state.lastEpoch=sample.observed,state.observedUTC=..UTC(sample.%Get("measured",sample.observed)),state.source=sample.source
        set state.lastMeasured=sample.%Get("measured",sample.observed),state.transport=sample.%Get("transport","Compose HTTP")
        set sample.updatedUTC=state.updatedUTC,^BasketRescueHumidity(site,mode,"reading",sample.observed)=sample.%ToJSON()
        if mode="replay" { set ^BasketRescueHumidity(site,mode,"lastStep")=+step }
        if 'state.active&&(state.highCount>=2) {
            set state.active=1,state.startEpoch=sample.observed-3600,state.startedUTC=..UTC(state.startEpoch)
            set state.issueId="",ep={},ep.startEpoch=state.startEpoch,ep.startedUTC=state.startedUTC
            set ep.openedUTC=..UTC(now),ep.openedEpoch=now,ep.owner="",ep.issueId="",ep.verdict="",ep.ackSeconds=""
            set ^BasketRescueHumidity(site,mode,"episode",state.startEpoch)=ep.%ToJSON()
            do ..Log(site,mode,state.startEpoch,"opened","SCO","",now)
            set ^BasketRescueHumidity(site,mode,"dirty")=1
        }
        if state.active&&(state.lowCount>=2) {
            set ep=..Episode(site,mode,state.startEpoch),ep.recoveredUTC=state.observedUTC
            set ep.durationHours=(sample.observed-state.startEpoch)/3600,state.active=0
            set ^BasketRescueHumidity(site,mode,"episode",state.startEpoch)=ep.%ToJSON()
            do ..Log(site,mode,state.startEpoch,"recovered","SCO","Two hourly readings below the recovery threshold",now)
            set ^BasketRescueHumidity(site,mode,"dirty")=1
        }
        set ^BasketRescueHumidity(site,mode,"active")=state.active
        set ^BasketRescueHumidity(site,mode,"state")=state.%ToJSON()
        tcommit
    } catch err { if $tlevel>depth { trollback 1 } throw err }
}

/// 先提交事实再建 cube，使 DeepSee 构建进程可见；失败时保留 dirty 标记，下一次接收优先补偿。
ClassMethod Sync(site As %String, mode As %String) [ Private ]
{
    set spec=##class(%DynamicObject).%FromJSONFile(##class(BasketRescue.Assets).DataFile("humidity-kpi.json"))
    if mode="live" {
        set spec.name="BasketRescueHumidityLive",spec.label="Harrisburg outdoor humidity (NOAA KMDT)"
        do spec.deepseeKpiSpec.kpiConditions.%Set(0,"[Live].[H1].[State].&[Alert]")
    }
    set sc=##class(%DeepSee.Utils).%BuildCube("BasketRescueHumidity")
    $$$ThrowOnError(sc)
    if '##class(SC.Core.Analytics.KPI.KpiDefinition).nameIDXExists(spec.name) {
        do ##class(SC.Core.API.KPI.KpiApiImpl).CreateKpiDefinition(spec)
    }
    set kpi=##class(SC.Core.API.KPI.KpiApiImpl).GetKpiDefinitionByName(spec.name)
    set sc=##class(SC.Core.Util.KpiIssueUtil).updateIssuesForKpi(kpi,.total,.created,.existing,.closed)
    $$$ThrowOnError(sc)
    set state=..State(site,mode),rows=..OpenIssues(spec.name,site)
    if rows.%SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(rows.%SQLCODE,rows.%Message) }
    set found=rows.%Next()
    // SCO 1.7.3 会将旧的已关闭 Issue 计入 existing。仅在 KPI 仍匹配且无打开记录时登记复发事件。
    if state.active&&('found)&&(total=1)&&(existing>0) {
        set body={},body.uid="BR-HUM-"_mode_"-"_state.startEpoch,body.status="open",body.severity=spec.defaultIssueSeverity
        set body.impactedObjectId=site,body.impactedObjectType="Location",body.triggerObjectId=spec.name,body.triggerType="KPI"
        set body.description=spec.description
        do ..CreateOccurrence(body)
        set rows=..OpenIssues(spec.name,site),found=rows.%Next()
    }
    if found'=state.active { throw ##class(%Exception.General).%New("Humidity KPI disagrees with saved state") }
    if found {
        set state.issueId=rows.uid
        if rows.%Next() { throw ##class(%Exception.General).%New("Duplicate humidity issues") }
        set ep=..Episode(site,mode,state.startEpoch),ep.issueId=state.issueId
        set ^BasketRescueHumidity(site,mode,"episode",state.startEpoch)=ep.%ToJSON()
    } else { set state.issueId="" }
    set ^BasketRescueHumidity(site,mode,"state")=state.%ToJSON()
    kill ^BasketRescueHumidity(site,mode,"dirty")
}

/// 原生 Data API 在生产作业中同样需要 REST 响应对象以传递创建状态。
ClassMethod CreateOccurrence(body As %DynamicObject) [ Private ]
{
    new %request,%response
    set %request=##class(%CSP.Request).%New(),%response=##class(%CSP.Response).%New()
    set created=##class(SC.Core.API.Data.IssueApiImpl).CreateIssue(body)
    if +%response.Status>=400 { throw ##class(%Exception.General).%New("Native issue creation failed: "_%response.Status) }
}

/// 只匹配当前 KPI 与当前地点，由原生 Issue 表判断是否仍存在活跃记录。
ClassMethod OpenIssues(kpi As %String, site As %String) As %SQL.StatementResult [ Private ]
{
    set rows=##class(%SQL.Statement).%ExecDirect(,"SELECT uid FROM SC_Data.Issue WHERE triggerType='KPI' AND triggerObjectId=? AND impactedObjectType='Location' AND impactedObjectId=? AND status='open'",kpi,site)
    if rows.%SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(rows.%SQLCODE,rows.%Message) }
    quit rows
}

/// 获取默认阈值与可持久化状态；配置以仓库和来源为单位保存。
ClassMethod State(site As %String, mode As %String) As %DynamicObject [ Private ]
{
    if $data(^BasketRescueHumidity(site,mode,"state")) { quit ##class(%DynamicObject).%FromJSON(^BasketRescueHumidity(site,mode,"state")) }
    set s={},s.warehouse=site,s.mode=mode,s.active=0,s.openRH=75,s.closeRH=70,s.lastEpoch=0
    set s.highCount=0,s.lowCount=0,s.startedUTC="",s.observedUTC="",s.updatedUTC="",s.source="",s.issueId=""
    set s.dataStatus="no-data",s.rh="",s.startEpoch=0
    quit s
}

/// 每条事件保留独立记录，即使同一仓库和规则后来再次超限也可追溯。
ClassMethod Episode(site As %String, mode As %String, start As %Integer) As %DynamicObject [ Private ]
{
    quit ##class(%DynamicObject).%FromJSON(^BasketRescueHumidity(site,mode,"episode",start))
}

/// 把每个值班动作独立入账，记录实际发生时间以及原生 Issue 对应的事件。
ClassMethod Log(site As %String, mode As %String, start As %Integer, action As %String, actor As %String, note As %String, now As %Integer) [ Private ]
{
    set log={},log.action=action,log.actor=actor,log.note=note,log.utc=..UTC(now)
    set seq=$increment(^BasketRescueHumidity(site,mode,"sequence"))
    set ^BasketRescueHumidity(site,mode,"log",start,seq)=log.%ToJSON()
}

/// 值班负责人确认、交接或判定误报；必须携带当前 Issue 身份，不能操作后续同仓告警。
ClassMethod Duty(issueId As %String, action As %String, actor As %String, note As %String = "", mode As %String = "replay") As %DynamicObject
{
    if ((mode'="live")&&(mode'="replay"))!(issueId="")!(actor="")!($length(actor)>80)!($length(note)>320) {
        throw ##class(%Exception.General).%New("Invalid duty entry")
    }
    set site=..#Site,depth=$tlevel
    lock +^BasketRescueHumidityLock(site):10
    if '$test { throw ##class(%Exception.General).%New("Weather update busy") }
    try {
        tstart
        set s=..State(site,mode)
        if 's.active||(issueId'=s.issueId) { throw ##class(%Exception.General).%New("Issue is no longer active") }
        set ep=..Episode(site,mode,s.startEpoch),now=..Now()
        if action="ack" {
            if ep.owner="" { set ep.owner=actor,ep.ackSeconds=now-ep.openedEpoch }
            elseif ep.owner'=actor { throw ##class(%Exception.General).%New("Issue already acknowledged; hand off instead") }
        } elseif action="handoff" {
            if (actor'=ep.owner)!(note="")!($length(note)>80) { throw ##class(%Exception.General).%New("Current owner and new owner required") }
            set ep.owner=note
        } elseif (action="confirmed")!(action="false-alarm") {
            if actor'=ep.owner { throw ##class(%Exception.General).%New("Review requires the current owner") }
            set ep.verdict=action
        } else { throw ##class(%Exception.General).%New("Unknown duty action") }
        do ..Log(site,mode,s.startEpoch,action,actor,note,now)
        set ^BasketRescueHumidity(site,mode,"episode",s.startEpoch)=ep.%ToJSON()
        tcommit
        set result=..Report(mode)
    } catch err { if $tlevel>depth { trollback 1 } lock -^BasketRescueHumidityLock(site) throw err }
    lock -^BasketRescueHumidityLock(site)
    quit result
}

/// 配置本仓库指定来源的阈值；保留活动事件，只将新读数用于新规则的连续判断。
ClassMethod Configure(openRH As %Numeric, closeRH As %Numeric, mode As %String = "replay")
{
    if ((mode'="live")&&(mode'="replay"))!(openRH'=+openRH)!(closeRH'=+closeRH)!(closeRH<0)!(openRH>100)!(closeRH>=openRH) {
        throw ##class(%Exception.General).%New("Expected 0 <= recovery threshold < opening threshold <= 100")
    }
    set site=..#Site
    lock +^BasketRescueHumidityLock(site):10
    if '$test { throw ##class(%Exception.General).%New("Weather update busy") }
    try {
        set s=..State(site,mode)
        if (s.openRH'=openRH)!(s.closeRH'=closeRH) {
            set s.openRH=openRH,s.closeRH=closeRH,s.highCount=0,s.lowCount=0
            set ^BasketRescueHumidity(site,mode,"state")=s.%ToJSON()
        }
    } catch err { lock -^BasketRescueHumidityLock(site) throw err }
    lock -^BasketRescueHumidityLock(site)
}

/// 只读看板投影；室外模型值与回放来源清楚标明，实时源断更时按读取时间标为过期。
ClassMethod Report(mode As %String = "replay") As %DynamicObject
{
    if (mode'="live")&&(mode'="replay") { throw ##class(%Exception.General).%New("Invalid weather mode") }
    set site=..#Site,s=..State(site,mode),s.history=[],s.metrics={},s.durationHours=0
    if s.active { set s.durationHours=(s.lastEpoch-s.startEpoch)/3600 }
    if (mode="live")&&(s.dataStatus="current")&&((..Now()-s.%Get("lastMeasured",s.lastEpoch))>7200) { set s.dataStatus="stale" }
    set s.advice="Inspect moisture-sensitive cartons and storage bays. Verify indoor RH before moving stock."
    set s.nativeIssuePath=$select(s.issueId="":"",1:"/api/SC/scdata/v1/issues/"_s.issueId),s.outdoor=1,s.location="Harrisburg, PA"
    set s.bays=##class(BasketRescue.HumidityBay).Report(site,mode)
    set start="",reviewed=0,falseCount=0,acks=0,seconds=0,episodes=0
    for {
        set start=$order(^BasketRescueHumidity(site,mode,"episode",start),-1) quit:start=""
        set ep=..Episode(site,mode,start),episodes=episodes+1
        if ep.verdict'="" { set reviewed=reviewed+1,falseCount=falseCount+(ep.verdict="false-alarm") }
        if ep.ackSeconds'="" { set acks=acks+1,seconds=seconds+ep.ackSeconds }
        if s.history.%Size()<25 {
            set seq="",ep.events=[]
            for {
                set seq=$order(^BasketRescueHumidity(site,mode,"log",start,seq)) quit:seq=""
                do ep.events.%Push(##class(%DynamicObject).%FromJSON(^BasketRescueHumidity(site,mode,"log",start,seq)))
            }
            do s.history.%Push(ep)
        }
    }
    set s.metrics.episodes=episodes,s.metrics.reviewed=reviewed,s.metrics.falseAlarms=falseCount,s.metrics.acknowledged=acks
    if reviewed { set s.metrics.falseAlarmRatePct=$justify(100*falseCount/reviewed,0,2)+0 }
    if acks { set s.metrics.meanAckSeconds=$justify(seconds/acks,0,1)+0 }
    quit s
}
}
