/// 验证接口文档从路由生成，并随路由变化更新，供社区创意实现验收使用。
Class BasketRescue.ApiDocsTest Extends %RegisteredObject
{

/// 对照已安装的路由，并使用独立路由样本验证新增、删除和路径参数映射。
ClassMethod Run()
{
    set map=##class(%Dictionary.XDataDefinition).%OpenId("BasketRescue.Workspace||UrlMap")
    set current=##class(%DynamicObject).%FromJSON(##class(BasketRescue.ApiDocs).Describe(map.Data.Read(32000)))
    if 'current.paths.%IsDefined("/suppliers") { throw ##class(%Exception.General).%New("Installed supplier route missing") }
    if 'current.paths.%IsDefined("/lots/next") { throw ##class(%Exception.General).%New("Installed lot route missing") }
    // 未在提示表中预先定义的新路由也应自动出现，写入操作不应进入只读文档。
    set xml="<Routes><Route Url=""/review/:id"" Method=""GET"" Call=""ReviewNewRoute""/><Route Url=""/save"" Method=""POST"" Call=""Save""/></Routes>"
    set generated=##class(%DynamicObject).%FromJSON(##class(BasketRescue.ApiDocs).Describe(xml))
    if generated.paths.%Size()'=1 { throw ##class(%Exception.General).%New("Write route included or read route omitted") }
    set operation=generated.paths.%Get("/review/{id}").get
    if operation.operationId'="ReviewNewRoute" { throw ##class(%Exception.General).%New("New handler not discovered") }
    set parameter=operation.parameters.%Get(0)
    if (parameter.name'="id")||(parameter.in'="path")||('parameter.required) { throw ##class(%Exception.General).%New("Path parameter mapping failed") }
    // 删除输入路由后应立即消失，不能依赖上一次生成的静态文档。
    set removed=##class(%DynamicObject).%FromJSON(##class(BasketRescue.ApiDocs).Describe("<Routes/>"))
    if removed.paths.%Size() { throw ##class(%Exception.General).%New("Removed route retained") }
    write !,"BR_API_DOCS_OK",!
}
}
