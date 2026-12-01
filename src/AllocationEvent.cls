/// Immutable input and output for a single revision of a shared-stock scenario.
/// 每个场景版本保存规范化输入和试算结果，事件编号与场景版本各自唯一。
Class BasketRescue.AllocationEvent Extends %Persistent
{
Property EventKey As %String(MAXLEN = 64, COLLATION = "EXACT") [ Required ];
Property ScenarioKey As %String(MAXLEN = 64, COLLATION = "EXACT") [ Required ];
Property Revision As %Integer [ Required ];
Property InputJSON As %Stream.GlobalCharacter;
Property ResultJSON As %Stream.GlobalCharacter;
Index EventIdx On EventKey [ Unique ];
Index VersionIdx On (ScenarioKey, Revision) [ Unique ];
}
