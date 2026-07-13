/**
 * Analyzes Data Sensitivity Level and Compliance Categorization for fields
 * involved in agent actions (flows). Surfaces PII, HIPAA, GDPR, PCI, COPPA, CCPA
 * and Data Sensitivity Level for fields touched by the agent.
 */
public with sharing class FieldCategorizationService {

    private static final String TOOLING_API_BASE = '/services/data/v66.0/tooling/query/?q=';

    public class FieldCategorizationResult {
        @AuraEnabled public List<FieldCategorizationRow> fieldRows;
        @AuraEnabled public CategorizationSummary summary;
        @AuraEnabled public List<ActionObjectSource> actionSources;
        @AuraEnabled public List<CategorizationSuggestion> storedSuggestions;  // AI suggestions from prior run
    }

    public class FieldCategorizationRow {
        @AuraEnabled public String objectName;
        @AuraEnabled public String fieldName;
        @AuraEnabled public String fieldLabel;
        @AuraEnabled public String dataSensitivityLevel;  // --None--, Restricted, Internal, etc.
        @AuraEnabled public List<String> complianceCategories;  // PII, HIPAA, GDPR, PCI, COPPA, CCPA
        @AuraEnabled public String sourceAction;
        @AuraEnabled public String sourceType;
    }

    public class CategorizationSummary {
        @AuraEnabled public Integer totalFields;
        @AuraEnabled public Integer fieldsWithSensitivity;
        @AuraEnabled public Integer fieldsWithCompliance;
        @AuraEnabled public Integer piiCount;
        @AuraEnabled public Integer hipaaCount;
        @AuraEnabled public Integer gdprCount;
        @AuraEnabled public Integer pciCount;
        @AuraEnabled public Integer coppaCount;
        @AuraEnabled public Integer ccpaCount;
    }

    public class ActionObjectSource {
        @AuraEnabled public String actionName;
        @AuraEnabled public String objectName;
        @AuraEnabled public String operation;
    }

    public class CategorizationSuggestion {
        @AuraEnabled public String objectName;
        @AuraEnabled public String fieldName;
        @AuraEnabled public String suggestedSensitivity;
        @AuraEnabled public List<String> suggestedCompliance;
        @AuraEnabled public String reasoning;
    }

    /**
     * Uses Models API to suggest Data Sensitivity Level and Compliance Categorization
     * for fields based on their names and context.
     * @param fieldsJson JSON array of {objectName, fieldName, fieldLabel}
     * @param modelApiName Optional Models API model name (e.g. sfdc_ai__DefaultGPT4Omni)
     */
    public static List<CategorizationSuggestion> getCategorizationSuggestions(String fieldsJson, String modelApiName) {
        List<CategorizationSuggestion> suggestions = new List<CategorizationSuggestion>();
        List<Map<String, Object>> fieldsInput = new List<Map<String, Object>>();
        try {
            if (String.isNotBlank(fieldsJson)) {
                Object parsed = JSON.deserializeUntyped(fieldsJson);
                if (parsed instanceof List<Object>) {
                    for (Object o : (List<Object>) parsed) {
                        if (o instanceof Map<String, Object>) {
                            fieldsInput.add((Map<String, Object>) o);
                        }
                    }
                }
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Parse fieldsJson failed: ' + e.getMessage());
            return suggestions;
        }
        if (fieldsInput.isEmpty()) return suggestions;

        // Limit batch size to avoid token limits (~50 fields)
        Integer batchSize = 50;
        Integer total = fieldsInput.size();
        for (Integer offset = 0; offset < total; offset += batchSize) {
            Integer endIdx = Math.min(offset + batchSize, total);
            List<Map<String, Object>> batch = new List<Map<String, Object>>();
            for (Integer i = offset; i < endIdx; i++) {
                batch.add(fieldsInput[i]);
            }
            List<CategorizationSuggestion> batchSuggestions = getSuggestionsForBatch(batch, modelApiName);
            suggestions.addAll(batchSuggestions);
        }
        return suggestions;
    }

    private static List<CategorizationSuggestion> getSuggestionsForBatch(List<Map<String, Object>> batch, String modelApiName) {
        List<String> lines = new List<String>();
        for (Map<String, Object> f : batch) {
            String obj = (String) f.get('objectName');
            String fn = (String) f.get('fieldName');
            String fl = (String) f.get('fieldLabel');
            if (String.isNotBlank(obj) && String.isNotBlank(fn)) {
                String line = '- ' + obj + '.' + fn;
                if (String.isNotBlank(fl)) line += ' ("' + fl + '")';
                lines.add(line);
            }
        }
        String fieldList = String.join(lines, '\n');
        if (String.isBlank(fieldList)) return new List<CategorizationSuggestion>();

        String prompt = 'You are a data governance expert. For each Salesforce field below, suggest appropriate Data Sensitivity Level and Compliance Categorization.\n\n'
            + 'Data Sensitivity Level options: --None--, Restricted, Internal, Public\n'
            + 'Compliance Categorization options: PII, HIPAA, GDPR, PCI, COPPA, CCPA (can select multiple or none)\n\n'
            + 'Fields (Object.FieldName "Label"):\n' + fieldList
            + '\nReturn a JSON array. Each element: {"objectName":"Case","fieldName":"Subject","suggestedSensitivity":"Internal","suggestedCompliance":["PII"],"reasoning":"Brief explanation"}\n'
            + 'Use suggestedCompliance as array (empty [] if none). Use exact field names. Return only valid JSON.';

        try {
            String response = callModelsApi(prompt, modelApiName);
            return parseSuggestionsResponse(response, batch);
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'LLM suggestions failed: ' + e.getMessage());
            return new List<CategorizationSuggestion>();
        }
    }

    private static List<CategorizationSuggestion> parseSuggestionsResponse(String response, List<Map<String, Object>> batch) {
        List<CategorizationSuggestion> suggestions = new List<CategorizationSuggestion>();
        if (String.isBlank(response)) return suggestions;

        String jsonStr = response.trim();
        Integer startIdx = jsonStr.indexOf('[');
        Integer endIdx = jsonStr.lastIndexOf(']');
        if (startIdx >= 0 && endIdx > startIdx) {
            jsonStr = jsonStr.substring(startIdx, endIdx + 1);
        }

        try {
            List<Object> arr = (List<Object>) JSON.deserializeUntyped(jsonStr);
            Map<String, Map<String, Object>> batchKeyMap = new Map<String, Map<String, Object>>();
            for (Map<String, Object> f : batch) {
                String k = (String) f.get('objectName') + '.' + (String) f.get('fieldName');
                batchKeyMap.put(k, f);
            }

            for (Object item : arr) {
                Map<String, Object> m = (Map<String, Object>) item;
                String objName = (String) m.get('objectName');
                String fieldName = (String) m.get('fieldName');
                if (String.isBlank(objName) || String.isBlank(fieldName)) continue;
                if (!batchKeyMap.containsKey(objName + '.' + fieldName)) continue;

                CategorizationSuggestion s = new CategorizationSuggestion();
                s.objectName = objName;
                s.fieldName = fieldName;
                s.suggestedSensitivity = (String) m.get('suggestedSensitivity');
                if (String.isBlank(s.suggestedSensitivity)) s.suggestedSensitivity = '--None--';

                s.suggestedCompliance = new List<String>();
                Object compObj = m.get('suggestedCompliance');
                if (compObj instanceof List<Object>) {
                    for (Object c : (List<Object>) compObj) {
                        if (c != null && String.isNotBlank(String.valueOf(c))) {
                            s.suggestedCompliance.add(String.valueOf(c));
                        }
                    }
                }
                s.reasoning = (String) m.get('reasoning');
                suggestions.add(s);
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Parse suggestions failed: ' + e.getMessage());
        }
        return suggestions;
    }

    private static String callModelsApi(String prompt, String modelApiName) {
        aiplatform.ModelsAPI.createChatGenerations_Request request =
            new aiplatform.ModelsAPI.createChatGenerations_Request();
        aiplatform.ModelsAPI_ChatGenerationsRequest body =
            new aiplatform.ModelsAPI_ChatGenerationsRequest();
        List<aiplatform.ModelsAPI_ChatMessageRequest> messages =
            new List<aiplatform.ModelsAPI_ChatMessageRequest>();
        aiplatform.ModelsAPI_ChatMessageRequest msg =
            new aiplatform.ModelsAPI_ChatMessageRequest();
        msg.role = 'user';
        msg.content = prompt;
        messages.add(msg);
        body.messages = messages;
        request.body = body;
        request.modelName = String.isNotBlank(modelApiName) ? modelApiName : 'sfdc_ai__DefaultGPT4Omni';

        aiplatform.ModelsAPI modelsAPI = new aiplatform.ModelsAPI();
        aiplatform.ModelsAPI.createChatGenerations_Response response =
            modelsAPI.createChatGenerations(request);
        if (response.Code200 != null && response.Code200.generationDetails != null
                && response.Code200.generationDetails.generations != null
                && !response.Code200.generationDetails.generations.isEmpty()) {
            return response.Code200.generationDetails.generations[0].content;
        }
        return '[]';
    }

    /**
     * Loads persisted field categorization for an agent from AFTC_Field_Categorization__c.
     * Returns null if no stored data exists (caller should run analysis).
     */
    public static FieldCategorizationResult loadFieldCategorization(Id agentId) {
        List<AFTC_Field_Categorization__c> records = [
            SELECT Id, Name, ObjectName__c, FieldName__c, FieldLabel__c,
                DataSensitivityLevel__c, ComplianceCategories__c,
                SourceAction__c, SourceType__c,
                AISuggestedSensitivity__c, AISuggestedCompliance__c, Reasoning__c
            FROM AFTC_Field_Categorization__c
            WHERE Agent__c = :agentId
            WITH USER_MODE
            ORDER BY ObjectName__c, FieldName__c
        ];
        if (records.isEmpty()) return null;

        FieldCategorizationResult result = new FieldCategorizationResult();
        result.fieldRows = new List<FieldCategorizationRow>();
        result.actionSources = new List<ActionObjectSource>();
        result.storedSuggestions = new List<CategorizationSuggestion>();
        Set<String> sourceKeys = new Set<String>();

        for (AFTC_Field_Categorization__c rec : records) {
            FieldCategorizationRow row = new FieldCategorizationRow();
            row.objectName = rec.ObjectName__c;
            row.fieldName = rec.FieldName__c;
            row.fieldLabel = String.isNotBlank(rec.FieldLabel__c) ? rec.FieldLabel__c : rec.FieldName__c;
            row.dataSensitivityLevel = String.isNotBlank(rec.DataSensitivityLevel__c) ? rec.DataSensitivityLevel__c : '--None--';
            row.complianceCategories = parseComplianceList(rec.ComplianceCategories__c);
            row.sourceAction = rec.SourceAction__c != null ? rec.SourceAction__c : '';
            row.sourceType = rec.SourceType__c != null ? rec.SourceType__c : 'Stored';
            result.fieldRows.add(row);

            if (String.isNotBlank(rec.AISuggestedSensitivity__c) || String.isNotBlank(rec.AISuggestedCompliance__c)) {
                CategorizationSuggestion sugg = new CategorizationSuggestion();
                sugg.objectName = rec.ObjectName__c;
                sugg.fieldName = rec.FieldName__c;
                sugg.suggestedSensitivity = rec.AISuggestedSensitivity__c;
                sugg.suggestedCompliance = parseComplianceList(rec.AISuggestedCompliance__c);
                sugg.reasoning = rec.Reasoning__c;
                result.storedSuggestions.add(sugg);
            }

            String srcKey = (rec.SourceAction__c != null ? rec.SourceAction__c : '') + '|' + (rec.ObjectName__c != null ? rec.ObjectName__c : '');
            if (String.isNotBlank(rec.ObjectName__c) && !sourceKeys.contains(srcKey)) {
                sourceKeys.add(srcKey);
                ActionObjectSource src = new ActionObjectSource();
                src.actionName = rec.SourceAction__c != null ? rec.SourceAction__c : '';
                src.objectName = rec.ObjectName__c;
                src.operation = 'Stored';
                result.actionSources.add(src);
            }
        }
        result.summary = buildSummary(result.fieldRows);
        return result;
    }

    private static List<String> parseComplianceList(String val) {
        List<String> listVal = new List<String>();
        if (String.isBlank(val)) return listVal;
        for (String s : val.split(';')) {
            if (String.isNotBlank(s)) listVal.add(s.trim());
        }
        return listVal;
    }

    /**
     * Saves field categorization result to AFTC_Field_Categorization__c, linked to agent.
     * Uses ExternalId__c (agentId|objectName|fieldName) for upsert.
     * Clears existing records first so re-runs produce a clean state.
     */
    public static void saveFieldCategorization(Id agentId, FieldCategorizationResult result) {
        List<AFTC_Field_Categorization__c> existing = [
            SELECT Id FROM AFTC_Field_Categorization__c WHERE Agent__c = :agentId WITH USER_MODE
        ];
        if (!existing.isEmpty()) {
            delete as user existing;
        }
        if (result == null || result.fieldRows == null || result.fieldRows.isEmpty()) return;

        List<AFTC_Field_Categorization__c> toUpsert = new List<AFTC_Field_Categorization__c>();
        for (FieldCategorizationRow row : result.fieldRows) {
            if (String.isBlank(row.objectName) || String.isBlank(row.fieldName)) continue;

            AFTC_Field_Categorization__c rec = new AFTC_Field_Categorization__c();
            rec.Agent__c = agentId;
            rec.ExternalId__c = agentId + '|' + row.objectName + '|' + row.fieldName;
            rec.Name = row.objectName + '.' + row.fieldName;
            rec.ObjectName__c = row.objectName;
            rec.FieldName__c = row.fieldName;
            rec.FieldLabel__c = row.fieldLabel;
            rec.DataSensitivityLevel__c = String.isNotBlank(row.dataSensitivityLevel) ? row.dataSensitivityLevel : '--None--';
            rec.ComplianceCategories__c = joinComplianceList(row.complianceCategories);
            rec.SourceAction__c = row.sourceAction;
            rec.SourceType__c = row.sourceType;
            toUpsert.add(rec);
        }
        if (!toUpsert.isEmpty()) {
            insert as user toUpsert;
        }
    }

    /**
     * Saves AI suggestions to existing AFTC_Field_Categorization__c records.
     * Updates AISuggestedSensitivity__c, AISuggestedCompliance__c, Reasoning__c.
     */
    public static void saveFieldCategorizationSuggestions(Id agentId, List<CategorizationSuggestion> suggestions) {
        if (suggestions == null || suggestions.isEmpty()) return;

        Map<String, CategorizationSuggestion> suggMap = new Map<String, CategorizationSuggestion>();
        for (CategorizationSuggestion s : suggestions) {
            if (String.isNotBlank(s.objectName) && String.isNotBlank(s.fieldName)) {
                suggMap.put(s.objectName + '.' + s.fieldName, s);
            }
        }
        if (suggMap.isEmpty()) return;

        List<AFTC_Field_Categorization__c> records = [
            SELECT Id, ExternalId__c, ObjectName__c, FieldName__c
            FROM AFTC_Field_Categorization__c
            WHERE Agent__c = :agentId
            WITH USER_MODE
        ];
        List<AFTC_Field_Categorization__c> toUpdate = new List<AFTC_Field_Categorization__c>();
        for (AFTC_Field_Categorization__c rec : records) {
            String key = rec.ObjectName__c + '.' + rec.FieldName__c;
            if (suggMap.containsKey(key)) {
                CategorizationSuggestion s = suggMap.get(key);
                rec.AISuggestedSensitivity__c = s.suggestedSensitivity;
                rec.AISuggestedCompliance__c = joinComplianceList(s.suggestedCompliance);
                rec.Reasoning__c = s.reasoning;
                toUpdate.add(rec);
            }
        }
        if (!toUpdate.isEmpty()) {
            update as user toUpdate;
        }
    }

    private static String joinComplianceList(List<String> listVal) {
        if (listVal == null || listVal.isEmpty()) return null;
        return String.join(listVal, ';');
    }

    public static FieldCategorizationResult analyzeFieldCategorization(Id agentId) {
        AFTC_Agent__c agent = [
            SELECT Id, Name, ApiName__c, MetadataJSON__c
            FROM AFTC_Agent__c
            WHERE Id = :agentId
            WITH USER_MODE
            LIMIT 1
        ];

        FieldCategorizationResult result = new FieldCategorizationResult();
        result.fieldRows = new List<FieldCategorizationRow>();
        result.actionSources = new List<ActionObjectSource>();
        result.summary = new CategorizationSummary();

        if (String.isBlank(agent.MetadataJSON__c)) {
            return result;
        }

        Map<String, Object> metadata;
        try {
            metadata = (Map<String, Object>) JSON.deserializeUntyped(agent.MetadataJSON__c);
        } catch (Exception e) {
            return result;
        }

        List<Object> actions = metadata.containsKey('actions')
            ? (List<Object>) metadata.get('actions')
            : new List<Object>();

        Set<String> objectNames = new Set<String>();
        Map<String, List<ActionObjectSource>> objectToSources = new Map<String, List<ActionObjectSource>>();

        for (Object actionObj : actions) {
            Map<String, Object> action = (Map<String, Object>) actionObj;
            String devName = action.containsKey('DeveloperName') ? String.valueOf(action.get('DeveloperName')) : '';
            String description = action.containsKey('Description') ? String.valueOf(action.get('Description')) : '';

            String flowTarget = extractFlowTarget(description);
            if (String.isNotBlank(flowTarget)) {
                List<ActionObjectSource> sources = getObjectsFromFlow(flowTarget, devName);
                for (ActionObjectSource src : sources) {
                    objectNames.add(src.objectName);
                    if (!objectToSources.containsKey(src.objectName)) {
                        objectToSources.put(src.objectName, new List<ActionObjectSource>());
                    }
                    objectToSources.get(src.objectName).add(src);
                    result.actionSources.add(src);
                }
            } else {
                List<ActionObjectSource> heuristic = getObjectsFromHeuristic(devName, description);
                for (ActionObjectSource src : heuristic) {
                    objectNames.add(src.objectName);
                    if (!objectToSources.containsKey(src.objectName)) {
                        objectToSources.put(src.objectName, new List<ActionObjectSource>());
                    }
                    objectToSources.get(src.objectName).add(src);
                    result.actionSources.add(src);
                }
            }
        }

        if (objectNames.isEmpty()) {
            return result;
        }

        List<FieldCategorizationRow> allRows = queryFieldCategorization(
            new List<String>(objectNames),
            objectToSources
        );
        result.fieldRows = allRows;
        result.summary = buildSummary(allRows);
        result.storedSuggestions = null;  // Fresh analysis has no stored suggestions
        return result;
    }

    private static String extractFlowTarget(String description) {
        if (String.isBlank(description)) return null;
        Integer flowIdx = description.indexOf('flow://');
        if (flowIdx == -1) return null;
        String afterFlow = description.substring(flowIdx + 7);
        String flowName = '';
        for (Integer i = 0; i < afterFlow.length(); i++) {
            String ch = afterFlow.substring(i, i + 1);
            if (ch == ' ' || ch == ')' || ch == ',' || ch == ';') break;
            flowName += ch;
        }
        return String.isNotBlank(flowName) ? flowName : null;
    }

    private static List<ActionObjectSource> getObjectsFromFlow(String flowDevName, String actionName) {
        List<ActionObjectSource> sources = new List<ActionObjectSource>();
        try {
            String safeFlowName = String.escapeSingleQuotes(flowDevName);
            List<Object> flows = queryToolingApiRecords(
                'SELECT Id, FullName, Metadata FROM Flow WHERE Definition.DeveloperName = \'' + safeFlowName + '\' AND Status = \'Active\' LIMIT 1'
            );
            if (flows.isEmpty()) {
                flows = queryToolingApiRecords(
                    'SELECT Id, FullName, Metadata FROM Flow WHERE Definition.DeveloperName = \'' + safeFlowName + '\' LIMIT 1'
                );
            }

            if (!flows.isEmpty()) {
                Map<String, Object> flowRecord = (Map<String, Object>) flows[0];
                Object metadataObj = flowRecord.get('Metadata');
                if (metadataObj != null) {
                    Map<String, Object> flowMeta = (metadataObj instanceof Map<String, Object>)
                        ? (Map<String, Object>) metadataObj
                        : (Map<String, Object>) JSON.deserializeUntyped(JSON.serialize(metadataObj));

                    sources.addAll(extractFlowObjects(flowMeta, 'recordCreates', 'Create', actionName));
                    sources.addAll(extractFlowObjects(flowMeta, 'recordUpdates', 'Edit', actionName));
                    sources.addAll(extractFlowObjects(flowMeta, 'recordDeletes', 'Delete', actionName));
                    sources.addAll(extractFlowObjects(flowMeta, 'recordLookups', 'Read', actionName));
                }
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Could not analyze flow for field categorization: ' + e.getMessage());
        }
        return sources;
    }

    private static List<ActionObjectSource> extractFlowObjects(
        Map<String, Object> flowMeta, String elementKey, String operation, String actionName
    ) {
        List<ActionObjectSource> sources = new List<ActionObjectSource>();
        if (!flowMeta.containsKey(elementKey) || flowMeta.get(elementKey) == null) return sources;

        Object elementsObj = flowMeta.get(elementKey);
        List<Object> elements = elementsObj instanceof List<Object>
            ? (List<Object>) elementsObj
            : new List<Object>{ elementsObj };

        Set<String> seen = new Set<String>();
        for (Object elem : elements) {
            Map<String, Object> element = (Map<String, Object>) elem;
            String objectName = element.containsKey('object') ? String.valueOf(element.get('object')) : null;
            if (String.isBlank(objectName) || seen.contains(objectName + operation)) continue;
            seen.add(objectName + operation);

            ActionObjectSource src = new ActionObjectSource();
            src.actionName = actionName;
            src.objectName = objectName;
            src.operation = operation;
            sources.add(src);
        }
        return sources;
    }

    private static List<ActionObjectSource> getObjectsFromHeuristic(String devName, String description) {
        List<ActionObjectSource> sources = new List<ActionObjectSource>();
        String combined = (devName + ' ' + description).toLowerCase();
        Map<String, String> objectPatterns = new Map<String, String>{
            'account' => 'Account',
            'contact' => 'Contact',
            'case' => 'Case',
            'lead' => 'Lead',
            'opportunity' => 'Opportunity',
            'order' => 'Order',
            'task' => 'Task',
            'user' => 'User'
        };
        for (String pattern : objectPatterns.keySet()) {
            if (combined.contains(pattern)) {
                ActionObjectSource src = new ActionObjectSource();
                src.actionName = devName;
                src.objectName = objectPatterns.get(pattern);
                src.operation = 'Unknown';
                sources.add(src);
                break;
            }
        }
        return sources;
    }

    private static List<FieldCategorizationRow> queryFieldCategorization(
        List<String> objectNames,
        Map<String, List<ActionObjectSource>> objectToSources
    ) {
        List<FieldCategorizationRow> rows = new List<FieldCategorizationRow>();
        if (objectNames.isEmpty()) return rows;

        List<String> quotedNames = new List<String>();
        for (String obj : objectNames) {
            if (String.isNotBlank(obj)) {
                quotedNames.add('\'' + String.escapeSingleQuotes(obj) + '\'');
            }
        }
        if (quotedNames.isEmpty()) return rows;

        String objectFilter = String.join(quotedNames, ',');
        // IsCustomSetting not available on FieldDefinition in Tooling API; omit it
        String query = 'SELECT QualifiedApiName, Label, EntityDefinition.QualifiedApiName, '
            + 'SecurityClassification, ComplianceGroup '
            + 'FROM FieldDefinition '
            + 'WHERE EntityDefinition.QualifiedApiName IN (' + objectFilter + ') '
            + 'ORDER BY EntityDefinition.QualifiedApiName, QualifiedApiName';

        try {
            List<Object> records = queryFieldDefinitionRecords(query, objectFilter);
            if (records != null && !records.isEmpty()) {
                for (Object recObj : records) {
                    Map<String, Object> rec = (Map<String, Object>) recObj;
                    String objName = getNestedValue(rec, 'EntityDefinition', 'QualifiedApiName');
                    String fieldName = (String) rec.get('QualifiedApiName');
                    String fieldLabel = (String) rec.get('Label');
                    String sensitivity = (String) rec.get('SecurityClassification');
                    Object complianceObj = rec.get('ComplianceGroup');

                    List<String> complianceList = new List<String>();
                    if (complianceObj != null && String.isNotBlank(String.valueOf(complianceObj))) {
                        String compStr = String.valueOf(complianceObj);
                        if (compStr.contains(';')) {
                            complianceList = compStr.split(';');
                        } else {
                            complianceList.add(compStr);
                        }
                    }

                    String sourceAction = '';
                    if (objectToSources.containsKey(objName) && !objectToSources.get(objName).isEmpty()) {
                        sourceAction = objectToSources.get(objName)[0].actionName;
                    }

                    FieldCategorizationRow row = new FieldCategorizationRow();
                    row.objectName = objName;
                    row.fieldName = fieldName;
                    row.fieldLabel = fieldLabel != null ? fieldLabel : fieldName;
                    row.dataSensitivityLevel = String.isNotBlank(sensitivity) ? sensitivity : '--None--';
                    row.complianceCategories = complianceList;
                    row.sourceAction = sourceAction;
                    row.sourceType = 'Flow';
                    rows.add(row);
                }
            } else {
                // Tooling API returned 403 (INVALID_OPERATION) or empty - use Schema.describeSObjects fallback
                rows = getFieldsViaSchema(objectNames, objectToSources);
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'FieldDefinition query failed: ' + e.getMessage());
            rows = getFieldsViaSchema(objectNames, objectToSources);
        }
        return rows;
    }

    /**
     * Fallback when Tooling API returns 403 (INVALID_OPERATION - sObject storage type not supported).
     * Uses Schema.describeSObjects() - does not include SecurityClassification/ComplianceGroup.
     */
    private static List<FieldCategorizationRow> getFieldsViaSchema(
        List<String> objectNames,
        Map<String, List<ActionObjectSource>> objectToSources
    ) {
        List<FieldCategorizationRow> rows = new List<FieldCategorizationRow>();
        Map<String, Schema.SObjectType> globalDescribe = Schema.getGlobalDescribe();

        for (String objName : objectNames) {
            if (String.isBlank(objName)) continue;
            Schema.SObjectType sobjType = globalDescribe.get(objName);
            if (sobjType == null) continue;

            Schema.DescribeSObjectResult objDescribe = sobjType.getDescribe();
            Map<String, Schema.SObjectField> fieldMap = objDescribe.fields.getMap();

            String sourceAction = '';
            if (objectToSources.containsKey(objName) && !objectToSources.get(objName).isEmpty()) {
                sourceAction = objectToSources.get(objName)[0].actionName;
            }

            for (Schema.SObjectField field : fieldMap.values()) {
                Schema.DescribeFieldResult df = field.getDescribe();
                FieldCategorizationRow row = new FieldCategorizationRow();
                row.objectName = objName;
                row.fieldName = df.getName();
                row.fieldLabel = df.getLabel();
                row.dataSensitivityLevel = '--None--';
                row.complianceCategories = new List<String>();
                row.sourceAction = sourceAction;
                row.sourceType = 'Schema';
                rows.add(row);
            }
        }
        return rows;
    }

    /**
     * Query FieldDefinition via Tooling API. If SecurityClassification/ComplianceGroup cause 400
     * (e.g. Data Classification not enabled), fall back to basic query without those fields.
     */
    private static List<Object> queryFieldDefinitionRecords(String fullQuery, String objectFilter) {
        List<Object> records = queryToolingApiRecordsWithBody(fullQuery);
        if (records != null) return records;

        // Fallback: try without SecurityClassification/ComplianceGroup (Data Classification may be disabled)
        String basicQuery = 'SELECT QualifiedApiName, Label, EntityDefinition.QualifiedApiName '
            + 'FROM FieldDefinition '
            + 'WHERE EntityDefinition.QualifiedApiName IN (' + objectFilter + ') '
            + 'ORDER BY EntityDefinition.QualifiedApiName, QualifiedApiName';
        records = queryToolingApiRecordsWithBody(basicQuery);
        return records != null ? records : new List<Object>();
    }

    private static String getNestedValue(Map<String, Object> rec, String relation, String field) {
        Object rel = rec.get(relation);
        if (rel == null) return null;
        Map<String, Object> relMap = rel instanceof Map<String, Object>
            ? (Map<String, Object>) rel
            : (Map<String, Object>) JSON.deserializeUntyped(JSON.serialize(rel));
        Object val = relMap.get(field);
        return val != null ? String.valueOf(val) : null;
    }

    private static CategorizationSummary buildSummary(List<FieldCategorizationRow> rows) {
        CategorizationSummary s = new CategorizationSummary();
        s.totalFields = rows.size();
        s.fieldsWithSensitivity = 0;
        s.fieldsWithCompliance = 0;
        s.piiCount = 0;
        s.hipaaCount = 0;
        s.gdprCount = 0;
        s.pciCount = 0;
        s.coppaCount = 0;
        s.ccpaCount = 0;

        for (FieldCategorizationRow row : rows) {
            if (String.isNotBlank(row.dataSensitivityLevel) && row.dataSensitivityLevel != '--None--') {
                s.fieldsWithSensitivity++;
            }
            if (row.complianceCategories != null && !row.complianceCategories.isEmpty()) {
                s.fieldsWithCompliance++;
                for (String cat : row.complianceCategories) {
                    String c = (cat != null ? cat : '').toUpperCase();
                    if (c.contains('PII')) s.piiCount++;
                    if (c.contains('HIPAA')) s.hipaaCount++;
                    if (c.contains('GDPR')) s.gdprCount++;
                    if (c.contains('PCI')) s.pciCount++;
                    if (c.contains('COPPA')) s.coppaCount++;
                    if (c.contains('CCPA')) s.ccpaCount++;
                }
            }
        }
        return s;
    }

    private static List<Object> queryToolingApiRecords(String query) {
        List<Object> records = queryToolingApiRecordsWithBody(query);
        return records != null ? records : new List<Object>();
    }

    /**
     * Returns records on success, null on failure (so caller can try fallback).
     */
    private static List<Object> queryToolingApiRecordsWithBody(String query) {
        try {
            String sessionId;
            try {
                sessionId = Page.AftcSessionId.getContent().toString().trim();
            } catch (Exception e) {
                sessionId = UserInfo.getSessionId();
            }

            HttpRequest req = new HttpRequest();
            req.setEndpoint(URL.getOrgDomainUrl().toExternalForm()
                + TOOLING_API_BASE + EncodingUtil.urlEncode(query, 'UTF-8'));
            req.setMethod('GET');
            req.setHeader('Authorization', 'Bearer ' + sessionId);
            req.setHeader('Content-Type', 'application/json');

            HttpResponse res = new Http().send(req);
            if (res.getStatusCode() != 200) {
                System.debug(LoggingLevel.WARN, 'Tooling API error: ' + res.getStatusCode() + ' ' + res.getStatus() + ' Body: ' + res.getBody());
                return null;
            }

            Map<String, Object> result = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
            return result.get('records') != null
                ? (List<Object>) result.get('records') : new List<Object>();
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Tooling API query failed: ' + e.getMessage());
            return null;
        }
    }
}
