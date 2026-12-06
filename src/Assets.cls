/// Locate demo inputs in both source-mounted Docker and installed IPM environments.
Class BasketRescue.Assets Extends %RegisteredObject
{

/// Resolve a repository-owned fixture relative to the data directory.
ClassMethod DataFile(name As %String) As %String
{
    set mounted="/basket/data/"_name
    if ##class(%File).Exists(mounted) { quit mounted }
    quit $system.Util.DataDirectory()_"basket-rescue-data/"_name
}
}
