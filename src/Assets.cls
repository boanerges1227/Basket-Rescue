/// Locate demo inputs in both source-mounted Docker and installed IPM environments.
Class BasketRescue.Assets Extends %RegisteredObject
{

/// Resolve a repository-owned fixture relative to the data directory.
/// 优先读取开发容器挂载的样例；找不到时，从 IRIS 持久目录读取 IPM 安装的同名文件。
ClassMethod DataFile(name As %String) As %String
{
    set mounted="/basket/data/"_name
    if ##class(%File).Exists(mounted) { quit mounted }
    quit $system.Util.DataDirectory()_"basket-rescue-data/"_name
}
}
