Class BasketRescue.Import Extends %RegisteredObject
{

/// Validate the complete snapshot before writing it. Each component needs a unique SKU and valid quantities.
ClassMethod Validate(sample As %DynamicObject)
{
    for key = "orderId","basket","warehouse" {
        set value = sample.%Get(key)
        if (sample.%GetTypeOf(key)'="string")!(value="")!($length(value)>60) {
            throw ##class(%Exception.General).%New("Invalid "_key)
        }
    }
    do ..Quantity(sample,"basketsOrdered",1)
    if sample.%GetTypeOf("components")'="array" {
        throw ##class(%Exception.General).%New("Missing components")
    }
    if sample.components.%Size()=0 { throw ##class(%Exception.General).%New("Empty recipe") }
    set iterator = sample.components.%GetIterator()
    while iterator.%GetNext(.i,.item) {
        if sample.components.%GetTypeOf(i)'="object" { throw ##class(%Exception.General).%New("Invalid component") }
        set sku = item.sku
        if (item.%GetTypeOf("sku")'="string")!(sku="")!($length(sku)>60)!($data(seen(sku))) {
            throw ##class(%Exception.General).%New("Invalid or duplicate component SKU")
        }
        set seen(sku) = 1
        do ..Quantity(item,"perBasket",1)
        do ..Quantity(item,"available",0)
    }
}

/// Require whole units. Stock may be zero, while order quantity and units per basket must be positive.
ClassMethod Quantity(obj As %DynamicObject, key As %String, minimum As %Integer)
{
    set value = obj.%Get(key)
    if (obj.%GetTypeOf(key)'="number")!(value<minimum)!(value>999999)!(value\1'=value) {
        throw ##class(%Exception.General).%New("Invalid quantity: "_key)
    }
}

/// Commit the order, its line and the availability snapshot together. Accept identical replays and roll back conflicts.
ClassMethod Load(sample As %DynamicObject) As %Status
{
    set result = $$$OK, depth = $tlevel, locked = 0
    try {
        do ..Validate(sample)
        set key = sample.orderId
        lock +^BasketRescueImport(key):10
        if '$test { throw ##class(%Exception.General).%New("Order is busy: "_key) }
        set locked = 1
        tstart
        set order = ##class(SC.Data.SalesOrder).uidIndexOpen(key)
        if $isobject(order) {
            do ..VerifyReplay(sample,order)
        } else {
            set order = ##class(SC.Data.SalesOrder).%New()
            set order.uid = key, order.orderStatus = "Open", order.dataSource = "BasketRescue"
            set sc = order.%Save()
            $$$ThrowOnError(sc)
            set line = ##class(SC.Data.SalesOrderLine).%New()
            set line.uid = key_"-1", line.salesOrderId = key, line.lineNumber = 1
            set line.productId = sample.basket, line.quantity = sample.basketsOrdered, line.unitOfMeasure = "Each"
            set sc = line.%Save()
            $$$ThrowOnError(sc)
            set iterator = sample.components.%GetIterator()
            while iterator.%GetNext(.i,.item) {
                set row = ##class(BasketRescue.Component).%New()
                set row.OrderKey = key, row.SKU = item.sku, row.Warehouse = sample.warehouse
                set row.PerBasket = item.perBasket, row.Available = item.available
                set sc = row.%Save()
                $$$ThrowOnError(sc)
            }
        }
        tcommit
    } catch error {
        if $tlevel>depth { trollback 1 }
        set result = error.AsStatus()
    }
    if locked { lock -^BasketRescueImport(key) }
    quit result
}

/// Compare the incoming snapshot with the stored order so a late event cannot overwrite the original.
ClassMethod VerifyReplay(sample As %DynamicObject, order As SC.Data.SalesOrder)
{
    set key = sample.orderId
    set line = ##class(SC.Data.SalesOrderLine).uidIndexOpen(key_"-1")
    set conflict = (order.dataSource'="BasketRescue")!('$isobject(line))
    if 'conflict { set conflict = (line.productId'=sample.basket)!(line.quantity'=sample.basketsOrdered) }
    &sql(SELECT COUNT(*) INTO :count FROM BasketRescue.Component WHERE OrderKey=:key)
    if SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(SQLCODE,%msg) }
    if count'=sample.components.%Size() { set conflict = 1 }
    set iterator = sample.components.%GetIterator()
    while iterator.%GetNext(.i,.item) {
        set row = ##class(BasketRescue.Component).OrderSKUOpen(key,item.sku)
        if '$isobject(row) { set conflict = 1 quit }
        if (row.Warehouse'=sample.warehouse)!(row.PerBasket'=item.perBasket)!(row.Available'=item.available) {
            set conflict = 1 quit
        }
    }
    if conflict { throw ##class(%Exception.General).%New("Order ID already used with a different snapshot: "_key) }
}

/// Calculate shortages from the stored order line and component snapshots. Only a positive shortfall raises an issue.
ClassMethod Inspect(key As %String, current As %Boolean = 0) As %DynamicObject
{
    if current && ##class(BasketRescue.ShelfOrder).OrderIdxExists(key) { quit ##class(BasketRescue.ShelfOrder).Inspect(key) }
    set line = ##class(SC.Data.SalesOrderLine).uidIndexOpen(key_"-1")
    if '$isobject(line) { throw ##class(%Exception.General).%New("Missing basket line: "_key) }
    set report = {}, report.orderId = key, report.basketsOrdered = line.quantity, report.shortages = []
    set rows = ##class(%SQL.Statement).%ExecDirect(,"SELECT SKU, Warehouse, PerBasket, Available FROM BasketRescue.Component WHERE OrderKey=? ORDER BY SKU",key)
    if rows.%SQLCODE<0 { throw ##class(%Exception.SQL).CreateFromSQLCODE(rows.%SQLCODE,rows.%Message) }
    // Count only signed units assigned to this order; preserve the imported recipe and baseline.
    set received=0
    if current {
        set receipt=##class(BasketRescue.Reservation).OrderKeyIdxOpen(key,0)
        if $isobject(receipt) && (receipt.ReceivedUTC'="") {
            set plan=##class(BasketRescue.TransferPlan).%OpenId(receipt.PlanId,0)
            set received=receipt.Quantity, receivedSKU=plan.SKU, receivedAt=plan.Destination
        }
    }
    while rows.%Next() {
        set available=+rows.Available
        if received && (rows.SKU=receivedSKU) && (rows.Warehouse=receivedAt) { set available=available+received }
        set required = line.quantity * rows.PerBasket
        if required>available {
            set gap = {}, gap.sku = rows.SKU, gap.warehouse = rows.Warehouse
            set gap.required = required, gap.available = available, gap.missing = required - available
            do report.shortages.%Push(gap)
        }
    }
    quit report
}
}
