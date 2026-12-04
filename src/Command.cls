/// 指挥台按订单聚合活动 Issue 与过账凭据，缺料关闭后仍可追踪同一订单。
Class BasketRescue.Command Extends %RegisteredObject
{

/// 只载入队列的索引字段，完整配方和备选线路在选中订单后读取。
ClassMethod Project(key As %String, offset As %Integer = 0, filter As %String = "all") As %DynamicObject
{
    set exceptions=0,onTime=0,total=0
    set rs=##class(%SQL.Statement).%ExecDirect(,"SELECT DISTINCT impactedObjectId AS OrderKey FROM BasketRescue.OpenShortages")
    while rs.%Next() { set keys(rs.OrderKey)="Open shortage",open(rs.OrderKey)=1 }
    if rs.%SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE,rs.%Message) }
    set rs=##class(%SQL.Statement).%ExecDirect(,"SELECT OrderKey,ID,DispatchedUTC,AssembledUTC,ReceivedUTC,ShippedUTC FROM BasketRescue.Reservation")
    while rs.%Next() {
        set order=rs.OrderKey,receipt(order)=rs.ID
        set keys(order)=$select(rs.DispatchedUTC'="":"Awaiting customer",rs.AssembledUTC'="":"Assembled",rs.ReceivedUTC'="":"Received",rs.ShippedUTC'="":"Shipped",1:"Reserved")
    }
    if rs.%SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE,rs.%Message) }
    set config=##class(BasketRescue.Transfer).Config(),order="",count=0
    for {
        set order=$order(keys(order)) quit:order=""
        set isOpen=$data(open(order))>0,owner=##class(BasketRescue.Lifecycle).Owner(order)
        set stage=##class(BasketRescue.Lifecycle).QueueStage(order)
        // 认领和交接可能早于过账。客户处置以外的阶段必须随原生调拨、装配、发运推进。
        if stage="" { set stage=keys(order) }
        set total=total+1,exceptions=exceptions+(stage="Exception"),onTime=onTime+##class(BasketRescue.Lifecycle).CustomerOnTime(order)
        if (filter="open")&&('isOpen) { continue }
        if (filter="unassigned")&&(owner'="") { continue }
        if (filter="exceptions")&&(stage'="Exception") { continue }
        set row={},row.orderId=order,row.owner=owner,row.stage=stage,row.receiptId=$get(receipt(order))
        set row.openShortage=isOpen,row.clock="",deadline=999999
        do row.%Set("latestDepartureMinutes","","null")
        // 只比较相对各自场景时钟的行动余量，决策使用配送承诺与承运截单中较早的界限。
        if (order=config.orderId)||config.orderRoutes.%IsDefined(order) {
            set spec=##class(BasketRescue.Transfer).ForOrder(order,.inv),row.clock=spec.clock
            if isOpen {
                set it=spec.scenarios.%GetIterator()
                while it.%GetNext(.i,.route) {
                    if route.id'="on-time" { continue }
                    set latest=$select(spec.carrierCutoffMinutes<(spec.deliveryDueMinutes-spec.lastMileMinutes):spec.carrierCutoffMinutes,1:spec.deliveryDueMinutes-spec.lastMileMinutes)
                    set deadline=latest-spec.assemblyMinutes-route.transitMinutes,row.latestDepartureMinutes=deadline
                }
            }
        }
        set rank=$select(stage="Exception":0,isOpen:1,(stage="Delivered")||(stage="Closed with write-off"):3,1:2)
        set sorted(rank,deadline,"D"_row.clock,order)=row,count=count+1
    }
    // 过滤和排序后分页，单据深链接保持独立，可打开当前页以外的历史凭据。
    set queue=[],index=0,first=""
    for rank=0:1:3 {
        set deadline=""
        for {
            set deadline=$order(sorted(rank,deadline)) quit:(deadline="")||(queue.%Size()=25)
            set day=""
            for {
                set day=$order(sorted(rank,deadline,day)) quit:(day="")||(queue.%Size()=25)
                set order=""
                for {
                    set order=$order(sorted(rank,deadline,day,order)) quit:(order="")||(queue.%Size()=25)
                    set index=index+1
                    if index<=offset { continue }
                    set row=sorted(rank,deadline,day,order),state=##class(BasketRescue.Import).Inspect(order,1)
                    set row.basketsOrdered=state.basketsOrdered,row.shortages=state.shortages
                    do queue.%Push(row)
                    if first="" { set first=order }
                }
            }
        }
    }
    set selected=first
    if key'="" { set selected=$select($data(keys(key)):key,1:"") }
    set data=##class(BasketRescue.Workspace).Snapshot("orders",selected)
    set data.queue=queue,data.selectedOrder=selected,data.queueFilter=filter,data.queueTotal=count
    set data.totalOrders=total,data.exceptionOrders=exceptions,data.customerOnTime=onTime
    if offset+25<count { set data.queueAfter=offset+25 }
    if offset>0 { set data.queueBefore=$select(offset>25:offset-25,1:0) }
    if selected'="" {
        set spec=##class(BasketRescue.Transfer).ForOrder(selected,.inv)
        if $isobject(spec) {
            set data.clock=spec.clock,data.assemblyMinutes=spec.assemblyMinutes,data.cutoff=spec.carrierCutoffMinutes
            set data.component=spec.component,data.fromWarehouse=spec.fromWarehouse,data.toWarehouse=spec.toWarehouse
            set data.deliveryDueMinutes=spec.deliveryDueMinutes,data.lastMileMinutes=spec.lastMileMinutes
            set data.supplierArrival=spec.supplierArrivalMinutes,data.supplierQuantity=spec.supplierQuantity
        }
    }
    quit data
}
}
