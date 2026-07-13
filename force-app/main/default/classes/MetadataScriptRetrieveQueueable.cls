/**
 * Async fallback: retrieves agent script via Metadata API when Tooling API returns empty.
 * Uses deferred polling (start retrieve, schedule poll 1 min later) because AiAuthoringBundle
 * retrieve can take minutes. Updates agent MetadataJSON__c, ScriptHash__c, and creates a script snapshot.
 */
public with sharing class MetadataScriptRetrieveQueueable implements Queueable, Database.AllowsCallouts {

    private final String botDeveloperName;
    private final Id agentId;

    public MetadataScriptRetrieveQueueable(String botDeveloperName, Id agentId) {
        this.botDeveloperName = botDeveloperName;
        this.agentId = agentId;
    }

    public void execute(QueueableContext context) {
        if (String.isBlank(botDeveloperName) || agentId == null) {
            return;
        }
        Boolean scheduled = MetadataScriptRetrieverService.startRetrieveAndScheduleDeferredPoll(botDeveloperName, agentId);
        if (!scheduled) {
            System.debug(LoggingLevel.WARN, 'MetadataScriptRetrieveQueueable: could not start retrieve for ' + botDeveloperName);
        }
    }

    public static void updateAgentWithScript(Id agentId, String scriptContent) {
        List<AFTC_Agent__c> agents = [
            SELECT Id, MetadataJSON__c, ApiName__c
            FROM AFTC_Agent__c
            WHERE Id = :agentId
            WITH USER_MODE
            LIMIT 1
        ];
        if (agents.isEmpty()) {
            return;
        }
        AFTC_Agent__c agent = agents[0];
        Map<String, Object> meta = (Map<String, Object>) JSON.deserializeUntyped(
            String.isNotBlank(agent.MetadataJSON__c) ? agent.MetadataJSON__c : '{}'
        );

        String formatted = String.isNotBlank(scriptContent)
            ? AgentScriptFormatter.format(scriptContent) : scriptContent;

        meta.put('scriptContent', formatted);
        meta.put('agentType', 'Script');

        List<Object> topicRecords = AgentParserService.parseTopicsFromAgentScript(formatted);
        List<Object> actionRecords = AgentParserService.parseActionsFromAgentScript(formatted);
        meta.put('topics', topicRecords);
        meta.put('actions', actionRecords);
        meta.put('functions', actionRecords);

        agent.MetadataJSON__c = JSON.serialize(meta);
        agent.ScriptHash__c = AgentParserService.generateHash(formatted);
        agent.TopicCount__c = topicRecords.size();
        agent.ActionCount__c = actionRecords.size();
        agent.LastSyncedAt__c = Datetime.now();
        Database.update(agent, AccessLevel.USER_MODE);

        AgentParserService.createScriptSnapshot(agentId, formatted, 'Metadata_API_Sync');
    }
}
