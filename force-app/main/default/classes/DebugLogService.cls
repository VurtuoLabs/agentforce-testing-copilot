public with sharing class DebugLogService {

    private static final String TOOLING_API_BASE = '/services/data/v65.0/tooling';

    private static String getApiSessionId() {
        try {
            return Page.AftcSessionId.getContent().toString().trim();
        } catch (Exception e) {
            return UserInfo.getSessionId();
        }
    }

    public static List<Map<String, Object>> captureRecentLogs(Integer limitCount) {
        String query = 'SELECT Id, LogLength, Operation, Status, StartTime, LogUserId, DurationMilliseconds '
            + 'FROM ApexLog ORDER BY StartTime DESC LIMIT ' + limitCount;

        HttpRequest req = new HttpRequest();
        req.setEndpoint(URL.getOrgDomainUrl().toExternalForm()
            + TOOLING_API_BASE + '/query/?q=' + EncodingUtil.urlEncode(query, 'UTF-8'));
        req.setMethod('GET');
        req.setHeader('Authorization', 'Bearer ' + getApiSessionId());
        req.setHeader('Content-Type', 'application/json');

        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() != 200) {
            throw new AftcException('Failed to query debug logs: ' + res.getBody());
        }

        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
        List<Object> records = (List<Object>) body.get('records');
        List<Map<String, Object>> logs = new List<Map<String, Object>>();
        if (records != null) {
            for (Object r : records) {
                logs.add((Map<String, Object>) r);
            }
        }
        return enrichLogsWithUserNames(logs);
    }

    private static List<Map<String, Object>> enrichLogsWithUserNames(List<Map<String, Object>> logs) {
        Set<String> userIds = new Set<String>();
        for (Map<String, Object> log : logs) {
            Object uid = log.get('LogUserId');
            if (uid != null && String.isNotBlank(String.valueOf(uid))) {
                userIds.add(String.valueOf(uid));
            }
        }
        Map<String, String> userIdToName = new Map<String, String>();
        if (!userIds.isEmpty()) {
            for (User u : [SELECT Id, Name FROM User WHERE Id IN :userIds WITH USER_MODE]) {
                userIdToName.put(u.Id, u.Name);
            }
        }
        for (Map<String, Object> log : logs) {
            String uid = log.get('LogUserId') != null ? String.valueOf(log.get('LogUserId')) : null;
            log.put('LogUserName', uid != null && userIdToName.containsKey(uid) ? userIdToName.get(uid) : uid);
        }
        return logs;
    }

    public static LogMetadata getApexLogMetadata(String logId) {
        String query = 'SELECT Id, LogLength, Operation, Status, StartTime, LogUserId, DurationMilliseconds '
            + 'FROM ApexLog WHERE Id = \'' + String.escapeSingleQuotes(logId) + '\' LIMIT 1';

        HttpRequest req = new HttpRequest();
        req.setEndpoint(URL.getOrgDomainUrl().toExternalForm()
            + TOOLING_API_BASE + '/query/?q=' + EncodingUtil.urlEncode(query, 'UTF-8'));
        req.setMethod('GET');
        req.setHeader('Authorization', 'Bearer ' + getApiSessionId());
        req.setHeader('Content-Type', 'application/json');

        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() != 200) return null;

        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
        List<Object> records = (List<Object>) body.get('records');
        if (records == null || records.isEmpty()) return null;

        Map<String, Object> rec = (Map<String, Object>) records[0];
        LogMetadata meta = new LogMetadata();
        meta.source = 'apex';
        meta.operation = (String) rec.get('Operation');
        meta.status = (String) rec.get('Status');
        meta.logLength = toIntegerSafe(rec.get('LogLength'));
        meta.durationMs = toIntegerSafe(rec.get('DurationMilliseconds'));

        Object startTime = rec.get('StartTime');
        meta.capturedAt = startTime != null ? String.valueOf(startTime) : null;

        String uid = rec.get('LogUserId') != null ? String.valueOf(rec.get('LogUserId')) : null;
        if (String.isNotBlank(uid)) {
            List<User> users = [SELECT Name FROM User WHERE Id = :uid WITH USER_MODE LIMIT 1];
            meta.capturedBy = !users.isEmpty() ? users[0].Name : uid;
        } else {
            meta.capturedBy = null;
        }
        return meta;
    }

    public static String getLogBody(String logId) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(URL.getOrgDomainUrl().toExternalForm()
            + TOOLING_API_BASE + '/sobjects/ApexLog/' + logId + '/Body/');
        req.setMethod('GET');
        req.setHeader('Authorization', 'Bearer ' + getApiSessionId());

        HttpResponse res = new Http().send(req);
        return res.getBody();
    }

    public static List<LogEntry> parseLog(String logBody) {
        List<LogEntry> entries = new List<LogEntry>();
        if (String.isBlank(logBody)) return entries;

        for (String line : logBody.split('\n')) {
            LogEntry entry = parseLine(line);
            if (entry != null) {
                entries.add(entry);
            }
        }
        return entries;
    }

    public static List<CallTreeNode> buildCallTree(String logBody) {
        List<CallTreeNode> roots = new List<CallTreeNode>();
        if (String.isBlank(logBody)) return roots;

        List<CallTreeNode> stack = new List<CallTreeNode>();
        List<Long> entryElapsedStack = new List<Long>();
        for (String line : logBody.split('\n')) {
            if (String.isBlank(line)) continue;
            String normalized = line.replace('&#124;', '|');
            List<String> parts = normalized.split('\\|');
            if (parts.size() < 2) continue;

            String evt = parts[1];
            String timestamp = parts[0].trim();
            String payload = parts.size() > 2 ? parts[parts.size() - 1].trim() : '';
            Long elapsed = parseElapsedMicros(timestamp);

            if (evt == 'CODE_UNIT_STARTED') {
                CallTreeNode node = new CallTreeNode();
                node.name = String.isNotBlank(payload) ? payload : 'CODE_UNIT';
                node.timestamp = timestamp;
                node.eventType = 'code_unit';
                node.children = new List<CallTreeNode>();
                if (stack.isEmpty()) {
                    roots.add(node);
                } else {
                    stack[stack.size() - 1].children.add(node);
                }
                stack.add(node);
                entryElapsedStack.add(elapsed != null ? elapsed : 0L);
            } else if (evt == 'CODE_UNIT_FINISHED') {
                if (!stack.isEmpty()) {
                    CallTreeNode node = stack.remove(stack.size() - 1);
                    Long entryElapsed = entryElapsedStack.isEmpty() ? null : entryElapsedStack.remove(entryElapsedStack.size() - 1);
                    if (entryElapsed != null && elapsed != null) {
                        node.duration = formatDuration(elapsed - entryElapsed);
                    }
                }
            } else if (evt == 'METHOD_ENTRY' || evt == 'SYSTEM_METHOD_ENTRY'
                    || evt == 'CONSTRUCTOR_ENTRY' || evt == 'SYSTEM_CONSTRUCTOR_ENTRY') {
                String name = extractCallName(payload, parts);
                if (String.isBlank(name)) continue;
                CallTreeNode node = new CallTreeNode();
                node.name = name;
                node.timestamp = timestamp;
                node.eventType = evt.startsWith('SYSTEM_') ? 'system' : 'method';
                node.lineNumber = extractLineNumber(parts);
                node.children = new List<CallTreeNode>();
                if (stack.isEmpty()) {
                    roots.add(node);
                    stack.add(node);
                } else {
                    stack[stack.size() - 1].children.add(node);
                    stack.add(node);
                }
                entryElapsedStack.add(elapsed != null ? elapsed : 0L);
            } else if (evt == 'METHOD_EXIT' || evt == 'SYSTEM_METHOD_EXIT'
                    || evt == 'CONSTRUCTOR_EXIT' || evt == 'SYSTEM_CONSTRUCTOR_EXIT') {
                if (!stack.isEmpty()) {
                    CallTreeNode node = stack.remove(stack.size() - 1);
                    Long entryElapsed = entryElapsedStack.isEmpty() ? null : entryElapsedStack.remove(entryElapsedStack.size() - 1);
                    if (entryElapsed != null && elapsed != null) {
                        node.duration = formatDuration(elapsed - entryElapsed);
                    }
                }
            } else if (evt == 'SOQL_EXECUTE_BEGIN') {
                String query = payload.length() > 120 ? payload.substring(0, 117) + '...' : payload;
                addLeafNode(stack, roots, 'SOQL', query, timestamp, 'soql');
            } else if (evt == 'CALLOUT_REQUEST') {
                String endpoint = extractCalloutEndpoint(payload);
                String detail = String.isNotBlank(endpoint) ? endpoint : payload;
                addLeafNode(stack, roots, 'CALLOUT', detail, timestamp, 'callout');
            } else if (evt == 'DML_BEGIN') {
                String dml = payload.length() > 80 ? payload.substring(0, 77) + '...' : payload;
                addLeafNode(stack, roots, 'DML', dml, timestamp, 'dml');
            } else if (evt == 'EXCEPTION_THROWN' || evt == 'FATAL_ERROR') {
                addLeafNode(stack, roots, evt == 'FATAL_ERROR' ? 'FATAL_ERROR' : 'EXCEPTION', payload, timestamp, 'error');
            }
        }
        return roots;
    }

    private static String extractCallName(String payload, List<String> parts) {
        if (String.isNotBlank(payload)) return payload;
        if (parts.size() >= 4) return parts[3];
        if (parts.size() >= 3) return parts[2];
        return null;
    }

    private static Long parseElapsedMicros(String timestamp) {
        if (String.isBlank(timestamp)) return null;
        Matcher m = Pattern.compile('\\((\\d+)\\)').matcher(timestamp);
        return m.find() ? Long.valueOf(m.group(1)) : null;
    }

    private static String formatDuration(Long deltaMicros) {
        if (deltaMicros == null || deltaMicros < 0) return null;
        if (deltaMicros >= 1000) return String.valueOf(deltaMicros / 1000) + ' ms';
        return String.valueOf(deltaMicros) + ' μs';
    }

    private static String extractLineNumber(List<String> parts) {
        if (parts.size() < 3) return null;
        String s = parts[2].trim();
        if (s.startsWith('[') && s.endsWith(']')) {
            return s.substring(1, s.length() - 1);
        }
        return null;
    }

    private static String extractCalloutEndpoint(String payload) {
        if (String.isBlank(payload)) return null;
        Integer idx = payload.indexOf('Endpoint=');
        if (idx < 0) return null;
        Integer start = idx + 9;
        Integer endIdx = payload.indexOf(',', start);
        if (endIdx < 0) endIdx = payload.indexOf(']', start);
        return endIdx > start ? payload.substring(start, endIdx).trim() : payload.substring(start);
    }

    private static CallTreeNode addLeafNode(List<CallTreeNode> stack, List<CallTreeNode> roots,
            String name, String detail, String timestamp, String eventType) {
        CallTreeNode node = new CallTreeNode();
        node.name = name;
        node.detail = String.isNotBlank(detail) ? detail : null;
        node.timestamp = timestamp;
        node.eventType = eventType;
        node.children = new List<CallTreeNode>();
        if (stack.isEmpty()) {
            roots.add(node);
        } else {
            stack[stack.size() - 1].children.add(node);
        }
        return node;
    }

    public class CallTreeNode {
        @AuraEnabled public String name;
        @AuraEnabled public String timestamp;
        @AuraEnabled public String duration;
        @AuraEnabled public String eventType;
        @AuraEnabled public String lineNumber;
        @AuraEnabled public String detail;
        @AuraEnabled public List<CallTreeNode> children;
    }

    private static Integer toIntegerSafe(Object val) {
        if (val == null) return null;
        if (val instanceof Decimal) return ((Decimal) val).intValue();
        if (val instanceof Integer) return (Integer) val;
        if (val instanceof String) {
            String s = ((String) val).trim();
            if (String.isBlank(s)) return null;
            try {
                return Integer.valueOf(s);
            } catch (TypeException e) {
                return null;
            }
        }
        return null;
    }

    private static LogEntry parseLine(String line) {
        if (String.isBlank(line) || line.length() < 20) return null;

        LogEntry entry = new LogEntry();
        entry.raw = line;
        entry.source = 'apex';

        if (line.contains('|USER_DEBUG|')) {
            entry.level = 'debug';
            entry.category = 'USER_DEBUG';
        } else if (line.contains('|FATAL_ERROR|')) {
            entry.level = 'error';
            entry.category = 'FATAL_ERROR';
        } else if (line.contains('|EXCEPTION_THROWN|')) {
            entry.level = 'error';
            entry.category = 'EXCEPTION';
        } else if (line.contains('|FLOW_') || line.contains('|WF_')) {
            entry.level = 'info';
            entry.category = 'FLOW';
        } else if (line.contains('|CALLOUT_')) {
            entry.level = 'info';
            entry.category = 'CALLOUT';
        } else if (line.contains('|DML_')) {
            entry.level = 'debug';
            entry.category = 'DML';
        } else if (line.contains('|SOQL_')) {
            entry.level = 'debug';
            entry.category = 'SOQL';
        } else {
            entry.level = 'info';
            entry.category = 'SYSTEM';
        }

        if (line.length() >= 13) {
            entry.timestamp = line.substring(0, 13);
        }

        List<String> parts = line.split('\\|');
        entry.message = parts.size() > 1 ? parts[parts.size() - 1].trim() : line;

        return entry;
    }

    public static AgentEventLogResult queryAgentEventLogs(Integer limitCount, String conversationDefinitionId) {
        String query = 'SELECT Id, CreatedDate, EventDateTime, EventTimestamp, '
            + 'ConversationDefinitionId, DialogDefinitionId, ParentId, '
            + 'LogType, LogLevel, EventLabel, EventTargetType, EventTarget, '
            + 'StepType, ChannelType, Language, ConversationTurn, '
            + 'EventDetails, Duration, User, Action, Planner, NumTokens, IsSuccessful '
            + 'FROM ConversationDefinitionEventLog';

        if (String.isNotBlank(conversationDefinitionId)) {
            query += ' WHERE ConversationDefinitionId = \''
                + String.escapeSingleQuotes(conversationDefinitionId) + '\'';
        }
        query += ' ORDER BY EventDateTime DESC LIMIT ' + limitCount;

        List<SObject> records = Database.query(query);
        List<LogEntry> entries = new List<LogEntry>();
        Datetime firstEventDt = null;
        Datetime lastEventDt = null;
        String firstUser = null;

        for (SObject rec : records) {
            LogEntry entry = new LogEntry();
            entry.source = 'agent_event';

            Datetime eventDt = (Datetime) rec.get('EventDateTime');
            entry.timestamp = eventDt != null ? eventDt.format('HH:mm:ss.SSS') : '';

            if (eventDt != null) {
                if (firstEventDt == null || eventDt > firstEventDt) firstEventDt = eventDt;  /* most recent */
                if (lastEventDt == null || eventDt < lastEventDt) lastEventDt = eventDt;    /* oldest */
            }
            if (firstUser == null) {
                Object u = rec.get('User');
                firstUser = u != null ? String.valueOf(u) : null;
            }

            String logLevel = (String) rec.get('LogLevel');
            if (logLevel != null) {
                logLevel = logLevel.toLowerCase();
            }
            if (logLevel == 'error') {
                entry.level = 'error';
            } else if (logLevel == 'warn' || logLevel == 'warning') {
                entry.level = 'warn';
            } else if (logLevel == 'debug') {
                entry.level = 'debug';
            } else {
                entry.level = 'info';
            }

            entry.category = (String) rec.get('LogType');
            String eventLabel = (String) rec.get('EventLabel');
            String eventTarget = (String) rec.get('EventTarget');
            entry.message = (eventLabel != null ? eventLabel : '')
                + (eventTarget != null ? ' - ' + eventTarget : '');

            entry.raw = JSON.serialize(rec);
            entry.eventDetails = (String) rec.get('EventDetails');
            entry.action = (String) rec.get('Action');
            entry.planner = (String) rec.get('Planner');
            entry.numTokens = toIntegerSafe(rec.get('NumTokens'));
            entry.isSuccessful = (Boolean) rec.get('IsSuccessful');
            entry.stepType = (String) rec.get('StepType');
            entry.eventTargetType = (String) rec.get('EventTargetType');
            entry.conversationTurn = toIntegerSafe(rec.get('ConversationTurn'));
            entry.duration = toIntegerSafe(rec.get('Duration'));
            entry.userId = rec.get('User') != null ? String.valueOf(rec.get('User')) : null;

            entries.add(entry);
        }

        AgentEventLogResult result = new AgentEventLogResult();
        result.entries = entries;
        result.metadata = new LogMetadata();
        result.metadata.source = 'agent_event';
        result.metadata.eventCount = entries.size();
        result.metadata.firstEventDate = lastEventDt != null ? lastEventDt.format() : null;  /* range start (oldest) */
        result.metadata.lastEventDate = firstEventDt != null ? firstEventDt.format() : null; /* range end (most recent) */
        if (String.isNotBlank(firstUser)) {
            List<User> users = [SELECT Name FROM User WHERE Id = :firstUser WITH USER_MODE LIMIT 1];
            result.metadata.capturedBy = !users.isEmpty() ? users[0].Name : firstUser;
        } else {
            result.metadata.capturedBy = null;
        }
        return result;
    }

    public static AnalysisResult analyzeLog(String logBody, String modelName) {
        if (String.isBlank(modelName)) {
            modelName = 'sfdc_ai__DefaultGPT4Omni';
        }

        String prompt = 'Analyze the following Salesforce debug/event log and provide:\n'
            + '1. **Critical Finding**: The single most important issue found\n'
            + '2. **Root Cause**: Why this issue occurred\n'
            + '3. **Recommendations**: Specific actionable steps to fix the issue (as a bullet list)\n\n'
            + 'Log content:\n' + (logBody.length() > 15000 ? logBody.substring(0, 15000) : logBody);

        try {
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
            request.modelName = modelName;

            aiplatform.ModelsAPI modelsAPI = new aiplatform.ModelsAPI();
            aiplatform.ModelsAPI.createChatGenerations_Response response =
                modelsAPI.createChatGenerations(request);
            if (response.Code200 != null && response.Code200.generationDetails != null
                    && response.Code200.generationDetails.generations != null
                    && !response.Code200.generationDetails.generations.isEmpty()) {
                String content = response.Code200.generationDetails.generations[0].content;
                return parseAnalysisResponse(content);
            }
        } catch (Exception e) {
            AnalysisResult result = new AnalysisResult();
            result.criticalFinding = 'Automated analysis unavailable: ' + e.getMessage();
            result.rootCause = '';
            result.recommendations = '';
            return result;
        }

        AnalysisResult result = new AnalysisResult();
        result.criticalFinding = 'Analysis pending';
        result.rootCause = '';
        result.recommendations = '';
        return result;
    }

    private static AnalysisResult parseAnalysisResponse(String content) {
        AnalysisResult result = new AnalysisResult();
        result.fullContent = content;

        Integer cfIdx = content.indexOf('Critical Finding');
        Integer rcIdx = content.indexOf('Root Cause');
        Integer recIdx = content.indexOf('Recommendation');

        if (cfIdx >= 0 && rcIdx >= 0) {
            result.criticalFinding = content.substring(cfIdx, rcIdx).replaceFirst('(?i)\\*{0,2}Critical Finding\\*{0,2}[:\\s]*', '').trim();
        } else if (cfIdx >= 0) {
            result.criticalFinding = content.substring(cfIdx).replaceFirst('(?i)\\*{0,2}Critical Finding\\*{0,2}[:\\s]*', '').trim();
        }

        if (rcIdx >= 0 && recIdx >= 0) {
            result.rootCause = content.substring(rcIdx, recIdx).replaceFirst('(?i)\\*{0,2}Root Cause\\*{0,2}[:\\s]*', '').trim();
        } else if (rcIdx >= 0) {
            result.rootCause = content.substring(rcIdx).replaceFirst('(?i)\\*{0,2}Root Cause\\*{0,2}[:\\s]*', '').trim();
        }

        if (recIdx >= 0) {
            result.recommendations = content.substring(recIdx).replaceFirst('(?i)\\*{0,2}Recommendations?\\*{0,2}[:\\s]*', '').trim();
        }

        if (String.isBlank(result.criticalFinding) && String.isBlank(result.rootCause)) {
            result.criticalFinding = content;
        }

        return result;
    }

    public class LogEntry {
        @AuraEnabled public String timestamp;
        @AuraEnabled public String level;
        @AuraEnabled public String category;
        @AuraEnabled public String message;
        @AuraEnabled public String raw;
        @AuraEnabled public String source;
        @AuraEnabled public String eventDetails;
        @AuraEnabled public String action;
        @AuraEnabled public String planner;
        @AuraEnabled public Integer numTokens;
        @AuraEnabled public Boolean isSuccessful;
        @AuraEnabled public String stepType;
        @AuraEnabled public String eventTargetType;
        @AuraEnabled public Integer conversationTurn;
        @AuraEnabled public Integer duration;
        @AuraEnabled public String userId;
    }

    public class LogMetadata {
        @AuraEnabled public String source;
        @AuraEnabled public String capturedBy;
        @AuraEnabled public String capturedAt;
        @AuraEnabled public String operation;
        @AuraEnabled public String status;
        @AuraEnabled public Integer logLength;
        @AuraEnabled public Integer durationMs;
        @AuraEnabled public Integer eventCount;
        @AuraEnabled public String firstEventDate;
        @AuraEnabled public String lastEventDate;
    }

    public class AgentEventLogResult {
        @AuraEnabled public List<LogEntry> entries;
        @AuraEnabled public LogMetadata metadata;
    }

    public class AnalysisResult {
        @AuraEnabled public String criticalFinding;
        @AuraEnabled public String rootCause;
        @AuraEnabled public String recommendations;
        @AuraEnabled public String fullContent;
    }

    public class AftcException extends Exception {}
}
