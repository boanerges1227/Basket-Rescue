/// 限本机操作员使用的齐套复核。仅维护本项目的原生工单和演练凭据，不修改库存。
Class BasketRescue.CoverageReview Extends %RegisteredObject
{

/// 在服务端按已安装快照重算整单基线与最小补货量，拒绝客户端传入的结果。
ClassMethod Evaluate(raw As %String, previous As %String, actor As %String, supervisor As %Integer, folder As %String, manifest As %String, now As %String) As %String [ Language = python, Private ]
{
    import json, hashlib, datetime, re
    from pathlib import Path
    from collections import Counter, defaultdict

    def encode(x):
        return json.dumps(x, sort_keys=True, separators=(',', ':'))
    def digest(x):
        return hashlib.sha256(encode(x).encode()).hexdigest()
    def identifier(x):
        return type(x) is str and re.fullmatch(r'[A-Za-z0-9_.:-]{1,80}', x)
    # UUID 统一为小写用于去重。保留凭据中录入的原始批号。
    def lotkey(key):
        return key.lower() if re.fullmatch(r'[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}',key) else key
    def integer(x, lo, hi):
        return type(x) is int and lo <= x <= hi

    def check():
        # 业务约束来自经过校验的服务器文件，后续动作沿用创建时的条件。
        cmd=json.loads(raw)
        kind=cmd['kind']
        old=json.loads(previous) if previous else None
        if not identifier(cmd['requestId']) or not actor or len(actor)>60:
            return dict(error='identity')
        if not integer(cmd['expectedRevision'],0,10000) or cmd['expectedRevision']!=(old['revision'] if old else 0):
            return dict(error='stale')
        data=json.loads((Path(folder)/'basket-rescue-web'/'sales.json').read_bytes())
        sha=hashlib.sha256(Path(manifest).read_bytes()).hexdigest()
        if data['day']!='2026-12-11' or data['snapshotHash']!=sha or cmd['snapshotHash']!=sha or data['issues']:
            return dict(error='snapshot')
        keys=['snapshotHash','basis','packDay','target','maxLoss','heldIds','pinnedIds']
        common={'kind','requestId','expectedRevision','snapshotHash'}
        fields={'create':set(keys)|{'due'},'claim':set(),'receive':{'qty','expires','lotId','reference'},
                'handoff':{'to'},'close':set()}
        if kind not in fields or set(cmd)!=common|fields[kind]|(set() if kind=='create' else {'issueId'}):
            return dict(error='fields')
        if (kind=='create') != (old is None):
            return dict(error='missing')
        spec={k:cmd[k] for k in keys} if not old else old['spec']
        basis=spec['basis']
        day=spec['packDay']
        def date(x):
            return datetime.datetime.strptime(x, '%Y-%m-%d').date()
        if basis not in ('requested','promised') or not data['day']<=day<='2027-01-31' or str(date(day))!=day or spec['snapshotHash']!=sha:
            return dict(error='snapshot')
        cutoff=str(date(day)+datetime.timedelta(days=21))
        for k in ('pinnedIds','heldIds'):
            if type(spec[k]) is not list or len(set(spec[k]))!=len(spec[k]) or not all(identifier(i) for i in spec[k]):
                return dict(error='invalid')
            spec[k].sort()
        # 只有所有其他物料都足够时，单个瓶颈的排序下界才成立。
        orders=defaultdict(Counter)
        dates={}
        for row in data['lines']:
            if row['open'] and row[basis] and row[basis]<=day:
                oid=row['order']
                dates[oid]=row[basis]
                for sku,n in data['bom'][row['sku']].items():
                    orders[oid][sku]+=n*row['open']
        stock=Counter()
        if set(spec['heldIds'])-{l['id'] for l in data['lots']}:
            return dict(error='lot')
        for lot in data['lots']:
            if lot['id'] not in spec['heldIds'] and lot['unit'].upper()=='EACH' and lot['expires'][:10]>cutoff:
                stock[lot['sku']]+=lot['qty']
        total=Counter()
        for order in orders.values():
            total.update(order)
        shortage=total-stock
        if len(shortage)!=1:
            return dict(error='scope')
        sku=next(iter(shortage))
        baseline=set()
        free=stock[sku]
        for oid in sorted(orders,key=lambda i:(dates[i],i)):
            if orders[oid][sku]<=free:
                baseline.add(oid)
                free-=orders[oid][sku]
        pins=set(spec['pinnedIds'])
        target=spec['target']
        loss=spec['maxLoss']
        if pins-set(orders) or not integer(target,1,len(orders)) or not integer(loss,0,9999):
            return dict(error='constraints')
        # 必保单先取，再满足基线保留数，最后选取其余用量最少的整单。
        rank=lambda i:(orders[i][sku],dates[i],i)
        keep=pins | set(sorted(baseline-pins,key=rank)[:max(0,len(baseline-pins)-loss)])
        chosen=keep | set(sorted(set(orders)-keep,key=lambda i:(orders[i][sku],i not in baseline,dates[i],i))[:max(0,target-len(keep))])
        minimum=max(0,sum(orders[i][sku] for i in chosen)-stock[sku])
        if minimum==0:
            return dict(error='covered')
        evidence=digest(['1.7.0',data['day'],spec,sorted(baseline),sorted(chosen),minimum,sku,data['lots']])
        if old and old['evidence']!=evidence:
            return dict(error='snapshot')
        ident='BR17-'+digest(spec)[:36]
        if not old:
            due=cmd['due']
            if datetime.datetime.strptime(due,'%Y-%m-%dT%H:%MZ').strftime('%Y-%m-%dT%H:%MZ')!=due:
                return dict(error='due')
            task=dict(issueId=ident,evidence=evidence,spec=spec,revision=0,state='open',owner='',due=due,
                      sku=sku,baseCount=len(baseline),need=minimum,received=0,history=[])
        else:
            task=old
            if cmd['issueId']!=ident or old['state']=='closed':
                return dict(error='closed')
            if kind=='claim':
                if task['state']!='open':
                    return dict(error='claimed')
                task.update(owner=actor,state='active')
            elif kind=='close':
                if not int(supervisor) or task['state']!='review' or task['received']<minimum:
                    return dict(error='confirmation')
                task.update(state='closed')
            elif actor!=task['owner'] or task['state']!='active':
                return dict(error='owner')
            elif kind=='handoff':
                name=cmd['to'].strip()
                if not name or name==actor or len(name)>60 or not name.isprintable():
                    return dict(error='owner')
                task['owner']=name
            elif kind=='receive':
                if not identifier(cmd['reference']) or not identifier(cmd['lotId']) or not integer(cmd['qty'],1,1000000):
                    return dict(error='receipt')
                # 不允许把已参与计算的库存或隔离批次再次登记为新到货。
                if any(lotkey(lot['id'])==lotkey(cmd['lotId']) for lot in data['lots']):
                    return dict(error='duplicate')
                if any(e.get('reference')==cmd['reference'] or lotkey(e.get('lotId',''))==lotkey(cmd['lotId']) for e in task['history']):
                    return dict(error='duplicate')
                if str(date(cmd['expires']))!=cmd['expires'] or cmd['expires']<=cutoff:
                    return dict(error='expiry')
                task['received']+=cmd['qty']
                if task['received']>=minimum:
                    task['state']='review'
        task['remaining']=max(0,minimum-task['received'])
        task['revision']+=1
        task['receiptId']=cmd['requestId']
        event={k:cmd[k] for k in ('qty','expires','lotId','reference','to') if k in cmd}
        event.update(kind=kind,actor=actor,at=now,remaining=task['remaining'],receiptId=cmd['requestId'])
        task['history'].append(event)
        return task
    try:
        return encode(check())
    except (KeyError, ValueError, TypeError, OverflowError, AttributeError):
        return encode(dict(error='invalid'))
}

/// 通过 SCO Data API 维护工单，回读校验归属和状态，避免触碰其他任务。
ClassMethod Sync(task As %DynamicObject, kind As %String, actor As %String) [ Private ]
{
    new %request,%response
    set %request=##class(%CSP.Request).%New(),%response=##class(%CSP.Response).%New()
    set id=task.issueId
    if kind="create" {
        set body={"status":"open","severity":2,"impactedObjectId":"LOC-WARE-001","impactedObjectType":"Location","triggerType":"API","triggerObjectId":"BasketRescueCoverage"}
        set body.uid=id,body.description="Basket Rescue rehearsal | "_task.sku_" +"_task.need_" | target "_task.spec.target_" | review by "_task.due
        set result=##class(SC.Core.API.Data.IssueApiImpl).CreateIssue(body)
        if +%response.Status>=400 { throw ##class(%Exception.General).%New("Create failed") }
    }
    set item=##class(SC.Core.API.Data.IssueApiImpl).GetIssueById(id,.code)
    if (code'=200)||(item.triggerObjectId'="BasketRescueCoverage")||(item.status'="open") { throw ##class(%Exception.General).%New("Issue changed") }
    if kind="close" {
        set body={"status":"closed","resolutionType":"manual"}
        set body.resolutionUser=actor,body.resolutionNote="Verified "_task.received_" units | "_task.receiptId
        set result=##class(SC.Core.API.Data.IssueApiImpl).UpdateIssue(id,body)
        set item=##class(SC.Core.API.Data.IssueApiImpl).GetIssueById(id,.code)
        if (code'=200)||(item.status'="closed")||(item.resolutionUser'=actor) { throw ##class(%Exception.General).%New("Close failed") }
    }
}

/// 串行复核版本与幂等键，同一事务保存工单、交班历史和首次响应。
ClassMethod Apply(cmd As %DynamicObject, actor As %String, supervisor As %Boolean = 0) As %DynamicObject
{
    set raw=cmd.%ToJSON(),ref=cmd.requestId
    if '$match(ref,"^[A-Za-z0-9_.:-]{1,80}$") { quit {"error":"request"} }
    set fingerprint=##class(BasketRescue.RescueDecision).Digest(actor_"|"_supervisor_"|"_raw)
    lock +^BasketRescueReview:10
    if '$test { quit {"error":"busy"} }
    set depth=$tlevel
    try {
        tstart
        if $data(^BasketRescueReview("request",ref)) {
            set result={"error":"duplicate"}
            if ^BasketRescueReview("request",ref)=fingerprint { set result=##class(%DynamicObject).%FromJSON(^BasketRescueReview("request",ref,"response")) }
        } else {
            set prior=""
            if cmd.kind'="create" {
                if $match(cmd.issueId,"^BR17-[a-f0-9]{36}$") { set prior=$get(^BasketRescueReview("task",cmd.issueId)) }
            }
            set manifest=##class(BasketRescue.Assets).DataFile("crunchco/sales-sources.json")
            set rawResult=..Evaluate(raw,prior,actor,+supervisor,$system.Util.DataDirectory(),manifest,$zdatetime($ztimestamp,3,1,3)_"Z")
            set result=##class(%DynamicObject).%FromJSON(rawResult)
            if result.error="" {
                set id=result.issueId
                if (cmd.kind="create")&&$data(^BasketRescueReview("task",id)) {
                    set result=##class(%DynamicObject).%FromJSON(^BasketRescueReview("task",id))
                } else {
                    do ..Sync(result,cmd.kind,actor)
                    set ^BasketRescueReview("task",id)=result.%ToJSON()
                }
                set ^BasketRescueReview("request",ref)=fingerprint,^BasketRescueReview("request",ref,"response")=result.%ToJSON()
            }
        }
        tcommit
    } catch e {
        if $tlevel>depth { trollback 1 }
        set result={"error":"native"}
    }
    lock -^BasketRescueReview
    quit result
}

/// 操作员交班时从演练库读取复核列表，匿名网关不提供该方法。
ClassMethod List() As %DynamicObject
{
    set out={"tasks":[]},id=""
    lock +^BasketRescueReview:10
    if '$test { quit {"error":"busy"} }
    for  { set id=$order(^BasketRescueReview("task",id)) quit:id=""  do out.tasks.%Push(##class(%DynamicObject).%FromJSON(^BasketRescueReview("task",id))) }
    lock -^BasketRescueReview
    quit out
}
}
