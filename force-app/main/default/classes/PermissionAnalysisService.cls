public with sharing class PermissionAnalysisService {

    private static final String TOOLING_API_BASE = '/services/data/v66.0/tooling/query/?q=';

    // ── Result wrapper classes ──

    public class PermissionAnalysisResult {
        @AuraEnabled public AgentUserInfo agentUser;
        @AuraEnabled public List<PermissionSource> permissionSources;
        @AuraEnabled public List<ObjectPermissionRow> actualPermissions;
        @AuraEnabled public List<RequiredPermission> requiredPermissions;
        @AuraEnabled public List<Finding> findings;
        @AuraEnabled public AnalysisSummary summary;
    }

    public class AgentUserInfo {
        @AuraEnabled public String userId;
        @AuraEnabled public String username;
        @AuraEnabled public String profileName;
        @AuraEnabled public String profileId;
        @AuraEnabled public Boolean isResolved;
    }

    public class PermissionSource {
        @AuraEnabled public String sourceId;
        @AuraEnabled public String sourceName;
        @AuraEnabled public String sourceLabel;
        @AuraEnabled public String sourceType; // Profile, PermissionSet, PermissionSetGroup
        @AuraEnabled public Boolean isOwnedByProfile;
    }

    public class ObjectPermissionRow {
        @AuraEnabled public String objectName;
        @AuraEnabled public Boolean allowCreate;
        @AuraEnabled public Boolean allowRead;
        @AuraEnabled public Boolean allowEdit;
        @AuraEnabled public Boolean allowDelete;
        @AuraEnabled public Boolean viewAllRecords;
        @AuraEnabled public Boolean modifyAllRecords;
        @AuraEnabled public String sourceName;
        @AuraEnabled public String sourceType;
    }

    public class RequiredPermission {
        @AuraEnabled public String objectName;
        @AuraEnabled public String operation; // Create, Read, Edit, Delete
        @AuraEnabled public String sourceAction;
        @AuraEnabled public String sourceType; // Flow, Apex, Standard
        @AuraEnabled public String confidence; // High, Medium, Low
    }

    public class Finding {
        @AuraEnabled public String objectName;
        @AuraEnabled public String findingType; // UnusedObject, ExcessiveCRUD, ElevatedPrivilege, SensitivePermission, MissingPermission, MissingFieldPermission, RedundantPermission, RecordTypeInfo, MissingApexAccess
        @AuraEnabled public String severity; // Critical, Warning, Info
        @AuraEnabled public String description;
        @AuraEnabled public String sourceName;
        @AuraEnabled public String recommendation;
    }

    public class AnalysisSummary {
        @AuraEnabled public Integer totalObjectPermissions;
        @AuraEnabled public Integer requiredObjectCount;
        @AuraEnabled public Integer excessPermissionCount;
        @AuraEnabled public Integer criticalCount;
        @AuraEnabled public Integer warningCount;
        @AuraEnabled public Integer infoCount;
        @AuraEnabled public String riskLevel; // Low, Medium, High, Critical
    }

    // ── Main entry point ──

    public static PermissionAnalysisResult analyzeAgentPermissions(Id agentId) {
        return analyzeAgentPermissions(agentId, null);
    }

    public static PermissionAnalysisResult analyzeAgentPermissions(Id agentId, String overrideUsername) {
        AFTC_Agent__c agent = [
            SELECT Id, Name, ApiName__c, MetadataJSON__c, AgentUser__c
            FROM AFTC_Agent__c
            WHERE Id = :agentId
            LIMIT 1
        ];

        PermissionAnalysisResult result = new PermissionAnalysisResult();

        // 1. Resolve agent user
        String username = String.isNotBlank(overrideUsername) ? overrideUsername : agent.AgentUser__c;
        result.agentUser = resolveUser(username);

        if (!result.agentUser.isResolved) {
            result.permissionSources = new List<PermissionSource>();
            result.actualPermissions = new List<ObjectPermissionRow>();
            result.requiredPermissions = new List<RequiredPermission>();
            result.findings = new List<Finding>();
            result.summary = buildSummary(result);
            return result;
        }

        // 2. Get actual permissions
        Id userId = Id.valueOf(result.agentUser.userId);
        result.permissionSources = getPermissionSources(userId);
        result.actualPermissions = getObjectPermissions(userId, result.permissionSources);

        // 3. Get required permissions from actions
        result.requiredPermissions = getRequiredPermissions(agent.MetadataJSON__c);

        // 4. Compare and generate findings
        result.findings = comparePermissions(result.actualPermissions, result.requiredPermissions);

        // 5. Additional analyses: FLS, redundant, record type, Apex
        result.findings.addAll(analyzeFieldPermissions(userId, result.permissionSources, result.actualPermissions, result.requiredPermissions, agent.MetadataJSON__c));
        result.findings.addAll(analyzeRedundantPermissions(result.actualPermissions));
        result.findings.addAll(analyzeRecordTypeAccess(result.actualPermissions, result.requiredPermissions));
        result.findings.addAll(analyzeApexAccess(userId, result.permissionSources, agent.MetadataJSON__c));

        // 6. Re-sort findings by severity
        result.findings.sort(new FindingSeverityComparator());

        // 7. Build summary
        result.summary = buildSummary(result);

        return result;
    }

    // ── 1. Resolve user ──

    private static AgentUserInfo resolveUser(String username) {
        AgentUserInfo info = new AgentUserInfo();
        info.isResolved = false;

        if (String.isBlank(username)) {
            return info;
        }

        List<User> users = [
            SELECT Id, Username, Profile.Name, ProfileId
            FROM User
            WHERE Username = :username
            LIMIT 1
        ];

        if (users.isEmpty()) {
            // Try matching by name part (before @)
            String namePart = username.contains('@') ? username : username + '%';
            users = [
                SELECT Id, Username, Profile.Name, ProfileId
                FROM User
                WHERE Username LIKE :namePart
                AND IsActive = true
                LIMIT 1
            ];
        }

        if (!users.isEmpty()) {
            info.userId = users[0].Id;
            info.username = users[0].Username;
            info.profileName = users[0].Profile.Name;
            info.profileId = users[0].ProfileId;
            info.isResolved = true;
        }

        return info;
    }

    public static AgentUserInfo resolveAgentUser(Id agentId) {
        AFTC_Agent__c agent = [
            SELECT Id, ApiName__c, AgentUser__c
            FROM AFTC_Agent__c
            WHERE Id = :agentId
            LIMIT 1
        ];

        if (String.isNotBlank(agent.AgentUser__c)) {
            return resolveUser(agent.AgentUser__c);
        }

        // Try to resolve from bot metadata via Tooling API
        String username = resolveBotUserFromToolingApi(agent.ApiName__c);
        if (String.isNotBlank(username)) {
            agent.AgentUser__c = username;
            Database.update(agent, AccessLevel.USER_MODE);
            return resolveUser(username);
        }

        AgentUserInfo info = new AgentUserInfo();
        info.isResolved = false;
        return info;
    }

    public static String resolveBotUserFromToolingApi(String botDeveloperName) {
        try {
            String safeName = String.escapeSingleQuotes(botDeveloperName);
            // Try BotVersion with BotUser field
            List<Object> versions = queryToolingApiRecords(
                'SELECT Id, DeveloperName, BotUser FROM BotVersion WHERE BotDefinition.DeveloperName = \'' + safeName + '\' LIMIT 1'
            );
            if (!versions.isEmpty()) {
                Map<String, Object> version = (Map<String, Object>) versions[0];
                if (version.containsKey('BotUser') && version.get('BotUser') != null) {
                    return String.valueOf(version.get('BotUser'));
                }
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Could not resolve bot user via Tooling API: ' + e.getMessage());
        }

        try {
            String safeName = String.escapeSingleQuotes(botDeveloperName);
            // Fallback: try ServiceDeployment
            List<Object> deployments = queryToolingApiRecords(
                'SELECT Id, BotId, RunAsUserId FROM ServiceDeployment WHERE Bot.DeveloperName = \'' + safeName + '\' LIMIT 1'
            );
            if (!deployments.isEmpty()) {
                Map<String, Object> dep = (Map<String, Object>) deployments[0];
                if (dep.containsKey('RunAsUserId') && dep.get('RunAsUserId') != null) {
                    String runAsUserId = String.valueOf(dep.get('RunAsUserId'));
                    List<User> users = [SELECT Username FROM User WHERE Id = :runAsUserId LIMIT 1];
                    if (!users.isEmpty()) {
                        return users[0].Username;
                    }
                }
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Could not resolve bot user via ServiceDeployment: ' + e.getMessage());
        }

        return null;
    }

    // ── 2. Get actual permissions ──

    private static List<PermissionSource> getPermissionSources(Id userId) {
        List<PermissionSource> sources = new List<PermissionSource>();

        List<PermissionSetAssignment> assignments = [
            SELECT PermissionSetId, PermissionSet.Name, PermissionSet.Label,
                   PermissionSet.IsOwnedByProfile, PermissionSet.ProfileId,
                   PermissionSetGroupId
            FROM PermissionSetAssignment
            WHERE AssigneeId = :userId
        ];

        for (PermissionSetAssignment psa : assignments) {
            PermissionSource src = new PermissionSource();
            src.sourceId = psa.PermissionSetId;
            src.sourceName = psa.PermissionSet.Name;
            src.sourceLabel = psa.PermissionSet.Label;
            src.isOwnedByProfile = psa.PermissionSet.IsOwnedByProfile;

            if (psa.PermissionSet.IsOwnedByProfile) {
                src.sourceType = 'Profile';
            } else if (psa.PermissionSetGroupId != null) {
                src.sourceType = 'PermissionSetGroup';
            } else {
                src.sourceType = 'PermissionSet';
            }

            sources.add(src);
        }

        return sources;
    }

    private static List<ObjectPermissionRow> getObjectPermissions(Id userId, List<PermissionSource> sources) {
        List<ObjectPermissionRow> rows = new List<ObjectPermissionRow>();

        Set<Id> permSetIds = new Set<Id>();
        Map<Id, PermissionSource> sourceMap = new Map<Id, PermissionSource>();
        for (PermissionSource src : sources) {
            permSetIds.add(Id.valueOf(src.sourceId));
            sourceMap.put(Id.valueOf(src.sourceId), src);
        }

        if (permSetIds.isEmpty()) return rows;

        List<ObjectPermissions> objPerms = [
            SELECT SObjectType, PermissionsCreate, PermissionsRead, PermissionsEdit,
                   PermissionsDelete, PermissionsViewAllRecords, PermissionsModifyAllRecords,
                   ParentId
            FROM ObjectPermissions
            WHERE ParentId IN :permSetIds
            ORDER BY SObjectType
        ];

        for (ObjectPermissions op : objPerms) {
            ObjectPermissionRow row = new ObjectPermissionRow();
            row.objectName = op.SObjectType;
            row.allowCreate = op.PermissionsCreate;
            row.allowRead = op.PermissionsRead;
            row.allowEdit = op.PermissionsEdit;
            row.allowDelete = op.PermissionsDelete;
            row.viewAllRecords = op.PermissionsViewAllRecords;
            row.modifyAllRecords = op.PermissionsModifyAllRecords;

            PermissionSource src = sourceMap.get(op.ParentId);
            if (src != null) {
                row.sourceName = src.sourceLabel != null ? src.sourceLabel : src.sourceName;
                row.sourceType = src.sourceType;
            }

            rows.add(row);
        }

        return rows;
    }

    // ── 3. Required permissions from actions ──

    private static List<RequiredPermission> getRequiredPermissions(String metadataJson) {
        List<RequiredPermission> required = new List<RequiredPermission>();
        if (String.isBlank(metadataJson)) return required;

        Map<String, Object> metadata;
        try {
            metadata = (Map<String, Object>) JSON.deserializeUntyped(metadataJson);
        } catch (Exception e) {
            return required;
        }

        List<Object> actions = metadata.containsKey('actions')
            ? (List<Object>) metadata.get('actions')
            : new List<Object>();

        for (Object actionObj : actions) {
            Map<String, Object> action = (Map<String, Object>) actionObj;
            String devName = action.containsKey('DeveloperName') ? String.valueOf(action.get('DeveloperName')) : '';
            String description = action.containsKey('Description') ? String.valueOf(action.get('Description')) : '';

            // Extract flow target from description
            String flowTarget = extractFlowTarget(description);

            if (String.isNotBlank(flowTarget)) {
                List<RequiredPermission> flowPerms = analyzeFlowPermissions(flowTarget, devName);
                required.addAll(flowPerms);
            } else {
                // Non-flow action: try heuristic analysis or flag for manual review
                List<RequiredPermission> heuristicPerms = analyzeActionHeuristic(devName, description);
                required.addAll(heuristicPerms);
            }
        }

        return required;
    }

    private static String extractFlowTarget(String description) {
        if (String.isBlank(description)) return null;
        // Pattern: (target: flow://FlowName) or target: flow://FlowName
        Integer flowIdx = description.indexOf('flow://');
        if (flowIdx == -1) return null;
        String afterFlow = description.substring(flowIdx + 7);
        // Take until space, parenthesis, or end
        String flowName = '';
        for (Integer i = 0; i < afterFlow.length(); i++) {
            String ch = afterFlow.substring(i, i + 1);
            if (ch == ' ' || ch == ')' || ch == ',' || ch == ';') break;
            flowName += ch;
        }
        return String.isNotBlank(flowName) ? flowName : null;
    }

    private static List<RequiredPermission> analyzeFlowPermissions(String flowDevName, String actionName) {
        List<RequiredPermission> perms = new List<RequiredPermission>();

        try {
            String safeFlowName = String.escapeSingleQuotes(flowDevName);
            // Query Flow metadata via Tooling API to get record operations
            List<Object> flows = queryToolingApiRecords(
                'SELECT Id, FullName, Metadata FROM Flow WHERE Definition.DeveloperName = \'' + safeFlowName + '\' AND Status = \'Active\' LIMIT 1'
            );

            if (flows.isEmpty()) {
                // Try without Active status filter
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

                    perms.addAll(extractFlowRecordOps(flowMeta, 'recordCreates', 'Create', actionName));
                    perms.addAll(extractFlowRecordOps(flowMeta, 'recordUpdates', 'Edit', actionName));
                    perms.addAll(extractFlowRecordOps(flowMeta, 'recordDeletes', 'Delete', actionName));
                    perms.addAll(extractFlowRecordOps(flowMeta, 'recordLookups', 'Read', actionName));
                }
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Could not analyze flow permissions for ' + flowDevName + ': ' + e.getMessage());
            RequiredPermission rp = new RequiredPermission();
            rp.objectName = '(Flow: ' + flowDevName + ')';
            rp.operation = 'Unknown';
            rp.sourceAction = actionName;
            rp.sourceType = 'Flow';
            rp.confidence = 'Low';
            perms.add(rp);
        }

        return perms;
    }

    private static List<RequiredPermission> extractFlowRecordOps(
        Map<String, Object> flowMeta, String elementKey, String operation, String actionName
    ) {
        List<RequiredPermission> perms = new List<RequiredPermission>();

        if (!flowMeta.containsKey(elementKey) || flowMeta.get(elementKey) == null) return perms;

        Object elementsObj = flowMeta.get(elementKey);
        List<Object> elements;
        if (elementsObj instanceof List<Object>) {
            elements = (List<Object>) elementsObj;
        } else {
            elements = new List<Object>{ elementsObj };
        }

        Set<String> seenObjects = new Set<String>();

        for (Object elem : elements) {
            Map<String, Object> element = (Map<String, Object>) elem;
            String objectName = element.containsKey('object')
                ? String.valueOf(element.get('object'))
                : null;

            if (String.isBlank(objectName)) continue;
            if (seenObjects.contains(objectName + operation)) continue;
            seenObjects.add(objectName + operation);

            RequiredPermission rp = new RequiredPermission();
            rp.objectName = objectName;
            rp.operation = operation;
            rp.sourceAction = actionName;
            rp.sourceType = 'Flow';
            rp.confidence = 'High';
            perms.add(rp);
        }

        return perms;
    }

    private static List<RequiredPermission> analyzeActionHeuristic(String devName, String description) {
        List<RequiredPermission> perms = new List<RequiredPermission>();

        // Try to extract object names from common patterns in action names
        // e.g., Create_Account, Update_Contact, Get_Case_Details
        String combined = (devName + ' ' + description).toLowerCase();

        Map<String, String> objectPatterns = new Map<String, String>{
            'account' => 'Account',
            'contact' => 'Contact',
            'case' => 'Case',
            'lead' => 'Lead',
            'opportunity' => 'Opportunity',
            'order' => 'Order',
            'knowledge' => 'Knowledge__kav',
            'article' => 'Knowledge__kav',
            'product' => 'Product2',
            'task' => 'Task',
            'event' => 'Event',
            'campaign' => 'Campaign',
            'asset' => 'Asset',
            'contract' => 'Contract',
            'entitlement' => 'Entitlement',
            'work_order' => 'WorkOrder',
            'workorder' => 'WorkOrder',
            'service_appointment' => 'ServiceAppointment'
        };

        Map<String, String> operationPatterns = new Map<String, String>{
            'create' => 'Create',
            'insert' => 'Create',
            'new' => 'Create',
            'add' => 'Create',
            'update' => 'Edit',
            'edit' => 'Edit',
            'modify' => 'Edit',
            'change' => 'Edit',
            'delete' => 'Delete',
            'remove' => 'Delete',
            'get' => 'Read',
            'fetch' => 'Read',
            'query' => 'Read',
            'search' => 'Read',
            'lookup' => 'Read',
            'find' => 'Read',
            'retrieve' => 'Read',
            'list' => 'Read',
            'view' => 'Read',
            'show' => 'Read',
            'display' => 'Read'
        };

        String detectedObject = null;
        String detectedOperation = null;

        for (String pattern : objectPatterns.keySet()) {
            if (combined.contains(pattern)) {
                detectedObject = objectPatterns.get(pattern);
                break;
            }
        }

        for (String pattern : operationPatterns.keySet()) {
            if (combined.contains(pattern)) {
                detectedOperation = operationPatterns.get(pattern);
                break;
            }
        }

        if (String.isNotBlank(detectedObject) && String.isNotBlank(detectedOperation)) {
            RequiredPermission rp = new RequiredPermission();
            rp.objectName = detectedObject;
            rp.operation = detectedOperation;
            rp.sourceAction = devName;
            rp.sourceType = 'Heuristic';
            rp.confidence = 'Medium';
            perms.add(rp);
        } else if (String.isNotBlank(detectedObject)) {
            RequiredPermission rp = new RequiredPermission();
            rp.objectName = detectedObject;
            rp.operation = 'Read';
            rp.sourceAction = devName;
            rp.sourceType = 'Heuristic';
            rp.confidence = 'Low';
            perms.add(rp);
        } else {
            RequiredPermission rp = new RequiredPermission();
            rp.objectName = '(Action: ' + devName + ')';
            rp.operation = 'Manual Review';
            rp.sourceAction = devName;
            rp.sourceType = 'Unknown';
            rp.confidence = 'Low';
            perms.add(rp);
        }

        return perms;
    }

    // ── 4. Compare and generate findings ──

    private static List<Finding> comparePermissions(
        List<ObjectPermissionRow> actual,
        List<RequiredPermission> required
    ) {
        List<Finding> findings = new List<Finding>();

        // Build required map: objectName → Set<operations>, and label map for display
        Map<String, Set<String>> requiredMap = new Map<String, Set<String>>();
        Map<String, String> requiredLabelMap = new Map<String, String>();
        for (RequiredPermission rp : required) {
            if (rp.objectName.startsWith('(')) continue; // Skip unresolved
            String key = rp.objectName.toLowerCase();
            if (!requiredMap.containsKey(key)) {
                requiredMap.put(key, new Set<String>());
                requiredLabelMap.put(key, rp.objectName);
            }
            requiredMap.get(key).add(rp.operation);
        }

        // Build effective permissions: merge across all sources
        Map<String, Map<String, Boolean>> effectivePerms = new Map<String, Map<String, Boolean>>();
        Set<String> allObjects = new Set<String>();

        for (ObjectPermissionRow row : actual) {
            String key = row.objectName.toLowerCase();
            allObjects.add(key);

            if (!effectivePerms.containsKey(key)) {
                effectivePerms.put(key, new Map<String, Boolean>{
                    'Create' => false, 'Read' => false, 'Edit' => false,
                    'Delete' => false, 'ViewAll' => false, 'ModifyAll' => false
                });
            }

            Map<String, Boolean> perms = effectivePerms.get(key);
            if (row.allowCreate) perms.put('Create', true);
            if (row.allowRead) perms.put('Read', true);
            if (row.allowEdit) perms.put('Edit', true);
            if (row.allowDelete) perms.put('Delete', true);
            if (row.viewAllRecords) perms.put('ViewAll', true);
            if (row.modifyAllRecords) perms.put('ModifyAll', true);
        }

        // Check for elevated privileges
        for (String objKey : allObjects) {
            Map<String, Boolean> perms = effectivePerms.get(objKey);
            String objectLabel = objKey;
            for (ObjectPermissionRow row : actual) {
                if (row.objectName.toLowerCase() == objKey) {
                    objectLabel = row.objectName;
                    break;
                }
            }

            if (perms.get('ModifyAll') == true) {
                Finding f = new Finding();
                f.objectName = objectLabel;
                f.findingType = 'ElevatedPrivilege';
                f.severity = 'Critical';
                f.description = 'Agent has Modify All Records on ' + objectLabel + '. This grants full data access regardless of sharing rules.';
                f.sourceName = getSourcesForObject(actual, objKey);
                f.recommendation = 'Remove Modify All Records unless explicitly required for this agent\'s operations.';
                findings.add(f);
            } else if (perms.get('ViewAll') == true) {
                Finding f = new Finding();
                f.objectName = objectLabel;
                f.findingType = 'ElevatedPrivilege';
                f.severity = 'Warning';
                f.description = 'Agent has View All Records on ' + objectLabel + '. This bypasses sharing rules for reads.';
                f.sourceName = getSourcesForObject(actual, objKey);
                f.recommendation = 'Consider removing View All Records and using sharing rules instead.';
                findings.add(f);
            }

            // Check unused objects
            if (!requiredMap.containsKey(objKey)) {
                Finding f = new Finding();
                f.objectName = objectLabel;
                f.findingType = 'UnusedObject';
                f.severity = 'Info';
                f.description = 'Agent has permissions on ' + objectLabel + ' but no actions reference this object.';
                f.sourceName = getSourcesForObject(actual, objKey);
                f.recommendation = 'Review if permissions on ' + objectLabel + ' are necessary for this agent.';
                findings.add(f);
            }

            // Check excessive CRUD
            if (requiredMap.containsKey(objKey)) {
                Set<String> neededOps = requiredMap.get(objKey);
                List<String> excessOps = new List<String>();

                if (perms.get('Create') == true && !neededOps.contains('Create')) excessOps.add('Create');
                if (perms.get('Edit') == true && !neededOps.contains('Edit')) excessOps.add('Edit');
                if (perms.get('Delete') == true && !neededOps.contains('Delete')) excessOps.add('Delete');

                if (!excessOps.isEmpty()) {
                    Finding f = new Finding();
                    f.objectName = objectLabel;
                    f.findingType = 'ExcessiveCRUD';
                    f.severity = excessOps.contains('Delete') ? 'Warning' : 'Info';
                    f.description = 'Agent has ' + String.join(excessOps, ', ') + ' on ' + objectLabel
                        + ' but only needs ' + String.join(new List<String>(neededOps), ', ') + '.';
                    f.sourceName = getSourcesForObject(actual, objKey);
                    f.recommendation = 'Remove unnecessary ' + String.join(excessOps, ', ') + ' permission(s) on ' + objectLabel + '.';
                    findings.add(f);
                }
            }
        }

        // Check for missing permissions: required objects/operations not in actual
        for (String reqKey : requiredMap.keySet()) {
            if (!effectivePerms.containsKey(reqKey)) {
                Set<String> neededOps = requiredMap.get(reqKey);
                String objectLabel = requiredLabelMap.get(reqKey);
                Finding f = new Finding();
                f.objectName = objectLabel;
                f.findingType = 'MissingPermission';
                f.severity = 'Critical';
                f.description = 'Agent needs ' + String.join(new List<String>(neededOps), ', ') + ' on ' + objectLabel
                    + ' but has no object permissions for this object.';
                f.sourceName = '';
                f.recommendation = 'Add ' + String.join(new List<String>(neededOps), ', ') + ' permission for ' + objectLabel
                    + ' to the agent\'s Profile or Permission Set.';
                findings.add(f);
            } else {
                Map<String, Boolean> perms = effectivePerms.get(reqKey);
                Set<String> neededOps = requiredMap.get(reqKey);
                List<String> missingOps = new List<String>();
                if (neededOps.contains('Create') && perms.get('Create') != true) missingOps.add('Create');
                if (neededOps.contains('Read') && perms.get('Read') != true) missingOps.add('Read');
                if (neededOps.contains('Edit') && perms.get('Edit') != true) missingOps.add('Edit');
                if (neededOps.contains('Delete') && perms.get('Delete') != true) missingOps.add('Delete');
                if (!missingOps.isEmpty()) {
                    String objectLabel = requiredLabelMap.get(reqKey);
                    for (ObjectPermissionRow row : actual) {
                        if (row.objectName.toLowerCase() == reqKey) {
                            objectLabel = row.objectName;
                            break;
                        }
                    }
                    Finding f = new Finding();
                    f.objectName = objectLabel;
                    f.findingType = 'MissingPermission';
                    f.severity = 'Critical';
                    f.description = 'Agent needs ' + String.join(missingOps, ', ') + ' on ' + objectLabel
                        + ' but does not have these permissions.';
                    f.sourceName = getSourcesForObject(actual, reqKey);
                    f.recommendation = 'Add ' + String.join(missingOps, ', ') + ' permission for ' + objectLabel
                        + ' to the agent\'s Profile or Permission Set.';
                    findings.add(f);
                }
            }
        }

        // Sort by severity
        findings.sort(new FindingSeverityComparator());

        return findings;
    }

    private static String getSourcesForObject(List<ObjectPermissionRow> actual, String objKey) {
        Set<String> sources = new Set<String>();
        for (ObjectPermissionRow row : actual) {
            if (row.objectName.toLowerCase() == objKey && String.isNotBlank(row.sourceName)) {
                sources.add(row.sourceName);
            }
        }
        return String.join(new List<String>(sources), ', ');
    }

    // ── 5a. Field-level security analysis ──

    private static List<Finding> analyzeFieldPermissions(
        Id userId,
        List<PermissionSource> sources,
        List<ObjectPermissionRow> actualObjectPerms,
        List<RequiredPermission> required,
        String metadataJson
    ) {
        List<Finding> findings = new List<Finding>();
        Map<String, Set<String>> requiredFieldsByObject = getRequiredFieldsFromMetadata(metadataJson);
        if (requiredFieldsByObject.isEmpty()) return findings;

        Set<Id> permSetIds = new Set<Id>();
        for (PermissionSource src : sources) {
            permSetIds.add(Id.valueOf(src.sourceId));
        }
        if (permSetIds.isEmpty()) return findings;

        List<FieldPermissions> fieldPerms = [
            SELECT SObjectType, Field, PermissionsRead, PermissionsEdit, ParentId
            FROM FieldPermissions
            WHERE ParentId IN :permSetIds
        ];

        Map<String, Map<String, Boolean>> actualFieldPerms = new Map<String, Map<String, Boolean>>();
        for (FieldPermissions fp : fieldPerms) {
            String objKey = fp.SObjectType != null ? fp.SObjectType.toLowerCase() : '';
            if (String.isBlank(objKey)) continue;
            if (!actualFieldPerms.containsKey(objKey)) {
                actualFieldPerms.put(objKey, new Map<String, Boolean>());
            }
            String fieldKey = fp.Field != null ? fp.Field.toLowerCase() : '';
            if (fieldKey.contains('.')) fieldKey = fieldKey.substringAfter('.');
            if (String.isNotBlank(fieldKey)) {
                Map<String, Boolean> perms = actualFieldPerms.get(objKey);
                if (!perms.containsKey(fieldKey)) perms.put(fieldKey, false);
                if (fp.PermissionsRead || fp.PermissionsEdit) perms.put(fieldKey, true);
            }
        }

        for (String objKey : requiredFieldsByObject.keySet()) {
            if (!actualObjectPermsContain(actualObjectPerms, objKey)) continue;
            Set<String> requiredFields = requiredFieldsByObject.get(objKey);
            Map<String, Boolean> objFieldPerms = actualFieldPerms.get(objKey);
            if (objFieldPerms == null) objFieldPerms = new Map<String, Boolean>();

            for (String fieldName : requiredFields) {
                String fieldKey = fieldName.toLowerCase();
                if (objFieldPerms.get(fieldKey) != true) {
                    String objectLabel = getObjectLabel(actualObjectPerms, objKey);
                    Finding f = new Finding();
                    f.objectName = objectLabel + '.' + fieldName;
                    f.findingType = 'MissingFieldPermission';
                    f.severity = 'Warning';
                    f.description = 'Agent may need access to field ' + fieldName + ' on ' + objectLabel + ' but field-level security is not granted.';
                    f.sourceName = getSourcesForObject(actualObjectPerms, objKey);
                    f.recommendation = 'Add Read/Edit permission for ' + fieldName + ' on ' + objectLabel + ' to the agent\'s Permission Set.';
                    findings.add(f);
                }
            }
        }
        return findings;
    }

    private static Boolean actualObjectPermsContain(List<ObjectPermissionRow> actual, String objKey) {
        for (ObjectPermissionRow row : actual) {
            if (row.objectName.toLowerCase() == objKey) return true;
        }
        return false;
    }

    private static String getObjectLabel(List<ObjectPermissionRow> actual, String objKey) {
        for (ObjectPermissionRow row : actual) {
            if (row.objectName.toLowerCase() == objKey) return row.objectName;
        }
        return objKey;
    }

    private static Map<String, Set<String>> getRequiredFieldsFromMetadata(String metadataJson) {
        Map<String, Set<String>> result = new Map<String, Set<String>>();
        if (String.isBlank(metadataJson)) return result;

        Map<String, Object> metadata;
        try {
            metadata = (Map<String, Object>) JSON.deserializeUntyped(metadataJson);
        } catch (Exception e) {
            return result;
        }

        List<Object> actions = metadata.containsKey('actions') ? (List<Object>) metadata.get('actions') : new List<Object>();
        for (Object actionObj : actions) {
            Map<String, Object> action = (Map<String, Object>) actionObj;
            String description = action.containsKey('Description') ? String.valueOf(action.get('Description')) : '';
            String flowTarget = extractFlowTarget(description);
            if (String.isNotBlank(flowTarget)) {
                extractFlowFields(flowTarget, result);
            }
        }
        return result;
    }

    private static void extractFlowFields(String flowDevName, Map<String, Set<String>> outFields) {
        try {
            String safeFlowName = String.escapeSingleQuotes(flowDevName);
            List<Object> flows = queryToolingApiRecords(
                'SELECT Id, Metadata FROM Flow WHERE Definition.DeveloperName = \'' + safeFlowName + '\' LIMIT 1'
            );
            if (flows.isEmpty()) return;

            Map<String, Object> flowRecord = (Map<String, Object>) flows[0];
            Object metadataObj = flowRecord.get('Metadata');
            if (metadataObj == null) return;

            Map<String, Object> flowMeta = (metadataObj instanceof Map<String, Object>)
                ? (Map<String, Object>) metadataObj
                : (Map<String, Object>) JSON.deserializeUntyped(JSON.serialize(metadataObj));

            extractFieldsFromFlowElements(flowMeta, 'recordCreates', outFields);
            extractFieldsFromFlowElements(flowMeta, 'recordUpdates', outFields);
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Could not extract flow fields for ' + flowDevName + ': ' + e.getMessage());
        }
    }

    private static void extractFieldsFromFlowElements(Map<String, Object> flowMeta, String elementKey, Map<String, Set<String>> outFields) {
        if (!flowMeta.containsKey(elementKey) || flowMeta.get(elementKey) == null) return;
        Object elementsObj = flowMeta.get(elementKey);
        List<Object> elements = elementsObj instanceof List<Object> ? (List<Object>) elementsObj : new List<Object>{ elementsObj };

        for (Object elem : elements) {
            Map<String, Object> element = (Map<String, Object>) elem;
            String objectName = element.containsKey('object') ? String.valueOf(element.get('object')) : null;
            if (String.isBlank(objectName)) continue;

            String objKey = objectName.toLowerCase();
            if (!outFields.containsKey(objKey)) outFields.put(objKey, new Set<String>());

            Object assignmentsObj = element.get('inputAssignments');
            if (assignmentsObj == null) assignmentsObj = element.get('fieldAssignments');
            if (assignmentsObj == null) continue;

            List<Object> assignments = assignmentsObj instanceof List<Object> ? (List<Object>) assignmentsObj : new List<Object>();
            for (Object a : assignments) {
                Map<String, Object> assign = (Map<String, Object>) a;
                String field = assign.containsKey('field') ? String.valueOf(assign.get('field')) : null;
                if (String.isNotBlank(field) && !field.contains('$')) {
                    if (field.contains('.')) field = field.substringAfter('.');
                    outFields.get(objKey).add(field);
                }
            }
        }
    }

    // ── 5b. Redundant permissions analysis ──

    private static List<Finding> analyzeRedundantPermissions(List<ObjectPermissionRow> actual) {
        List<Finding> findings = new List<Finding>();
        Map<String, Set<String>> objectToSources = new Map<String, Set<String>>();

        for (ObjectPermissionRow row : actual) {
            String key = row.objectName.toLowerCase();
            if (!objectToSources.containsKey(key)) {
                objectToSources.put(key, new Set<String>());
            }
            if (String.isNotBlank(row.sourceName)) {
                objectToSources.get(key).add(row.sourceName);
            }
        }

        for (String objKey : objectToSources.keySet()) {
            Set<String> sources = objectToSources.get(objKey);
            if (sources.size() > 1) {
                Finding f = new Finding();
                f.objectName = getObjectLabel(actual, objKey);
                f.findingType = 'RedundantPermission';
                f.severity = 'Info';
                f.description = 'Object ' + f.objectName + ' has permissions from multiple sources: ' + String.join(new List<String>(sources), ', ');
                f.sourceName = String.join(new List<String>(sources), ', ');
                f.recommendation = 'Consider consolidating permissions to a single Permission Set for easier maintenance.';
                findings.add(f);
            }
        }
        return findings;
    }

    // ── 5c. Record type access analysis ──

    private static List<Finding> analyzeRecordTypeAccess(List<ObjectPermissionRow> actual, List<RequiredPermission> required) {
        List<Finding> findings = new List<Finding>();
        Set<String> relevantObjects = new Set<String>();
        for (ObjectPermissionRow row : actual) {
            relevantObjects.add(row.objectName);
        }
        for (RequiredPermission rp : required) {
            if (!rp.objectName.startsWith('(')) {
                relevantObjects.add(rp.objectName);
            }
        }
        if (relevantObjects.isEmpty()) return findings;

        List<RecordType> recordTypes = [
            SELECT SobjectType, DeveloperName
            FROM RecordType
            WHERE IsActive = true
            AND SobjectType IN :relevantObjects
        ];

        Map<String, Integer> recordTypeCountByObject = new Map<String, Integer>();
        for (RecordType rt : recordTypes) {
            String obj = rt.SobjectType;
            Integer cnt = recordTypeCountByObject.get(obj);
            recordTypeCountByObject.put(obj, cnt == null ? 1 : cnt + 1);
        }

        for (String objName : recordTypeCountByObject.keySet()) {
            Integer cnt = recordTypeCountByObject.get(objName);
            if (cnt > 1 && actualObjectPermsContain(actual, objName.toLowerCase())) {
                Finding f = new Finding();
                f.objectName = objName;
                f.findingType = 'RecordTypeInfo';
                f.severity = 'Info';
                f.description = objName + ' has ' + cnt + ' record types. Ensure the agent has access to the required record type(s) in Object Settings.';
                f.sourceName = getSourcesForObject(actual, objName.toLowerCase());
                f.recommendation = 'Verify record type visibility in each Permission Set or Profile that grants ' + objName + ' access.';
                findings.add(f);
            }
        }
        return findings;
    }

    // ── 5d. Apex / invocable access analysis ──

    private static List<Finding> analyzeApexAccess(Id userId, List<PermissionSource> sources, String metadataJson) {
        List<Finding> findings = new List<Finding>();
        Set<String> requiredApexClasses = getRequiredApexClassesFromMetadata(metadataJson);
        if (requiredApexClasses.isEmpty()) return findings;

        Set<Id> permSetIds = new Set<Id>();
        for (PermissionSource src : sources) {
            permSetIds.add(Id.valueOf(src.sourceId));
        }
        if (permSetIds.isEmpty()) return findings;

        List<SetupEntityAccess> apexAccess = [
            SELECT SetupEntityId, ParentId
            FROM SetupEntityAccess
            WHERE ParentId IN :permSetIds
            AND SetupEntityType = 'ApexClass'
        ];

        Set<Id> accessibleApexIds = new Set<Id>();
        for (SetupEntityAccess sea : apexAccess) {
            accessibleApexIds.add(sea.SetupEntityId);
        }

        Set<String> accessibleClassNames = new Set<String>();
        if (!accessibleApexIds.isEmpty()) {
            for (ApexClass ac : [SELECT Id, Name FROM ApexClass WHERE Id IN :accessibleApexIds]) {
                accessibleClassNames.add(ac.Name.toLowerCase());
            }
        }

        for (String className : requiredApexClasses) {
            if (!accessibleClassNames.contains(className.toLowerCase())) {
                Finding f = new Finding();
                f.objectName = className;
                f.findingType = 'MissingApexAccess';
                f.severity = 'Warning';
                f.description = 'Agent action invokes Apex class ' + className + ' but the agent user may not have access to execute it.';
                f.sourceName = '';
                f.recommendation = 'Add Apex class ' + className + ' to the agent\'s Permission Set via Object Settings > Apex Class Access.';
                findings.add(f);
            }
        }
        return findings;
    }

    private static Set<String> getRequiredApexClassesFromMetadata(String metadataJson) {
        Set<String> result = new Set<String>();
        if (String.isBlank(metadataJson)) return result;

        Map<String, Object> metadata;
        try {
            metadata = (Map<String, Object>) JSON.deserializeUntyped(metadataJson);
        } catch (Exception e) {
            return result;
        }

        List<Object> actions = metadata.containsKey('actions') ? (List<Object>) metadata.get('actions') : new List<Object>();
        for (Object actionObj : actions) {
            Map<String, Object> action = (Map<String, Object>) actionObj;
            String description = action.containsKey('Description') ? String.valueOf(action.get('Description')) : '';
            String apexTarget = extractApexTarget(description);
            if (String.isNotBlank(apexTarget)) {
                result.add(apexTarget);
            }
        }

        extractApexFromFlows(metadata, result);
        return result;
    }

    private static String extractApexTarget(String description) {
        if (String.isBlank(description)) return null;
        Integer idx = description.indexOf('apex://');
        if (idx == -1) return null;
        String after = description.substring(idx + 7);
        String className = '';
        for (Integer i = 0; i < after.length(); i++) {
            String ch = after.substring(i, i + 1);
            if (ch == ' ' || ch == '.' || ch == ')' || ch == ',' || ch == ';') break;
            className += ch;
        }
        return String.isNotBlank(className) ? className : null;
    }

    private static void extractApexFromFlows(Map<String, Object> metadata, Set<String> outClasses) {
        List<Object> actions = metadata.containsKey('actions') ? (List<Object>) metadata.get('actions') : new List<Object>();
        for (Object actionObj : actions) {
            Map<String, Object> action = (Map<String, Object>) actionObj;
            String description = action.containsKey('Description') ? String.valueOf(action.get('Description')) : '';
            String flowTarget = extractFlowTarget(description);
            if (String.isBlank(flowTarget)) continue;

            try {
                String safeFlowName = String.escapeSingleQuotes(flowTarget);
                List<Object> flows = queryToolingApiRecords(
                    'SELECT Id, Metadata FROM Flow WHERE Definition.DeveloperName = \'' + safeFlowName + '\' LIMIT 1'
                );
                if (flows.isEmpty()) continue;

                Map<String, Object> flowRecord = (Map<String, Object>) flows[0];
                Object metadataObj = flowRecord.get('Metadata');
                if (metadataObj == null) continue;

                Map<String, Object> flowMeta = (metadataObj instanceof Map<String, Object>)
                    ? (Map<String, Object>) metadataObj
                    : (Map<String, Object>) JSON.deserializeUntyped(JSON.serialize(metadataObj));

                extractApexFromFlowMeta(flowMeta, outClasses);
            } catch (Exception e) {
                System.debug(LoggingLevel.WARN, 'Flow Apex extraction failed: ' + e.getMessage());
            }
        }
    }

    private static void extractApexFromFlowMeta(Map<String, Object> flowMeta, Set<String> outClasses) {
        List<String> elementKeys = new List<String>{ 'invocableActionCalls', 'apexActionCalls', 'actionCalls' };
        for (String key : elementKeys) {
            if (!flowMeta.containsKey(key) || flowMeta.get(key) == null) continue;
            Object elementsObj = flowMeta.get(key);
            List<Object> elements = elementsObj instanceof List<Object> ? (List<Object>) elementsObj : new List<Object>();
            for (Object elem : elements) {
                Map<String, Object> element = (Map<String, Object>) elem;
                String name = element.containsKey('name') ? String.valueOf(element.get('name')) : null;
                if (String.isNotBlank(name) && name.contains('.')) {
                    outClasses.add(name.substringBefore('.'));
                } else if (String.isNotBlank(name)) {
                    outClasses.add(name);
                }
            }
        }
    }

    // ── 6. Summary ──

    private static AnalysisSummary buildSummary(PermissionAnalysisResult result) {
        AnalysisSummary summary = new AnalysisSummary();

        Set<String> actualObjects = new Set<String>();
        for (ObjectPermissionRow row : result.actualPermissions) {
            actualObjects.add(row.objectName.toLowerCase());
        }
        summary.totalObjectPermissions = actualObjects.size();

        Set<String> requiredObjects = new Set<String>();
        for (RequiredPermission rp : result.requiredPermissions) {
            if (!rp.objectName.startsWith('(')) {
                requiredObjects.add(rp.objectName.toLowerCase());
            }
        }
        summary.requiredObjectCount = requiredObjects.size();

        summary.criticalCount = 0;
        summary.warningCount = 0;
        summary.infoCount = 0;

        for (Finding f : result.findings) {
            if (f.severity == 'Critical') summary.criticalCount++;
            else if (f.severity == 'Warning') summary.warningCount++;
            else summary.infoCount++;
        }

        summary.excessPermissionCount = summary.criticalCount + summary.warningCount;

        if (summary.criticalCount > 0) {
            summary.riskLevel = 'Critical';
        } else if (summary.warningCount > 3) {
            summary.riskLevel = 'High';
        } else if (summary.warningCount > 0) {
            summary.riskLevel = 'Medium';
        } else {
            summary.riskLevel = 'Low';
        }

        return summary;
    }

    // ── User search for manual override ──

    public static List<Map<String, String>> searchUsers(String searchTerm) {
        List<Map<String, String>> results = new List<Map<String, String>>();
        if (String.isBlank(searchTerm) || searchTerm.length() < 2) return results;

        String searchPattern = '%' + String.escapeSingleQuotes(searchTerm) + '%';
        List<User> users = [
            SELECT Id, Username, Name, Profile.Name
            FROM User
            WHERE IsActive = true
                AND (Username LIKE :searchPattern OR Name LIKE :searchPattern)
            ORDER BY Name
            LIMIT 20
        ];

        for (User u : users) {
            results.add(new Map<String, String>{
                'userId' => u.Id,
                'username' => u.Username,
                'name' => u.Name,
                'profileName' => u.Profile.Name
            });
        }

        return results;
    }

    // ── Update agent user ──

    public static void updateAgentUser(Id agentId, String username) {
        AFTC_Agent__c agent = new AFTC_Agent__c(Id = agentId, AgentUser__c = username);
        Database.update(agent, AccessLevel.USER_MODE);
    }

    // ── Tooling API helpers (reused pattern from AgentParserService) ──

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
            HttpRequest req = new HttpRequest();
            req.setEndpoint(URL.getOrgDomainUrl().toExternalForm()
                + TOOLING_API_BASE + EncodingUtil.urlEncode(query, 'UTF-8'));
            req.setMethod('GET');
            req.setHeader('Authorization', 'Bearer ' + getApiSessionId());
            req.setHeader('Content-Type', 'application/json');

            HttpResponse res = new Http().send(req);
            if (res.getStatusCode() != 200) {
                System.debug(LoggingLevel.WARN, 'Tooling API error: ' + res.getStatusCode() + ' ' + res.getBody());
                return new List<Object>();
            }

            Map<String, Object> result = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
            return result.get('records') != null
                ? (List<Object>) result.get('records') : new List<Object>();
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Tooling API query failed: ' + e.getMessage());
            return new List<Object>();
        }
    }

    // ── Sorting ──

    private class FindingSeverityComparator implements Comparator<Finding> {
        public Integer compare(Finding a, Finding b) {
            return severityRank(a.severity) - severityRank(b.severity);
        }

        private Integer severityRank(String severity) {
            if (severity == 'Critical') return 0;
            if (severity == 'Warning') return 1;
            return 2;
        }
    }
}
