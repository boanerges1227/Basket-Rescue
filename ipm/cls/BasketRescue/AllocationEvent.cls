/// Immutable input and output for a single revision of a shared-stock scenario.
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
