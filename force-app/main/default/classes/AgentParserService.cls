public with sharing class AgentParserService {

    private static final String TOOLING_API_BASE = '/services/data/v66.0/tooling/query/?q=';

    public static AFTC_Agent__c parseAgent(String botDeveloperName) {
        Map<String, Object> agentMetadata = new Map<String, Object>();

        List<BotDefinition> botList = [
            SELECT Id, DeveloperName, MasterLabel, Description
            FROM BotDefinition
            WHERE DeveloperName = :botDeveloperName
            LIMIT 1
        ];
        if (botList.isEmpty()) {
            throw new AftcException('Bot not found: ' + botDeveloperName);
        }
        BotDefinition botDefRecord = botList[0];
        String canonicalApiName = botDefRecord.DeveloperName;
        Map<String, Object> botDef = new Map<String, Object>{
            'Id' => botDefRecord.Id,
            'DeveloperName' => botDefRecord.DeveloperName,
            'MasterLabel' => botDefRecord.MasterLabel,
            'Description' => botDefRecord.Description
        };
        agentMetadata.put('bot', botDef);

        List<BotVersion> versionList = [
            SELECT Id, DeveloperName, BotDefinitionId
            FROM BotVersion
            WHERE BotDefinition.DeveloperName = :botDeveloperName
        ];
        List<Object> botVersions = new List<Object>();
        for (BotVersion v : versionList) {
            botVersions.add(new Map<String, Object>{
                'Id' => v.Id,
                'DeveloperName' => v.DeveloperName,
                'BotDefinitionId' => v.BotDefinitionId
            });
        }
        agentMetadata.put('botVersions', botVersions);

        String scriptContent = retrieveAgentScript(canonicalApiName);
        if (String.isNotBlank(scriptContent)) {
            scriptContent = AgentScriptFormatter.format(scriptContent);
        }
        Boolean isScriptAgent = String.isNotBlank(scriptContent);
        agentMetadata.put('scriptContent', scriptContent);
        agentMetadata.put('agentType', isScriptAgent ? 'Script' : 'Standard');

        List<Object> topicRecords;
        List<Object> actionRecords;

        if (isScriptAgent) {
            topicRecords = parseTopicsFromAgentScript(scriptContent);
            actionRecords = parseActionsFromAgentScript(scriptContent);
        } else {
            String botDefinitionId = botDefRecord.Id != null ? String.valueOf(botDefRecord.Id) : null;
            List<String> botVersionIds = new List<String>();
            for (BotVersion v : versionList) {
                if (v.Id != null) botVersionIds.add(String.valueOf(v.Id));
            }
            topicRecords = queryTopicsViaToolingApi(canonicalApiName, botDefinitionId, botVersionIds);
            actionRecords = queryActionsViaToolingApi(canonicalApiName, topicRecords, botDefinitionId, botVersionIds);
        }

        agentMetadata.put('topics', topicRecords);
        agentMetadata.put('actions', actionRecords);
        agentMetadata.put('functions', actionRecords);

        AFTC_Agent__c agent = new AFTC_Agent__c();
        agent.Name = (String) botDef.get('MasterLabel');
        agent.ApiName__c = (String) botDef.get('DeveloperName');
        agent.MetadataJSON__c = JSON.serialize(agentMetadata);
        agent.TopicCount__c = topicRecords.size();
        agent.ActionCount__c = actionRecords.size();
        agent.GuardrailCount__c = countGuardrails(agentMetadata);
        agent.ScriptHash__c = generateHash(scriptContent);
        agent.LastSyncedAt__c = Datetime.now();
        agent.SupportedTestModes__c = computeSupportedTestModes(canonicalApiName);

        // Resolve the bot running user for permission analysis
        String botUsername = PermissionAnalysisService.resolveBotUserFromToolingApi(canonicalApiName);
        if (String.isNotBlank(botUsername)) {
            agent.AgentUser__c = botUsername;
        }

        Database.upsert(
            agent,
            AFTC_Agent__c.ApiName__c,
            AccessLevel.USER_MODE
        );

        // Only create Sync snapshot when we have script content. When empty, Metadata API path
        // will create Metadata_API_Sync snapshot on success, avoid creating an empty snapshot.
        if (String.isNotBlank(scriptContent)) {
            createScriptSnapshot(agent.Id, scriptContent, 'Sync');
        }

        // When Tooling API can't retrieve the script, fall back to Metadata API.
        // Both old and new agents have GenAiPlannerBundle records, so we can't use that
        // as a discriminator. For old agents the retrieve returns "entity not found" harmlessly.
        if (String.isBlank(scriptContent)) {
            System.enqueueJob(new MetadataScriptRetrieveQueueable(canonicalApiName, agent.Id));
        }

        return agent;
    }

    /**
     * Computes supported test modes based on agent type and configuration.
     * - Invocable: when BotDefinition exists (ASA agent)
     * - MessagingSession: when agent can be deployed on messaging channel (ASA)
     * - TestingAPI: when AiEvaluationDefinition exists for this agent
     */
    private static String computeSupportedTestModes(String botDeveloperName) {
        List<String> modes = new List<String>();
        // BotDefinition exists (we're in parseAgent) = ASA = Invocable + MessagingSession supported
        modes.add('Invocable');
        modes.add('MessagingSession');
        // Check for AiEvaluationDefinition via Tooling API
        try {
            String safeName = String.escapeSingleQuotes(botDeveloperName);
            List<Object> evalDefs = queryToolingApiRecords(
                'SELECT Id FROM AiEvaluationDefinition WHERE subjectName = \'' + safeName + '\' LIMIT 1'
            );
            if (evalDefs != null && !evalDefs.isEmpty()) {
                modes.add('TestingAPI');
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Could not check AiEvaluationDefinition: ' + e.getMessage());
        }
        return String.join(modes, ';');
    }

    // ── Tooling API helpers ──

    private static String getApiSessionId() {
        String sessionId;
        try {
            sessionId = Page.AftcSessionId.getContent().toString().trim();
        } catch (Exception e) {
            sessionId = UserInfo.getSessionId();
        }
        return sessionId;
    }

    private static List<Object> queryToolingApiRecords(String query) {
        try {
            Map<String, Object> result = queryToolingApi(query);
            return result.get('records') != null
                ? (List<Object>) result.get('records') : new List<Object>();
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Tooling API query failed: ' + e.getMessage());
            return new List<Object>();
        }
    }

    private static Map<String, Object> queryToolingApi(String query) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(URL.getOrgDomainUrl().toExternalForm()
            + TOOLING_API_BASE + EncodingUtil.urlEncode(query, 'UTF-8'));
        req.setMethod('GET');
        req.setHeader('Authorization', 'Bearer ' + getApiSessionId());
        req.setHeader('Content-Type', 'application/json');

        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() != 200) {
            throw new AftcException('Tooling API error: ' + res.getStatusCode() + ' ' + res.getBody());
        }
        return (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
    }

    // ── Agent Script retrieval (script-based agents) ──
    // AiAuthoringBundle is a Metadata API type. Tooling API SOQL returns INVALID_TYPE in v65.
    // Bumped to v66.0 in case Tooling API support was added in later API versions.
    // If still failing: use Metadata API retrieve (async, returns ZIP) + decompress; or
    // add manual script import in the UI when Tooling API is unavailable.

    private static String retrieveAgentScript(String botDeveloperName) {
        String safeName = String.escapeSingleQuotes(botDeveloperName);
        String[] objectNames = new String[]{ 'AiAuthoringBundle', 'AiAuthoringBundleDefVer' };
        for (String objName : objectNames) {
            try {
                String query = 'SELECT Id, DeveloperName, Source FROM ' + objName
                    + ' WHERE DeveloperName LIKE \'%' + safeName + '%\'';
                Map<String, Object> result = queryToolingApi(query);
                List<Object> records = (List<Object>) result.get('records');
                if (records != null && !records.isEmpty()) {
                    Map<String, Object> bundle = (Map<String, Object>) records[0];
                    String src = bundle.get('Source') != null ? String.valueOf(bundle.get('Source')) : '';
                    if (String.isNotBlank(src)) return src;
                }
            } catch (Exception e) {
                System.debug(LoggingLevel.WARN, 'Could not retrieve script via ' + objName + ': ' + e.getMessage());
            }
        }
        return '';
    }

    // ── Old agents: topics via Tooling API (GenAiPlanner → GenAiPlugin) ──
    // GenAiPlugin is metadata-only, not Tooling API. GenAiPluginDefinition exists in Tooling API
    // but relationship fields (GenAiPlannerDefinitionId, GenAiPlannerBundleId) may not be exposed.
    // Fallback: query GenAiPluginDefinition by DeveloperName pattern.
    // Einstein Copilot (Copilot_for_Salesforce) may use different DeveloperName in planner (e.g. Einstein_Copilot).

    private static List<String> getPlannerNamePatternsToTry(String botDeveloperName) {
        List<String> patterns = new List<String>{ botDeveloperName };
        if ('Copilot_for_Salesforce' == botDeveloperName) {
            patterns.add('Einstein_Copilot');
            patterns.add('EinsteinCopilot');
            patterns.add('Copilot');
        }
        return patterns;
    }

    private static List<Object> queryTopicsViaToolingApi(String botDeveloperName, String botDefinitionId, List<String> botVersionIds) {
        String[] plannerObjects = new String[]{ 'GenAiPlannerBundle', 'GenAiPlannerDefinition' };
        // GenAiPlugins is invalid - Tooling API returns 400 "Didn't understand relationship 'GenAiPlugins'".
        // Only GenAiPluginDefinitions is valid for child topics.
        String[] childRelationships = new String[]{ 'GenAiPluginDefinitions' };
        List<String> namePatterns = getPlannerNamePatternsToTry(botDeveloperName);

        // Einstein Copilot: try BotVersionId first (planner may link via BotVersionId)
        if (botVersionIds != null && !botVersionIds.isEmpty()) {
            for (String botVersionId : botVersionIds) {
                if (String.isBlank(botVersionId)) continue;
                String safeVersionId = String.escapeSingleQuotes(botVersionId);
                for (String plannerObj : plannerObjects) {
                    for (String childRel : childRelationships) {
                        List<Object> topicRecords = queryTopicsViaSubqueryByBotVersionId(plannerObj, childRel, safeVersionId);
                        if (!topicRecords.isEmpty()) return topicRecords;
                    }
                    List<Object> plannerRecords = queryToolingApiRecords(
                        'SELECT Id FROM ' + plannerObj + ' WHERE BotVersionId = \'' + safeVersionId + '\'');
                    if (plannerRecords.isEmpty()) {
                        plannerRecords = queryToolingApiRecords(
                            'SELECT Id FROM ' + plannerObj + ' WHERE BotVersionId__c = \'' + safeVersionId + '\'');
                    }
                    if (!plannerRecords.isEmpty()) {
                        String plannerId = (String) ((Map<String, Object>) plannerRecords[0]).get('Id');
                        if (String.isNotBlank(plannerId)) {
                            List<Object> topicRecords = queryGenAiPluginsForPlanner(plannerId);
                            if (!topicRecords.isEmpty()) return topicRecords;
                        }
                    }
                }
            }
        }

        for (String namePattern : namePatterns) {
            String safeName = String.escapeSingleQuotes(namePattern);
            for (String plannerObj : plannerObjects) {
                for (String childRel : childRelationships) {
                    List<Object> topicRecords = queryTopicsViaSubquery(plannerObj, childRel, safeName);
                    if (!topicRecords.isEmpty()) return topicRecords;
                }
                List<Object> plannerRecords = queryToolingApiRecords(
                    'SELECT Id FROM ' + plannerObj + ' WHERE DeveloperName LIKE \'%' + safeName + '%\'');
                if (!plannerRecords.isEmpty()) {
                    String plannerId = (String) ((Map<String, Object>) plannerRecords[0]).get('Id');
                    if (String.isNotBlank(plannerId)) {
                        List<Object> topicRecords = queryGenAiPluginsForPlanner(plannerId);
                        if (!topicRecords.isEmpty()) return topicRecords;
                    }
                }
            }
        }

        // BotId fallback: GenAiPlannerBundle/GenAiPlannerDefinition may link via BotId
        if (String.isNotBlank(botDefinitionId)) {
            String safeBotId = String.escapeSingleQuotes(botDefinitionId);
            for (String plannerObj : plannerObjects) {
                for (String childRel : childRelationships) {
                    List<Object> topicRecords = queryTopicsViaSubqueryByBotId(plannerObj, childRel, safeBotId);
                    if (!topicRecords.isEmpty()) return topicRecords;
                }
                List<Object> plannerRecords = queryToolingApiRecords(
                    'SELECT Id FROM ' + plannerObj + ' WHERE BotId = \'' + safeBotId + '\'');
                if (plannerRecords.isEmpty()) {
                    plannerRecords = queryToolingApiRecords(
                        'SELECT Id FROM ' + plannerObj + ' WHERE BotDefinitionId = \'' + safeBotId + '\'');
                }
                if (!plannerRecords.isEmpty()) {
                    String plannerId = (String) ((Map<String, Object>) plannerRecords[0]).get('Id');
                    if (String.isNotBlank(plannerId)) {
                        List<Object> topicRecords = queryGenAiPluginsForPlanner(plannerId);
                        if (!topicRecords.isEmpty()) return topicRecords;
                    }
                }
            }
        }

        for (String namePattern : namePatterns) {
            List<Object> byName = queryGenAiPluginDefinitionByName(namePattern);
            if (!byName.isEmpty()) return byName;
        }

        // Einstein Copilot: try exact DeveloperName (managed package may not support LIKE)
        if ('Copilot_for_Salesforce' == botDeveloperName) {
            for (String exactName : new String[]{ 'Einstein_Copilot', 'EinsteinCopilot', 'Copilot_for_Salesforce' }) {
                String safeExact = String.escapeSingleQuotes(exactName);
                for (String plannerObj : plannerObjects) {
                    List<Object> plannerRecords = queryToolingApiRecords(
                        'SELECT Id FROM ' + plannerObj + ' WHERE DeveloperName = \'' + safeExact + '\'');
                    if (!plannerRecords.isEmpty()) {
                        String plannerId = (String) ((Map<String, Object>) plannerRecords[0]).get('Id');
                        if (String.isNotBlank(plannerId)) {
                            List<Object> topicRecords = queryGenAiPluginsForPlanner(plannerId);
                            if (!topicRecords.isEmpty()) return topicRecords;
                        }
                    }
                }
            }
            // Last resort: fetch all planners and filter by BotId/BotDefinitionId in Apex
            if (String.isNotBlank(botDefinitionId)) {
                List<Object> allPlanners = queryAllPlannersForBot(botDefinitionId);
                for (Object p : allPlanners) {
                    String plannerId = (String) ((Map<String, Object>) p).get('Id');
                    if (String.isNotBlank(plannerId)) {
                        List<Object> topicRecords = queryGenAiPluginsForPlanner(plannerId);
                        if (!topicRecords.isEmpty()) return topicRecords;
                    }
                }
            }
        }

        return new List<Object>();
    }

    /**
     * Fetch all GenAiPlannerBundle/GenAiPlannerDefinition and filter by BotId/BotDefinitionId.
     * Used when standard lookups fail (e.g. Einstein Copilot in managed namespace).
     */
    private static List<Object> queryAllPlannersForBot(String botDefinitionId) {
        List<Object> result = new List<Object>();
        String[] plannerObjects = new String[]{ 'GenAiPlannerBundle', 'GenAiPlannerDefinition' };
        String[] botFields = new String[]{ 'BotId', 'BotDefinitionId' };
        for (String plannerObj : plannerObjects) {
            for (String botField : botFields) {
                try {
                    String safeBotId = String.escapeSingleQuotes(botDefinitionId);
                    List<Object> records = queryToolingApiRecords(
                        'SELECT Id FROM ' + plannerObj + ' WHERE ' + botField + ' = \'' + safeBotId + '\' LIMIT 10');
                    if (!records.isEmpty()) {
                        result.addAll(records);
                        return result;
                    }
                } catch (Exception e) {
                    // Field may not exist
                }
            }
            try {
                List<Object> records = queryToolingApiRecords(
                    'SELECT Id, BotId, BotDefinitionId FROM ' + plannerObj + ' LIMIT 50');
                if (records != null) {
                    for (Object r : records) {
                        Map<String, Object> rec = (Map<String, Object>) r;
                        Object botIdVal = rec.get('BotId');
                        Object botDefVal = rec.get('BotDefinitionId');
                        if ((botIdVal != null && String.valueOf(botIdVal) == botDefinitionId)
                            || (botDefVal != null && String.valueOf(botDefVal) == botDefinitionId)) {
                            result.add(rec);
                        }
                    }
                    if (!result.isEmpty()) return result;
                }
            } catch (Exception e) {
                // BotId/BotDefinitionId may not exist on this object
            }
        }
        return result;
    }

    private static List<Object> queryTopicsViaSubqueryByBotId(String plannerObj, String childRel, String safeBotId) {
        try {
            Map<String, Object> result = queryToolingApi(
                'SELECT Id, (SELECT Id, DeveloperName, MasterLabel, Description FROM ' + childRel + ') FROM '
                + plannerObj + ' WHERE BotId = \'' + safeBotId + '\'');
            return extractTopicsFromSubqueryResult(result, childRel);
        } catch (Exception e) {
            return new List<Object>();
        }
    }

    private static List<Object> queryTopicsViaSubqueryByBotVersionId(String plannerObj, String childRel, String safeBotVersionId) {
        try {
            Map<String, Object> result = queryToolingApi(
                'SELECT Id, (SELECT Id, DeveloperName, MasterLabel, Description FROM ' + childRel + ') FROM '
                + plannerObj + ' WHERE BotVersionId = \'' + safeBotVersionId + '\'');
            return extractTopicsFromSubqueryResult(result, childRel);
        } catch (Exception e) {
            try {
                Map<String, Object> result = queryToolingApi(
                    'SELECT Id, (SELECT Id, DeveloperName, MasterLabel, Description FROM ' + childRel + ') FROM '
                    + plannerObj + ' WHERE BotVersionId__c = \'' + safeBotVersionId + '\'');
                return extractTopicsFromSubqueryResult(result, childRel);
            } catch (Exception e2) {
                return new List<Object>();
            }
        }
    }

    private static List<Object> extractTopicsFromSubqueryResult(Map<String, Object> result, String childRel) {
        List<Object> records = (List<Object>) result.get('records');
        if (records == null || records.isEmpty()) return new List<Object>();
        Map<String, Object> planner = (Map<String, Object>) records[0];
        Map<String, Object> childData = (Map<String, Object>) planner.get(childRel);
        // Try alternative keys (API may return __r suffix for custom relationships)
        if (childData == null) {
            childData = (Map<String, Object>) planner.get(childRel + '__r');
        }
        if (childData == null) return new List<Object>();
        List<Object> topics = (List<Object>) childData.get('records');
        return topics != null ? topics : new List<Object>();
    }

    /**
     * Try to get topics via subquery: SELECT Id, (SELECT Id, DeveloperName, MasterLabel, Description FROM ChildRel) FROM Planner.
     * When subquery returns planner but childData is null (Tooling API may not populate child in response),
     * fall back to querying GenAiPluginDefinition by planner Id.
     */
    private static List<Object> queryTopicsViaSubquery(String plannerObj, String childRel, String safeName) {
        try {
            Map<String, Object> result = queryToolingApi(
                'SELECT Id, (SELECT Id, DeveloperName, MasterLabel, Description FROM ' + childRel + ') FROM '
                + plannerObj + ' WHERE DeveloperName LIKE \'%' + safeName + '%\'');
            List<Object> topics = extractTopicsFromSubqueryResult(result, childRel);
            if (!topics.isEmpty()) return topics;
            // Fallback: planner found but child empty - query GenAiPluginDefinition by planner Id
            String plannerId = extractPlannerIdFromSubqueryResult(result);
            if (String.isNotBlank(plannerId)) {
                return queryGenAiPluginsForPlanner(plannerId);
            }
            return new List<Object>();
        } catch (Exception e) {
            return new List<Object>();
        }
    }

    private static String extractPlannerIdFromSubqueryResult(Map<String, Object> result) {
        List<Object> records = (List<Object>) result.get('records');
        if (records == null || records.isEmpty()) return null;
        Map<String, Object> planner = (Map<String, Object>) records[0];
        Object idVal = planner.get('Id');
        return idVal != null ? String.valueOf(idVal) : null;
    }

    /**
     * GenAiPluginDefinition = Tooling API representation of a topic.
     * GenAiPlugin is metadata-only, not queryable via Tooling API.
     * Relationship fields (GenAiPlannerDefinitionId, GenAiPlannerBundleId) may not be exposed.
     */
    private static List<Object> queryGenAiPluginsForPlanner(String plannerId) {
        String safeId = String.escapeSingleQuotes(plannerId);
        String[] relationshipNames = new String[]{ 'PlannerId', 'GenAiPlannerDefinitionId', 'GenAiPlannerBundleId' };
        for (String relName : relationshipNames) {
            List<Object> records = queryToolingApiRecords(
                'SELECT Id, DeveloperName, MasterLabel, Description FROM GenAiPluginDefinition WHERE '
                + relName + ' = \'' + safeId + '\'');
            if (!records.isEmpty()) {
                return records;
            }
        }
        // Old agents: PlannerId field returns empty, relationship fields are INVALID_FIELD.
        // Topics may embed the planner ID in their DeveloperName (e.g. "greeting_16jaj000001pBIb").
        List<Object> byPlannerIdInName = queryToolingApiRecords(
            'SELECT Id, DeveloperName, MasterLabel, Description FROM GenAiPluginDefinition WHERE DeveloperName LIKE \'%'
            + safeId + '%\'');
        if (!byPlannerIdInName.isEmpty()) {
            return byPlannerIdInName;
        }
        return new List<Object>();
    }

    /**
     * Fallback: query GenAiPluginDefinition by DeveloperName pattern when planner relationship fails.
     */
    private static List<Object> queryGenAiPluginDefinitionByName(String botDeveloperName) {
        String safeName = String.escapeSingleQuotes(botDeveloperName);
        return queryToolingApiRecords(
            'SELECT Id, DeveloperName, MasterLabel, Description FROM GenAiPluginDefinition WHERE DeveloperName LIKE \'%'
            + safeName + '%\'');
    }

    // ── Old agents: actions via Tooling API (GenAiFunctionDefinition) ──
    // Collect from all strategies and merge (actions may link to planner OR to topics).

    private static List<Object> queryActionsViaToolingApi(String botDeveloperName, List<Object> topicRecords, String botDefinitionId, List<String> botVersionIds) {
        String safeName = String.escapeSingleQuotes(botDeveloperName);
        Map<String, Object> seen = new Map<String, Object>();
        List<Object> merged = new List<Object>();

        // 1. By PlannerId (GenAiFunctionDefinition may link to planner like GenAiPluginDefinition)
        String plannerId = getPlannerIdForBot(botDeveloperName, botDefinitionId, botVersionIds);
        if (String.isNotBlank(plannerId)) {
            String safeId = String.escapeSingleQuotes(plannerId);
            String[] relNames = new String[]{ 'PlannerId', 'GenAiPlannerDefinitionId', 'GenAiPlannerBundleId' };
            for (String relName : relNames) {
                List<Object> byRel = queryToolingApiRecords(
                    'SELECT Id, DeveloperName, MasterLabel, Description FROM GenAiFunctionDefinition WHERE '
                    + relName + ' = \'' + safeId + '\'');
                for (Object r : byRel) {
                    Map<String, Object> rec = (Map<String, Object>) r;
                    String id = (String) rec.get('Id');
                    if (String.isNotBlank(id) && !seen.containsKey(id)) {
                        seen.put(id, rec);
                        merged.add(rec);
                    }
                }
            }
            // Fallback: DeveloperName may embed planner ID (e.g. "Create_Case_16jaj000001mXvc")
            List<Object> byPlannerInName = queryToolingApiRecords(
                'SELECT Id, DeveloperName, MasterLabel, Description FROM GenAiFunctionDefinition WHERE DeveloperName LIKE \'%'
                + safeId + '%\'');
            for (Object r : byPlannerInName) {
                Map<String, Object> rec = (Map<String, Object>) r;
                String id = (String) rec.get('Id');
                if (String.isNotBlank(id) && !seen.containsKey(id)) {
                    seen.put(id, rec);
                    merged.add(rec);
                }
            }
        }

        // 2. By GenAiPluginDefinitionId (actions belong to topics)
        if (topicRecords != null && !topicRecords.isEmpty()) {
            List<String> topicIds = new List<String>();
            for (Object t : topicRecords) {
                Map<String, Object> topic = (Map<String, Object>) t;
                Object idVal = topic.get('Id');
                if (idVal != null) {
                    String tid = String.valueOf(idVal);
                    if (String.isNotBlank(tid)) topicIds.add('\'' + String.escapeSingleQuotes(tid) + '\'');
                }
            }
            if (!topicIds.isEmpty()) {
                String[] pluginRelNames = new String[]{ 'GenAiPluginDefinitionId', 'PluginDefinitionId', 'PluginId' };
                for (String relName : pluginRelNames) {
                    List<Object> byTopic = queryToolingApiRecords(
                        'SELECT Id, DeveloperName, MasterLabel, Description FROM GenAiFunctionDefinition WHERE '
                        + relName + ' IN (' + String.join(topicIds, ',') + ')');
                    for (Object r : byTopic) {
                        Map<String, Object> rec = (Map<String, Object>) r;
                        String id = (String) rec.get('Id');
                        if (String.isNotBlank(id) && !seen.containsKey(id)) {
                            seen.put(id, rec);
                            merged.add(rec);
                        }
                    }
                }
            }
        }

        // 3. By agent DeveloperName pattern (new agents may name actions with agent prefix)
        for (String namePattern : getPlannerNamePatternsToTry(botDeveloperName)) {
            String safePattern = String.escapeSingleQuotes(namePattern);
            List<Object> byName = queryToolingApiRecords(
                'SELECT Id, DeveloperName, MasterLabel, Description FROM GenAiFunctionDefinition WHERE DeveloperName LIKE \'%'
                + safePattern + '%\'');
            for (Object r : byName) {
                Map<String, Object> rec = (Map<String, Object>) r;
                String id = (String) rec.get('Id');
                if (String.isNotBlank(id) && !seen.containsKey(id)) {
                    seen.put(id, rec);
                    merged.add(rec);
                }
            }
        }

        return merged;
    }

    /**
     * Returns planner Id from GenAiPlannerBundle or GenAiPlannerDefinition for the given bot.
     * Tries BotVersionId first, then DeveloperName patterns, then BotId.
     */
    private static String getPlannerIdForBot(String botDeveloperName, String botDefinitionId, List<String> botVersionIds) {
        String[] plannerObjects = new String[]{ 'GenAiPlannerBundle', 'GenAiPlannerDefinition' };

        if (botVersionIds != null && !botVersionIds.isEmpty()) {
            for (String botVersionId : botVersionIds) {
                if (String.isBlank(botVersionId)) continue;
                String safeVersionId = String.escapeSingleQuotes(botVersionId);
                for (String plannerObj : plannerObjects) {
                    List<Object> records = queryToolingApiRecords(
                        'SELECT Id FROM ' + plannerObj + ' WHERE BotVersionId = \'' + safeVersionId + '\'');
                    if (records.isEmpty()) {
                        records = queryToolingApiRecords(
                            'SELECT Id FROM ' + plannerObj + ' WHERE BotVersionId__c = \'' + safeVersionId + '\'');
                    }
                    if (!records.isEmpty()) {
                        Object idVal = ((Map<String, Object>) records[0]).get('Id');
                        if (idVal != null) return String.valueOf(idVal);
                    }
                }
            }
        }

        for (String namePattern : getPlannerNamePatternsToTry(botDeveloperName)) {
            String safeName = String.escapeSingleQuotes(namePattern);
            for (String plannerObj : plannerObjects) {
                List<Object> records = queryToolingApiRecords(
                    'SELECT Id FROM ' + plannerObj + ' WHERE DeveloperName LIKE \'%' + safeName + '%\'');
                if (!records.isEmpty()) {
                    Object idVal = ((Map<String, Object>) records[0]).get('Id');
                    if (idVal != null) return String.valueOf(idVal);
                }
            }
        }

        if (String.isNotBlank(botDefinitionId)) {
            String safeBotId = String.escapeSingleQuotes(botDefinitionId);
            for (String plannerObj : plannerObjects) {
                List<Object> records = queryToolingApiRecords(
                    'SELECT Id FROM ' + plannerObj + ' WHERE BotId = \'' + safeBotId + '\'');
                if (records.isEmpty()) {
                    records = queryToolingApiRecords(
                        'SELECT Id FROM ' + plannerObj + ' WHERE BotDefinitionId = \'' + safeBotId + '\'');
                }
                if (!records.isEmpty()) {
                    Object idVal = ((Map<String, Object>) records[0]).get('Id');
                    if (idVal != null) return String.valueOf(idVal);
                }
            }
        }

        // Einstein Copilot: try exact DeveloperName (managed package may not support LIKE)
        if ('Copilot_for_Salesforce' == botDeveloperName) {
            for (String exactName : new String[]{ 'Einstein_Copilot', 'EinsteinCopilot', 'Copilot_for_Salesforce' }) {
                String safeExact = String.escapeSingleQuotes(exactName);
                for (String plannerObj : plannerObjects) {
                    List<Object> records = queryToolingApiRecords(
                        'SELECT Id FROM ' + plannerObj + ' WHERE DeveloperName = \'' + safeExact + '\'');
                    if (!records.isEmpty()) {
                        Object idVal = ((Map<String, Object>) records[0]).get('Id');
                        if (idVal != null) return String.valueOf(idVal);
                    }
                }
            }
        }
        return null;
    }

    // ── New agents: parse topics from Agent Script ──

    /**
     * Agent Script syntax for topics:
     *   topic topic_name:
     *     description: "..."
     * Also captures start_agent topic_selector blocks (as metadata, not user topics).
     */
    public static List<Object> parseTopicsFromAgentScript(String scriptContent) {
        List<Object> topics = new List<Object>();
        if (String.isBlank(scriptContent)) return topics;
        Set<String> seen = new Set<String>();
        String[] lines = scriptContent.split('\\r?\\n');
        for (Integer i = 0; i < lines.size(); i++) {
            String trimmed = lines[i].trim();
            String lower = trimmed.toLowerCase();

            String topicName = null;
            if (lower.startsWith('topic ')) {
                Integer colonIdx = trimmed.indexOf(':');
                if (colonIdx > 5) {
                    topicName = trimmed.substring(6, colonIdx).trim();
                }
            } else if (lower.startsWith('start_agent ')) {
                Integer colonIdx = trimmed.indexOf(':');
                if (colonIdx > 11) {
                    topicName = trimmed.substring(12, colonIdx).trim();
                }
            }
            if (String.isBlank(topicName)) continue;

            String devName = topicName.replaceAll('\\s+', '_');
            if (seen.contains(devName)) continue;
            seen.add(devName);

            String masterLabel = devName.replace('_', ' ');
            String description = '';
            for (Integer j = i + 1; j < Math.min(i + 10, lines.size()); j++) {
                String nextLine = lines[j].trim();
                if (nextLine.toLowerCase().startsWith('description:')) {
                    description = nextLine.substring(12).trim();
                    if (description.startsWith('"') && description.endsWith('"')) {
                        description = description.substring(1, description.length() - 1);
                    }
                    break;
                }
                if (String.isNotBlank(nextLine) && !nextLine.startsWith(' ') && !nextLine.startsWith('\t')
                    && !nextLine.startsWith('#')) {
                    break;
                }
            }
            topics.add(new Map<String, Object>{
                'DeveloperName' => devName,
                'MasterLabel' => masterLabel,
                'Description' => description
            });
        }
        return topics;
    }

    // ── New agents: parse actions from Agent Script ──

    /**
     * Agent Script declares actions in two ways:
     * 1. Named action definitions inside topic blocks:
     *      actions:
     *        action_name:
     *          description: "..."
     *          target: "flow://FlowName"
     * 2. Action references: @actions.action_name, run @actions.action_name
     *
     * We parse both, deduplicating by name. Utility references (@utils.*) are excluded.
     */
    public static List<Object> parseActionsFromAgentScript(String scriptContent) {
        List<Object> actions = new List<Object>();
        if (String.isBlank(scriptContent)) return actions;
        Set<String> seen = new Set<String>();
        String[] lines = scriptContent.split('\\r?\\n');

        Boolean inActionsBlock = false;
        Integer actionsIndent = 0;
        String currentActionName = null;
        String currentDescription = '';
        String currentTarget = '';

        for (Integer i = 0; i < lines.size(); i++) {
            String line = lines[i];
            String trimmed = line.trim();
            if (String.isBlank(trimmed) || trimmed.startsWith('#')) continue;

            Integer lineIndent = line.length() - line.replaceFirst('^\\s+', '').length();

            // Detect "actions:" block header
            if (trimmed.equals('actions:')) {
                inActionsBlock = true;
                actionsIndent = lineIndent;
                currentActionName = null;
                continue;
            }

            // If we're in an actions block
            if (inActionsBlock) {
                if (lineIndent <= actionsIndent && !trimmed.equals('actions:')) {
                    flushAction(currentActionName, currentDescription, currentTarget, seen, actions);
                    inActionsBlock = false;
                    currentActionName = null;
                    currentDescription = '';
                    currentTarget = '';
                } else if (trimmed.endsWith(':') && !trimmed.startsWith('description:')
                           && !trimmed.startsWith('inputs:') && !trimmed.startsWith('outputs:')
                           && !trimmed.startsWith('target:') && !trimmed.startsWith('with ')
                           && !trimmed.startsWith('set ') && !trimmed.startsWith('run ')
                           && !trimmed.contains('@utils.')
                           && lineIndent > actionsIndent) {
                    flushAction(currentActionName, currentDescription, currentTarget, seen, actions);
                    currentActionName = trimmed.substring(0, trimmed.length() - 1).trim();
                    currentDescription = '';
                    currentTarget = '';
                    // Check if the action name is a reference like "@actions.name"
                    if (currentActionName.contains('@actions.')) {
                        currentActionName = currentActionName.substringAfter('@actions.').trim();
                    }
                } else if (currentActionName != null) {
                    if (trimmed.toLowerCase().startsWith('description:')) {
                        currentDescription = trimmed.substring(12).trim();
                        if (currentDescription.startsWith('"') && currentDescription.endsWith('"')) {
                            currentDescription = currentDescription.substring(1, currentDescription.length() - 1);
                        }
                    } else if (trimmed.toLowerCase().startsWith('target:')) {
                        currentTarget = trimmed.substring(7).trim();
                        if (currentTarget.startsWith('"') && currentTarget.endsWith('"')) {
                            currentTarget = currentTarget.substring(1, currentTarget.length() - 1);
                        }
                    }
                }
            }

            // Also capture @actions.name references outside action definition blocks
            if (trimmed.contains('@actions.')) {
                Integer idx = 0;
                while (idx < trimmed.length()) {
                    Integer refStart = trimmed.indexOf('@actions.', idx);
                    if (refStart == -1) break;
                    Integer nameStart = refStart + 9;
                    Integer nameEnd = nameStart;
                    while (nameEnd < trimmed.length() && isActionNameChar(trimmed.substring(nameEnd, nameEnd + 1))) {
                        nameEnd++;
                    }
                    if (nameEnd > nameStart) {
                        String refName = trimmed.substring(nameStart, nameEnd);
                        if (!seen.contains(refName) && refName.length() > 1) {
                            seen.add(refName);
                            actions.add(new Map<String, Object>{
                                'DeveloperName' => refName,
                                'MasterLabel' => refName.replace('_', ' '),
                                'Description' => ''
                            });
                        }
                    }
                    idx = nameEnd;
                }
            }
        }
        flushAction(currentActionName, currentDescription, currentTarget, seen, actions);
        return actions;
    }

    private static void flushAction(String name, String description, String target, Set<String> seen, List<Object> actions) {
        if (String.isBlank(name)) return;
        String devName = name.replaceAll('[^a-zA-Z0-9_]', '');
        if (devName.length() <= 1 || seen.contains(devName)) return;
        seen.add(devName);
        String actionDesc = String.isNotBlank(description) ? description : '';
        if (String.isNotBlank(target)) {
            actionDesc += (String.isNotBlank(actionDesc) ? ' ' : '') + '(target: ' + target + ')';
        }
        actions.add(new Map<String, Object>{
            'DeveloperName' => devName,
            'MasterLabel' => devName.replace('_', ' '),
            'Description' => actionDesc
        });
    }

    private static Boolean isActionNameChar(String ch) {
        if (String.isBlank(ch)) return false;
        return Pattern.matches('[a-zA-Z0-9_]', ch.substring(0, 1));
    }

    // ── Shared utilities ──

    public static void createScriptSnapshot(Id agentId, String scriptContent, String snapshotType) {
        AFTC_Script_Snapshot__c snapshot = new AFTC_Script_Snapshot__c();
        snapshot.Agent__c = agentId;
        snapshot.ScriptContent__c = scriptContent;
        snapshot.SnapshotType__c = snapshotType;
        snapshot.Hash__c = generateHash(scriptContent);
        Database.insert(snapshot, AccessLevel.USER_MODE);
    }

    public static String generateHash(String content) {
        if (String.isBlank(content)) return '';
        Blob digest = Crypto.generateDigest('SHA-256', Blob.valueOf(content));
        return EncodingUtil.convertToHex(digest);
    }

    private static Integer countGuardrails(Map<String, Object> metadata) {
        Integer count = 0;
        if (metadata.containsKey('topics')) {
            List<Object> topics = (List<Object>) metadata.get('topics');
            for (Object t : topics) {
                Map<String, Object> topic = (Map<String, Object>) t;
                if (topic.containsKey('Description') && String.isNotBlank((String) topic.get('Description'))) {
                    count++;
                }
            }
        }
        return count;
    }

    public static List<Map<String, String>> listAllBots() {
        List<BotDefinition> records = [
            SELECT Id, DeveloperName, MasterLabel, Description
            FROM BotDefinition
            ORDER BY MasterLabel
        ];

        Set<String> syncedApiNames = new Set<String>();
        for (AFTC_Agent__c agent : [
            SELECT ApiName__c FROM AFTC_Agent__c
        ]) {
            syncedApiNames.add(agent.ApiName__c);
        }

        List<Map<String, String>> bots = new List<Map<String, String>>();
        for (BotDefinition bot : records) {
            Map<String, String> entry = new Map<String, String>();
            entry.put('apiName', bot.DeveloperName);
            entry.put('label', bot.MasterLabel);
            entry.put('description', bot.Description != null ? bot.Description : '');
            entry.put('isSynced', String.valueOf(syncedApiNames.contains(bot.DeveloperName)));
            bots.add(entry);
        }
        return bots;
    }

    public class AftcException extends Exception {}
}
