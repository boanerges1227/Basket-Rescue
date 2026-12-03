/// Validate replay inputs and produce an order-independent representation of JSON object fields.
Class BasketRescue.AllocationSchema Extends %RegisteredObject
{

/// Enforce the closed schema before comparing stock, persisting an event, or looking up a receipt.
/// 在试算和保存前核对场景结构、订单与配方引用、调拨库存和延迟时间，拒绝不一致的输入。
ClassMethod Validate(spec As %DynamicObject)
{
    set fields="scenarioId,version,destination,source,event,route,stock,recipes,orders"
    if $isobject(spec) && spec.%IsDefined("network") { set fields=fields_",network" }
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
    do ..Identifier(event,"eventId"),..Identifier(event,"sku"),..Number(event,"quantity",1)
    if event.type'="supplier-delay" { do ..Fail("Expected supplier-delay event") }
    do ..Number(event,"expectedMinute"),..Number(event,"revisedMinute")
    if event.revisedMinute<=event.expectedMinute { do ..Fail("Revised ETA must be later than expected ETA") }
    set route=spec.route
    do ..Fields(route,"sku,onHand,reserved,departureMinute,transitMinutes,fixedFreightCNY,unitFreightCNY")
    do ..Identifier(route,"sku")
    for name="onHand","reserved","departureMinute","transitMinutes","fixedFreightCNY","unitFreightCNY" { do ..Number(route,name) }
    if route.reserved>route.onHand { do ..Fail("Reserved quantity exceeds donor stock") }
    if 'spec.stock.%IsDefined(event.sku) || ('spec.stock.%IsDefined(route.sku)) { do ..Fail("Unknown supply component") }
    if spec.%IsDefined("network") { do ..Network(spec) }
    set orders=spec.orders
    if '$isobject(orders) || ('orders.%IsA("%Library.DynamicArray")) { do ..Fail("Expected order array") }
    if (orders.%Size()<1)!(orders.%Size()>64) { do ..Fail("Expected 1 to 64 orders") }
    set itr=orders.%GetIterator()
    while itr.%GetNext(.index,.order) {
        do ..Fields(order,"orderId,basketType,baskets,priority,carrierCutoffMinute,promisedMinute,assemblyMinutes,deliveryMinutes")
        do ..Identifier(order,"orderId"),..Identifier(order,"basketType")
        if $data(seen(order.orderId)) { do ..Fail("Duplicate order ID") }
        set seen(order.orderId)=1
        if 'spec.recipes.%IsDefined(order.basketType) { do ..Fail("Unknown basket recipe") }
        do ..Number(order,"baskets",1)
        for name="priority","carrierCutoffMinute","promisedMinute","assemblyMinutes","deliveryMinutes" { do ..Number(order,name) }
    }
}

/// 验证每个供货仓独立的可调库存和各条线路。多条线路引用同一仓时共用该仓余额。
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
/// 核对 JSON 对象包含所有必填字段，并拒绝预期字段集合以外的属性。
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
/// 先检查 JSON 类型，再验证字段是指定范围内的整数，避免把字符串、布尔值或空值当作数量。
ClassMethod Number(obj As %DynamicObject, name As %String, minimum As %Integer = 0) [ Private ]
{
    if obj.%GetTypeOf(name)'="number" { do ..Fail("Expected integer for "_name) }
    set value=obj.%Get(name)
    if (value<minimum)!(value>1000000)!(value\1'=value) { do ..Fail("Out-of-range or fractional "_name) }
}

/// Verify ID types as well as their bounded ASCII representation.
/// 要求标识符为字符串，并复用索引键检查来验证长度和字符。
ClassMethod Identifier(obj As %DynamicObject, name As %String) [ Private ]
{
    if obj.%GetTypeOf(name)'="string" { do ..Fail("Expected string for "_name) }
    do ..Key(obj.%Get(name))
}

/// Restrict IDs to unambiguous nonnumeric keys for index sorting and JSON canonicalization.
/// 要求键以英文字母开头、最长 64 个字符，确保索引排序与重放比较稳定。
ClassMethod Key(id As %String) [ Private ]
{
    if '$match(id,"^[A-Za-z][A-Za-z0-9_-]{0,63}$") { do ..Fail("Invalid identifier") }
}

/// Check stock and recipe maps and bound the maximum size of any single replay.
/// 检查库存或配方中的每个组件编号及数量，并将单次输入限制为 1 至 32 个组件。
ClassMethod Map(map As %DynamicObject, minimum As %Integer) [ Private ]
{
    if '$isobject(map) || ('map.%IsA("%Library.DynamicObject")) { do ..Fail("Expected component map") }
    if (map.%Size()<1)!(map.%Size()>32) { do ..Fail("Expected 1 to 32 components") }
    set itr=map.%GetIterator()
    while itr.%GetNext(.sku,.value) { do ..Key(sku),..Number(map,sku,minimum) }
}

/// Return a canonical JSON string after validation; numeric quantities have a single representation.
/// 递归按键排序并统一数值表示，使字段顺序不同但内容相同的输入能匹配同一回执。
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
/// 抛出场景验证异常，阻止无效输入写入事件记录。
ClassMethod Fail(message As %String)
{
    throw ##class(%Exception.General).%New(message)
}
}
