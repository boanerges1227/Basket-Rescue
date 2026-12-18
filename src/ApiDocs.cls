/// Build the API reference from the installed dispatch class. 从已安装的路由生成接口说明。
Class BasketRescue.ApiDocs Extends %RegisteredObject
{

/// Read the current URL map on each request. 每次读取当前路由，不缓存旧的类定义。
ClassMethod Serve(dispatch As %String) As %Status
{
    set %response.ContentType="application/json",%response.NoCharSetConvert=1
    do %response.SetHeader("Cache-Control","no-store")
    try {
        set map=##class(%Dictionary.XDataDefinition).%OpenId(dispatch_"||UrlMap")
        set xml=map.Data.Read(32000)
        if 'map.Data.AtEnd { throw ##class(%Exception.General).%New("Route map exceeds limit") }
        write ..Describe(xml)
    } catch problem {
        set %response.Status="503 Service Unavailable"
        write "{""error"":""Route metadata unavailable""}"
    }
    quit $$$OK
}

/// Translate IRIS routes into OpenAPI operations. 路径参数来自路由，查询参数示例来自下面按处理方法维护的提示表。
ClassMethod Describe(xml As %String) As %String [ Language = python ]
{
    import json
    import re
    from xml.etree import ElementTree as ET

    # Key by handler, never by URL. 按处理方法补充业务示例，新增 GET 路由自动可见。
    hints = {
        'InboundSnapshot': ('Check unconfirmed shipments', '核对未签收发运行', {}),
        'SalesSnapshot': ('Reconcile sales shipments', '核对销售发运', {}),
        'NextLot': ('Find the next eligible lot', '查询最早可用批次', {'item':'PART004', 'asOf':'2026-12-11'}),
        'Suppliers': ('Check overdue purchases', '核对逾期采购', {'supplier':'SUP-0003', 'order':''}),
        'RescuePreview': ('Compare rescue plans', '试算多单救援', {'budget':'20','pinned':'','benchmark':''}),
        'Data': ('Inspect the warehouse', '检查仓库状态', {'view':'warehouse','key':'','filter':'','after':''}),
        'Lifecycle': ('Trace one order', '追踪订单', {'order':'BR-LOT-001'}),
        'ForecastData': ('Review purchase risk', '复核采购风险', {}),
        'Allocation': ('Review shared stock', '检查共享库存', {}),
        'RescueRead': ('Read a saved decision', '读取已保存的决策', {}),
        'RescueCheck': ('Check a saved decision', '复核已保存的决策', {'order':'BR14-A'})
    }
    paths = {}
    for route in ET.fromstring(xml).iter('Route'):
        url, handler = route.get('Url'), route.get('Call')
        if route.get('Method') != 'GET' or url in ('/', '/docs', '/openapi.json') or url.endswith(('.js','.css')):
            continue
        path = re.sub(r':(\w+)', r'{\1}', url)
        summary, zh, examples = hints.get(handler, (handler, handler, {}))
        params = [{'name':name, 'in':'path', 'required':True, 'schema':{'type':'string'}}
                  for name in re.findall(r'{(\w+)}', path)]
        for name, example in examples.items():
            param = {'name':name, 'in':'query', 'required':(handler,name) in (('NextLot','item'),('Lifecycle','order')),
                     'schema':{'type':'string'}}
            if example:
                param['example'] = example
            params.append(param)
        paths[path] = {'get':{'operationId':handler,'summary':summary,'x-zh':zh,'parameters':params,
            'responses':{'200':{'description':'SCO projection','content':{'application/json':{'schema':{'type':'object'}}}},
                         'default':{'description':'Invalid input or unavailable projection'}}}}
    return json.dumps({'openapi':'3.0.3','info':{'title':'Basket Rescue','version':'1.0'},
                       'servers':[{'url':'./'}],'paths':paths},separators=(',',':'))
}
}
