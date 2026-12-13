/// Validate replay inputs and produce an order-independent representation of JSON object fields.
Class BasketRescue.AllocationSchema Extends %RegisteredObject
{

/// Enforce the closed schema before comparing stock, persisting an event, or looking up a receipt.
ClassMethod Validate(spec As %DynamicObject, planner As %Boolean = 0)
{
    set fields="scenarioId,version,destination,source,event,route,stock,recipes,orders"
    if $isobject(spec) && spec.%IsDefined("network") { set fields=fields_",network" }
    if planner {
        for name="reservations","reservationMinutes","inboundAllocations" { if spec.%IsDefined(name) { set fields=fields_","_name } }
    }
    do ..Fields(spec,fields)
    for name="scenarioId","source","destination" { do ..Identifier(spec,name) }
    do ..Number(spec,"version",1)
    if spec.source=spec.destination { do ..Fail("Transfer warehouses must differ") }
    do ..Map(spec.stock,0)
    if '$isobject(spec.recipes) || ('spec.recipes.%IsA("%Library.DynamicObject")) { do ..Fail("Expected recipes object") }
    if (spec.recipes.%Size()<1)!(spec.recipes.%Size()>32) { do ..Fail("Expected 1 to 32 basket recipes") }
    set recipes=spec.recipes.%GetIterator()
    while recipes.%GetNext(.basket,.recipe) {
        do ..Key(basket),..Map(recipe,1)
        set parts=recipe.%GetIterator()
        while parts.%GetNext(.sku,.qty) { if 'spec.stock.%IsDefined(sku) { do ..Fail("Missing destination stock for "_sku) } }
    }
    set event=spec.event
    do ..Fields(event,"eventId,type,sku,quantity,expectedMinute,revisedMinute")
    do ..Identifier(event,"eventId"),..Identifier(event,"sku"),..Number(event,"quantity",'planner)
    if event.type'="supplier-delay" { do ..Fail("Expected supplier-delay event") }
    do ..Number(event,"expectedMinute"),..Number(event,"revisedMinute")
    if ('planner)&&(event.revisedMinute<=event.expectedMinute) { do ..Fail("Revised ETA must be later than expected ETA") }
    set route=spec.route
    do ..Fields(route,"sku,onHand,reserved,departureMinute,transitMinutes,fixedFreightCNY,unitFreightCNY")
    do ..Identifier(route,"sku")
    for name="onHand","reserved","departureMinute","transitMinutes","fixedFreightCNY","unitFreightCNY" { do ..Number(route,name) }
    if route.reserved>route.onHand { do ..Fail("Reserved quantity exceeds donor stock") }
    if 'spec.stock.%IsDefined(event.sku) || ('spec.stock.%IsDefined(route.sku)) { do ..Fail("Unknown supply component") }
    if spec.%IsDefined("network") { do ..Network(spec) }
    set orders=spec.orders
    if '$isobject(orders) || ('orders.%IsA("%Library.DynamicArray")) { do ..Fail("Expected order array") }
    if (orders.%Size()>64)||(('planner)&&(orders.%Size()=0)) { do ..Fail("Invalid number of orders") }
    set itr=orders.%GetIterator()
    while itr.%GetNext(.index,.order) {
        do ..Fields(order,"orderId,basketType,baskets,priority,carrierCutoffMinute,promisedMinute,assemblyMinutes,deliveryMinutes")
        do ..Identifier(order,"orderId"),..Identifier(order,"basketType")
        if $data(seen(order.orderId)) { do ..Fail("Duplicate order ID") }
        set seen(order.orderId)=order.basketType
        if 'spec.recipes.%IsDefined(order.basketType) { do ..Fail("Unknown basket recipe") }
        do ..Number(order,"baskets",1)
        for name="priority","carrierCutoffMinute","promisedMinute","assemblyMinutes","deliveryMinutes" { do ..Number(order,name) }
    }
    if planner { do ..Assignments(spec,.seen) }
}

/// Validate order-owned stock, arrival times and PO allocations against this batch's orders, recipes and remaining inbound units.
ClassMethod Assignments(spec As %DynamicObject, ByRef orders) [ Private ]
{
    for name="reservations","reservationMinutes","inboundAllocations" {
        if 'spec.%IsDefined(name) { continue }
        set values=spec.%Get(name),total=0
        if '$isobject(values) || ('values.%IsA("%Library.DynamicObject")) { do ..Fail("Expected assignments by order") }
        set iter=values.%GetIterator()
        while iter.%GetNext(.id,.value) {
            if '$data(orders(id)) { do ..Fail("Assignment to unknown order") }
            set recipe=spec.recipes.%Get(orders(id))
            if name="inboundAllocations" {
                do ..Number(values,id)
                if value&&('recipe.%IsDefined(spec.event.sku)) { do ..Fail("Inbound assignment outside recipe") }
                set total=total+value
            } else {
                if '$isobject(value) || ('value.%IsA("%Library.DynamicObject")) { do ..Fail("Expected assignments by SKU") }
                set parts=value.%GetIterator()
                while parts.%GetNext(.sku,.qty) {
                    if 'recipe.%IsDefined(sku) { do ..Fail("Reservation outside recipe") }
                    do ..Number(value,sku)
                    if name="reservationMinutes" {
                        if 'spec.%IsDefined("reservations") || ('spec.reservations.%IsDefined(id)) || ('spec.reservations.%Get(id).%IsDefined(sku)) { do ..Fail("Arrival without reservation") }
                    }
                }
            }
        }
        if total>spec.event.quantity { do ..Fail("Inbound assignments exceed remaining supply") }
    }
}

/// Validate donor balances and lane definitions. All routes from a donor share its stock.
ClassMethod Network(spec As %DynamicObject) [ Private ]
{
    set network=spec.network
    do ..Fields(network,"donors,routes")
    set donors=network.donors
    if '$isobject(donors) || ('donors.%IsA("%Library.DynamicObject")) { do ..Fail("Expected donor balances by warehouse") }
    if donors.%Size()>16 { do ..Fail("Expected at most 16 additional donors") }
    set iter=donors.%GetIterator()
    while iter.%GetNext(.source,.balances) {
        do ..Key(source),..Map(balances,0)
        if (source=spec.source)!(source=spec.destination) { do ..Fail("Duplicate or destination donor warehouse") }
        set parts=balances.%GetIterator()
        while parts.%GetNext(.sku,.qty) { if 'spec.stock.%IsDefined(sku) { do ..Fail("Unknown donor component") } }
    }
    set routes=network.routes
    if '$isobject(routes) || ('routes.%IsA("%Library.DynamicArray")) { do ..Fail("Expected route array") }
    if (routes.%Size()<1)!(routes.%Size()>32) { do ..Fail("Expected 1 to 32 additional routes") }
    set iter=routes.%GetIterator(),seen("BR-BASE")=1
    while iter.%GetNext(.index,.route) {
        do ..Fields(route,"routeId,source,departureMinute,transitMinutes,fixedFreightCNY,unitFreightCNY")
        do ..Identifier(route,"routeId"),..Identifier(route,"source")
        if $data(seen(route.routeId)) { do ..Fail("Duplicate route ID") }
        set seen(route.routeId)=1
        if (route.source'=spec.source)&&('donors.%IsDefined(route.source)) { do ..Fail("Unknown route source") }
        for name="departureMinute","transitMinutes","fixedFreightCNY","unitFreightCNY" { do ..Number(route,name) }
    }
}

/// Require each specified property exactly once and reject unknown input fields.
ClassMethod Fields(obj As %DynamicObject, names As %String) [ Private ]
{
    if '$isobject(obj) || ('obj.%IsA("%Library.DynamicObject")) { do ..Fail("Expected object with "_names) }
    if obj.%Size()'=$length(names,",") { do ..Fail("Unexpected or missing field; expected "_names) }
    for i=1:1:$length(names,",") {
        set key=$piece(names,",",i)
        if 'obj.%IsDefined(key) { do ..Fail("Missing "_key) }
    }
}

