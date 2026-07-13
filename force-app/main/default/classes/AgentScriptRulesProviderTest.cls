@IsTest
private class AgentScriptRulesProviderTest {

    @IsTest
    static void getRules_returnsString() {
        String rules = AgentScriptRulesProvider.getRules();
        System.assertNotEquals(null, rules, 'getRules should never return null');
        // May be empty if AgentScriptRules static resource not deployed
    }

    @IsTest
    static void getRules_cachesResult() {
        String first = AgentScriptRulesProvider.getRules();
        String second = AgentScriptRulesProvider.getRules();
        System.assertEquals(first, second, 'Cached result should match');
    }
}
