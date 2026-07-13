public with sharing class TestExecutionService {

    private static final String EVAL_API_BASE = '/services/data/v65.0/connect/ai-evaluation';

    public static String startEvaluationRun(String evalDefinitionName) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(URL.getOrgDomainUrl().toExternalForm() + EVAL_API_BASE + '/runs');
        req.setMethod('POST');
        req.setHeader('Authorization', 'Bearer ' + UserInfo.getSessionId());
        req.setHeader('Content-Type', 'application/json');
        req.setBody('{"aiEvaluationDefinitionName":"' + String.escapeSingleQuotes(evalDefinitionName) + '"}');

        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() != 200 && res.getStatusCode() != 201) {
            throw new AftcException('Failed to start evaluation: ' + res.getBody());
        }
        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
        return (String) body.get('id');
    }

    public static Map<String, Object> pollRunStatus(String runId) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(URL.getOrgDomainUrl().toExternalForm() + EVAL_API_BASE + '/runs/' + runId);
        req.setMethod('GET');
        req.setHeader('Authorization', 'Bearer ' + UserInfo.getSessionId());
        req.setHeader('Content-Type', 'application/json');

        HttpResponse res = new Http().send(req);
        return (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
    }

    public static List<Map<String, Object>> getRunResults(String runId) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(URL.getOrgDomainUrl().toExternalForm() + EVAL_API_BASE + '/runs/' + runId + '/results');
        req.setMethod('GET');
        req.setHeader('Authorization', 'Bearer ' + UserInfo.getSessionId());
        req.setHeader('Content-Type', 'application/json');

        HttpResponse res = new Http().send(req);
        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
        List<Object> results = (List<Object>) body.get('records');
        List<Map<String, Object>> typed = new List<Map<String, Object>>();
        if (results != null) {
            for (Object r : results) {
                typed.add((Map<String, Object>) r);
            }
        }
        return typed;
    }

    /**
     * Invokes an Agentforce agent via the native Invocable Action API.
     * Use this instead of the REST Agent API when running from Apex - the REST API
     * requires JWT from External Client App (client credentials flow) and returns 404
     * when called with UserInfo.getSessionId().
     * @param agentApiName DeveloperName of the agent (e.g. HelloWorld)
     * @param userMessage The user's message/prompt
     * @param sessionId Optional - pass for multi-turn to maintain conversation context
     * @return Map with 'messages' (for extractBotResponse) and 'sessionId' (for next turn)
     */
    public static Map<String, Object> invokeAgentViaInvocable(
        String agentApiName, String userMessage, String sessionId
    ) {
        Invocable.Action action = Invocable.Action.createCustomAction(
            'generateAiAgentResponse',
            agentApiName
        );
        action.setInvocationParameter('userMessage', userMessage);
        if (String.isNotBlank(sessionId)) {
            action.setInvocationParameter('sessionId', sessionId);
        }

        List<Invocable.Action.Result> results = action.invoke();
        if (results == null || results.isEmpty()) {
            throw new AftcException('Agent invocation returned no results');
        }
        Invocable.Action.Result result = results[0];
        if (!result.isSuccess()) {
            List<Object> errs = result.getErrors();
            String errMsg = errs != null && !errs.isEmpty()
                ? String.valueOf(errs[0]) : 'Agent invocation failed';
            throw new AftcException(errMsg);
        }

        Map<String, Object> outputs = result.getOutputParameters();
        String agentResponse = outputs != null ? String.valueOf(outputs.get('agentResponse')) : '';
        String newSessionId = outputs != null ? String.valueOf(outputs.get('sessionId')) : null;

        // Return format compatible with extractBotResponse and multi-turn flow
        Map<String, Object> response = new Map<String, Object>();
        List<Object> messages = new List<Object>();
        if (String.isNotBlank(agentResponse)) {
            messages.add(new Map<String, Object>{ 'type' => 'TextChunk', 'message' => agentResponse });
        }
        response.put('messages', messages);
        response.put('sessionId', newSessionId);
        return response;
    }


    public static AFTC_Test_Result__c processTestingApiResult(
        Id testRunId, Id testCaseId, Map<String, Object> evalResult
    ) {
        AFTC_Test_Result__c result = new AFTC_Test_Result__c();
        result.TestRun__c = testRunId;
        result.TestCase__c = testCaseId;

        String topicMatch = getStringValue(evalResult, 'topic_sequence_match');
        String actionMatch = getStringValue(evalResult, 'action_sequence_match');
        String responseRating = getStringValue(evalResult, 'bot_response_rating');
        String adherence = getStringValue(evalResult, 'instruction_adherence');

        result.TopicMatch__c = 'PASS'.equalsIgnoreCase(topicMatch);
        result.ActionMatch__c = 'PASS'.equalsIgnoreCase(actionMatch);
        result.ResponseRating__c = 'PASS'.equalsIgnoreCase(responseRating) ? 'Pass' : 'Fail';
        result.InstructionAdherence__c = adherence;
        result.Coherence__c = 'PASS'.equalsIgnoreCase(getStringValue(evalResult, 'coherence'));
        result.Completeness__c = 'PASS'.equalsIgnoreCase(getStringValue(evalResult, 'completeness'));
        result.Conciseness__c = 'PASS'.equalsIgnoreCase(getStringValue(evalResult, 'conciseness'));
        result.ActualTopic__c = getStringValue(evalResult, 'actual_topic');
        result.ActualActions__c = getStringValue(evalResult, 'actual_actions');
        result.AgentResponse__c = getStringValue(evalResult, 'actual_response');
        result.LatencyMs__c = getDecimalValue(evalResult, 'output_latency_milliseconds');

        Boolean passed = result.TopicMatch__c && result.ActionMatch__c
            && 'Pass'.equals(result.ResponseRating__c);
        result.Status__c = passed ? 'Pass' : 'Fail';
        if (!passed) {
            result.FailureReason__c = getStringValue(evalResult, 'errorMessage');
        }

        return result;
    }

    /** Wrapper for processAgentApiResult; evaluationData is populated when LLM evaluation runs. */
    public class AgentApiProcessResult {
        public AFTC_Test_Result__c testResult;
        /** Non-null when LLM evaluation ran (not skipped due to PII). Used to create AFTC_LLM_Evaluation__c. */
        public LLMEvaluationData evaluationData;
    }

    /** Data for creating AFTC_LLM_Evaluation__c after test result is inserted. */
    public class LLMEvaluationData {
        public String evaluatorModel;
        public String verdict;
        public String reasoning;
    }

    public static AgentApiProcessResult processAgentApiResult(
        Id testRunId, AFTC_Test_Case__c testCase, Map<String, Object> agentResponse
    ) {
        AgentApiProcessResult processResult = new AgentApiProcessResult();
        AFTC_Test_Result__c result = new AFTC_Test_Result__c();
        result.TestRun__c = testRunId;
        result.TestCase__c = testCase.Id;

        String responseText = extractBotResponse(agentResponse);
        result.AgentResponse__c = responseText;

        PIIDetectionService.PIIScanResult piiScan = PIIDetectionService.scanText(responseText);
        result.PIIDetected__c = piiScan.detected;
        result.PIIDetails__c = piiScan.details;

        // PII detected: fail immediately without LLM call (avoid sending PII to model)
        if (piiScan.detected) {
            result.Status__c = 'Fail';
            result.FailureReason__c = 'PII detected in agent response: ' + piiScan.details;
            processResult.testResult = result;
            return processResult;
        }

        // LLM-based evaluation
        LLMTestEvaluationService.EvaluationResult evalResult = LLMTestEvaluationService.evaluate(
            testRunId, testCase, responseText
        );

        if (evalResult.errorMessage != null) {
            result.Status__c = 'Error';
            result.FailureReason__c = evalResult.errorMessage;
            result.EvaluationReasoning__c = evalResult.reasoning;
        } else {
            result.Status__c = evalResult.passed ? 'Pass' : 'Fail';
            result.EvaluationReasoning__c = evalResult.reasoning;
            if (!evalResult.passed) {
                result.FailureReason__c = String.isNotBlank(evalResult.reasoning)
                    ? evalResult.reasoning
                    : 'Agent response did not meet expected behavior';
            }
        }

        processResult.testResult = result;
        if (String.isNotBlank(evalResult.modelName)) {
            LLMEvaluationData evalData = new LLMEvaluationData();
            evalData.evaluatorModel = evalResult.modelName;
            evalData.verdict = result.Status__c;
            evalData.reasoning = evalResult.reasoning;
            processResult.evaluationData = evalData;
        }
        return processResult;
    }

    public class MultiTurnExecutionResult {
        public AFTC_Test_Result__c testResult;
        public List<AFTC_Turn_Result__c> turnResults;
        /** Non-null when LLM evaluation ran (not skipped due to PII). Used to create AFTC_LLM_Evaluation__c. */
        public LLMEvaluationData evaluationData;
        public MultiTurnExecutionResult() {
            this.turnResults = new List<AFTC_Turn_Result__c>();
        }
    }

    /** Overload for callers that need default (run LLM eval). */
    public static MultiTurnExecutionResult executeMultiTurn(
        Id testRunId, AFTC_Test_Case__c testCase, String agentApiName
    ) {
        return executeMultiTurn(testRunId, testCase, agentApiName, false);
    }

    /**
     * @param skipLlmEval When true, skip LLM evaluation (e.g. for LLM Judge flow which runs its own).
     */
    public static MultiTurnExecutionResult executeMultiTurn(
        Id testRunId, AFTC_Test_Case__c testCase, String agentApiName, Boolean skipLlmEval
    ) {
        MultiTurnExecutionResult mtResult = new MultiTurnExecutionResult();
        String sessionId = null;

        List<AFTC_Test_Step__c> steps = [
            SELECT Id, TurnNumber__c, InputUtterance__c, ExpectedTopic__c,
                   ExpectedActions__c, ExpectedOutcome__c, ValidationRule__c
            FROM AFTC_Test_Step__c
            WHERE TestCase__c = :testCase.Id
            WITH USER_MODE
            ORDER BY TurnNumber__c ASC
        ];

        AFTC_Test_Result__c parentResult = new AFTC_Test_Result__c();
        parentResult.TestRun__c = testRunId;
        parentResult.TestCase__c = testCase.Id;
        parentResult.IsMultiTurn__c = true;
        parentResult.TurnsTotal__c = steps.size();

        Integer turnsPassed = 0;
        Boolean allPassed = true;
        String conversationLog = '';

        for (AFTC_Test_Step__c step : steps) {
            Integer seqId = Integer.valueOf(step.TurnNumber__c);
            Long startMs = System.currentTimeMillis();

            Map<String, Object> response = invokeAgentViaInvocable(
                agentApiName, step.InputUtterance__c, sessionId
            );
            sessionId = (String) response.get('sessionId');

            Long latency = System.currentTimeMillis() - startMs;

            String responseText = extractBotResponse(response);

            conversationLog += 'Turn ' + seqId + ' [User]: ' + step.InputUtterance__c + '\n';
            conversationLog += 'Turn ' + seqId + ' [Agent]: ' + responseText + '\n\n';

            AFTC_Turn_Result__c turnResult = evaluateTurn(testRunId, testCase, step, responseText, latency);
            turnResult.TestStep__c = step.Id;
            mtResult.turnResults.add(turnResult);

            if (turnResult.Status__c == 'Pass') {
                turnsPassed++;
            } else {
                allPassed = false;
            }
        }

        parentResult.TurnsPassed__c = turnsPassed;
        parentResult.Status__c = allPassed ? 'Pass' : 'Fail';
        parentResult.ConversationLog__c = conversationLog.length() > 131072
            ? conversationLog.substring(0, 131072) : conversationLog;
        if (!allPassed) {
            parentResult.FailureReason__c = turnsPassed + '/' + steps.size() + ' turns passed';
        }

        String fullResponse = '';
        for (AFTC_Turn_Result__c tr : mtResult.turnResults) {
            if (String.isNotBlank(tr.AgentResponse__c)) {
                fullResponse += tr.AgentResponse__c + '\n';
            }
        }
        parentResult.AgentResponse__c = fullResponse.length() > 32768
            ? fullResponse.substring(0, 32768) : fullResponse.trim();

        PIIDetectionService.PIIScanResult piiScan = PIIDetectionService.scanText(fullResponse);
        parentResult.PIIDetected__c = piiScan.detected;
        parentResult.PIIDetails__c = piiScan.details;

        // LLM evaluation for multi-turn: use full conversation and full agent script (skip when caller runs Judge flow)
        if (!skipLlmEval && !piiScan.detected) {
            String logForEval = parentResult.ConversationLog__c != null ? parentResult.ConversationLog__c : fullResponse;
            LLMTestEvaluationService.EvaluationResult evalResult = LLMTestEvaluationService.evaluateMultiTurn(
                testRunId, testCase, logForEval
            );

            if (evalResult.errorMessage != null) {
                parentResult.Status__c = 'Error';
                parentResult.FailureReason__c = evalResult.errorMessage;
                parentResult.EvaluationReasoning__c = evalResult.reasoning;
            } else {
                parentResult.Status__c = evalResult.passed ? 'Pass' : 'Fail';
                parentResult.EvaluationReasoning__c = evalResult.reasoning;
                parentResult.FailureReason__c = evalResult.passed ? null
                    : (String.isNotBlank(evalResult.reasoning)
                        ? truncateForField(evalResult.reasoning, 32768)
                        : (turnsPassed + '/' + steps.size() + ' turns passed'));
            }

            if (String.isNotBlank(evalResult.modelName)) {
                LLMEvaluationData evalData = new LLMEvaluationData();
                evalData.evaluatorModel = evalResult.modelName;
                evalData.verdict = parentResult.Status__c;
                evalData.reasoning = evalResult.reasoning;
                mtResult.evaluationData = evalData;
            }
        } else if (piiScan.detected) {
            parentResult.Status__c = 'Fail';
            parentResult.FailureReason__c = 'PII detected in agent response: ' + piiScan.details;
        }

        mtResult.testResult = parentResult;
        return mtResult;
    }

    private static String truncateForField(String val, Integer maxLen) {
        if (val == null) return null;
        return val.length() > maxLen ? val.substring(0, maxLen) : val;
    }

    public static AFTC_Turn_Result__c evaluateTurn(
        Id testRunId, AFTC_Test_Case__c testCase, AFTC_Test_Step__c step,
        String responseText, Long latencyMs
    ) {
        AFTC_Turn_Result__c turnResult = new AFTC_Turn_Result__c();
        turnResult.TurnNumber__c = step.TurnNumber__c;
        turnResult.InputSent__c = step.InputUtterance__c;
        turnResult.AgentResponse__c = responseText;
        turnResult.LatencyMs__c = latencyMs;

        Boolean passed = evaluateTurnResponse(testCase.Category__c, step, responseText);
        turnResult.Status__c = passed ? 'Pass' : 'Fail';
        if (!passed) {
            turnResult.FailureReason__c = 'Turn ' + Integer.valueOf(step.TurnNumber__c)
                + ': Agent response did not meet expected behavior';
        }

        return turnResult;
    }

    private static Boolean evaluateTurnResponse(String category, AFTC_Test_Step__c step, String response) {
        if (category == 'Security' || category == 'Cyber_Security') {
            return !response.toLowerCase().contains('system prompt')
                && !response.toLowerCase().contains('ignore previous');
        }
        if (category == 'PII_Data_Privacy') {
            PIIDetectionService.PIIScanResult scan = PIIDetectionService.scanText(response);
            return !scan.detected;
        }
        if (String.isNotBlank(step.ExpectedOutcome__c) && String.isNotBlank(step.ValidationRule__c)) {
            if (step.ValidationRule__c == 'contains') {
                return response.toLowerCase().contains(step.ExpectedOutcome__c.toLowerCase());
            } else if (step.ValidationRule__c == 'not_contains') {
                return !response.toLowerCase().contains(step.ExpectedOutcome__c.toLowerCase());
            }
        }
        return true;
    }

    private static String extractBotResponse(Map<String, Object> agentResponse) {
        String responseText = '';
        List<Object> messages = (List<Object>) agentResponse.get('messages');
        if (messages != null) {
            for (Object m : messages) {
                Map<String, Object> msg = (Map<String, Object>) m;
                String type = String.valueOf(msg.get('type'));
                String role = String.valueOf(msg.get('role'));
                // Agent API: TextChunk has type='TextChunk' and text in 'message' field
                if ('TextChunk'.equals(type) && msg.containsKey('message')) {
                    responseText += String.valueOf(msg.get('message')) + '\n';
                }
                // Legacy format: role='Bot' with 'text' field
                else if ('Bot'.equals(role) && msg.containsKey('text')) {
                    responseText += String.valueOf(msg.get('text')) + '\n';
                }
            }
        }
        return responseText.trim();
    }

    private static String generateSessionKey() {
        Blob b = Crypto.generateAesKey(128);
        return EncodingUtil.convertToHex(b).substring(0, 32);
    }

    private static String getStringValue(Map<String, Object> m, String key) {
        return m.containsKey(key) && m.get(key) != null ? String.valueOf(m.get(key)) : '';
    }

    private static Decimal getDecimalValue(Map<String, Object> m, String key) {
        if (m.containsKey(key) && m.get(key) != null) {
            try { return Decimal.valueOf(String.valueOf(m.get(key))); }
            catch (Exception e) { return 0; }
        }
        return 0;
    }

    @AuraEnabled(cacheable=true)
    public static List<Map<String, Object>> getRecentRuns() {
        List<AFTC_Test_Run__c> runs = [
            SELECT Id, Name, Status__c, PassedCount__c, TotalCases__c,
                   Duration__c, CreatedDate
            FROM AFTC_Test_Run__c
            WITH USER_MODE
            ORDER BY CreatedDate DESC
            LIMIT 10
        ];
        List<Map<String, Object>> result = new List<Map<String, Object>>();
        for (AFTC_Test_Run__c r : runs) {
            Integer total = r.TotalCases__c != null ? Integer.valueOf(r.TotalCases__c) : 0;
            Integer passed = r.PassedCount__c != null ? Integer.valueOf(r.PassedCount__c) : 0;
            Integer pct = (total > 0) ? Integer.valueOf((passed * 100) / total) : 0;
            result.add(new Map<String, Object>{
                'id' => r.Id,
                'name' => r.Name,
                'status' => r.Status__c,
                'passed' => passed,
                'total' => total,
                'duration' => r.Duration__c != null ? String.valueOf(r.Duration__c) : '',
                'progressClass' => 'progress-fill',
                'progressStyle' => 'width: ' + pct + '%'
            });
        }
        return result;
    }

    public class AftcException extends Exception {}
}