/// Validate numeric JSON values before coercion can turn nulls, strings, or booleans into quantities.
ClassMethod Number(obj As %DynamicObject, name As %String, minimum As %Integer = 0) [ Private ]
{
    if obj.%GetTypeOf(name)'="number" { do ..Fail("Expected integer for "_name) }
    set value=obj.%Get(name)
    if (value<minimum)!(value>1000000)!(value\1'=value) { do ..Fail("Out-of-range or fractional "_name) }
}

/// Verify ID types as well as their bounded ASCII representation.
ClassMethod Identifier(obj As %DynamicObject, name As %String) [ Private ]
{
    if obj.%GetTypeOf(name)'="string" { do ..Fail("Expected string for "_name) }
    do ..Key(obj.%Get(name))
}

/// Restrict IDs to unambiguous nonnumeric keys for index sorting and JSON canonicalization.
ClassMethod Key(id As %String) [ Private ]
{
    if '$match(id,"^[A-Za-z][A-Za-z0-9_-]{0,63}$") { do ..Fail("Invalid identifier") }
}

/// Check stock and recipe maps and bound the maximum size of any single replay.
ClassMethod Map(map As %DynamicObject, minimum As %Integer) [ Private ]
{
    if '$isobject(map) || ('map.%IsA("%Library.DynamicObject")) { do ..Fail("Expected component map") }
    if (map.%Size()<1)!(map.%Size()>32) { do ..Fail("Expected 1 to 32 components") }
    set itr=map.%GetIterator()
    while itr.%GetNext(.sku,.value) { do ..Key(sku),..Number(map,sku,minimum) }
}

/// Return a canonical JSON string after validation; numeric quantities have a single representation.
ClassMethod Canonical(obj As %DynamicAbstractObject) As %String
{
    set array=obj.%IsA("%Library.DynamicArray"),out=$select(array:"[",1:"{"),delimiter=""
    set iter=obj.%GetIterator()
    while iter.%GetNext(.key,.value) { set keys(key)=1 }
    set key=""
    for {
        set key=$order(keys(key)) quit:key=""
        set out=out_delimiter,delimiter=","
        if 'array { set out=out_""""_key_""":" }
        set value=obj.%Get(key),type=obj.%GetTypeOf(key)
        if $isobject(value) { set out=out_..Canonical(value) }
        elseif type="number" { set out=out_(+value) }
        else { set out=out_""""_value_"""" }
    }
    quit out_$select(array:"]",1:"}")
}

/// Signal a malformed scenario before any persistent state changes.
ClassMethod Fail(message As %String)
{
    throw ##class(%Exception.General).%New(message)
}
}
