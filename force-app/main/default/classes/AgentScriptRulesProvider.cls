/**
 * Provides Agent Script rules/guide content for LLM prompts.
 * Content is loaded from the AgentScriptRules static resource.
 */
public with sharing class AgentScriptRulesProvider {

    private static String cachedRules;

    /**
     * Returns the Agent Script rules and syntax guide.
     * Returns empty string if the static resource is not found.
     */
    public static String getRules() {
        if (cachedRules != null) {
            return cachedRules;
        }
        try {
            List<StaticResource> resources = [
                SELECT Body FROM StaticResource
                WHERE Name = 'AgentScriptRules'
                WITH USER_MODE
                LIMIT 1
            ];
            if (resources.isEmpty()) {
                cachedRules = '';
                return '';
            }
            cachedRules = resources[0].Body.toString();
            return cachedRules;
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'AgentScriptRulesProvider: Could not load rules: ' + e.getMessage());
            cachedRules = '';
            return '';
        }
    }
}
