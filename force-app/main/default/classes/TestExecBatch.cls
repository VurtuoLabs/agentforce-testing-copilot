public with sharing class TestExecBatch implements Database.Batchable<SObject>, Database.AllowsCallouts, Database.Stateful {

    private final Id testRunId;
    private final String executionMode;
    private Integer passedCount = 0;
    private Integer failedCount = 0;
    private Integer skippedCount = 0;
    private Integer completedCount = 0;

    public TestExecBatch(Id testRunId, String executionMode) {
        this.testRunId = testRunId;
        this.executionMode = executionMode;
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        AFTC_Test_Run__c run = [
            SELECT TestSuite__c FROM AFTC_Test_Run__c
            WHERE Id = :testRunId WITH USER_MODE LIMIT 1
        ];

        Integer totalCases = [SELECT COUNT() FROM AFTC_Test_Case__c WHERE TestSuite__c = :run.TestSuite__c WITH USER_MODE];
        AFTC_Test_Run__c runUpdate = new AFTC_Test_Run__c(Id = testRunId);
        runUpdate.Status__c = 'Running';
        runUpdate.TotalCases__c = totalCases;
        Database.update(runUpdate, AccessLevel.USER_MODE);

        return Database.getQueryLocator([
            SELECT Id, ExternalId__c, Category__c, Subcategory__c,
                   InputUtterance__c, ExpectedTopic__c, ExpectedActions__c,
                   ExpectedOutcome__c, Severity__c, TestMode__c, EvalDefinitionName__c,
                   IsMultiTurn__c, TurnCount__c, SourceMessagingSessionId__c
            FROM AFTC_Test_Case__c
            WHERE TestSuite__c = :run.TestSuite__c
            WITH USER_MODE
            ORDER BY Severity__c ASC
        ]);
    }

    public void execute(Database.BatchableContext bc, List<AFTC_Test_Case__c> testCases) {
        List<AFTC_Test_Result__c> results = new List<AFTC_Test_Result__c>();
        Map<Integer, List<AFTC_Turn_Result__c>> turnResultsByResultIndex = new Map<Integer, List<AFTC_Turn_Result__c>>();
        Map<Integer, TestExecutionService.LLMEvaluationData> evaluationDataByIndex = new Map<Integer, TestExecutionService.LLMEvaluationData>();

        AFTC_Test_Run__c run = [
            SELECT Agent__r.ApiName__c, Agent__r.SupportedTestModes__c
            FROM AFTC_Test_Run__c
            WHERE Id = :testRunId WITH USER_MODE LIMIT 1
        ];
        Set<String> supportedModes = supportedModesFromString(run.Agent__r.SupportedTestModes__c);

        for (AFTC_Test_Case__c tc : testCases) {
            try {
                if (tc.IsMultiTurn__c == true) {
                    TestExecutionService.MultiTurnExecutionResult mtResult =
                        TestExecutionService.executeMultiTurn(testRunId, tc, run.Agent__r.ApiName__c);

                    Integer resultIdx = results.size();
                    results.add(mtResult.testResult);
                    turnResultsByResultIndex.put(resultIdx, mtResult.turnResults);
                    if (mtResult.evaluationData != null) {
                        evaluationDataByIndex.put(resultIdx, mtResult.evaluationData);
                    }

                    if (mtResult.testResult.Status__c == 'Pass') {
                        passedCount++;
                    } else if (mtResult.testResult.Status__c == 'Fail') {
                        failedCount++;
                    } else {
                        skippedCount++;
                    }
                } else {
                    String effectiveMode = resolveEffectiveMode(tc, supportedModes);
                    Object execResult = executeTestCase(tc, effectiveMode, run.Agent__r.ApiName__c);
                    AFTC_Test_Result__c result;
                    TestExecutionService.LLMEvaluationData evalData = null;
                    if (execResult instanceof TestExecutionService.AgentApiProcessResult) {
                        TestExecutionService.AgentApiProcessResult apr = (TestExecutionService.AgentApiProcessResult) execResult;
                        result = apr.testResult;
                        evalData = apr.evaluationData;
                    } else {
                        result = (AFTC_Test_Result__c) execResult;
                    }
                    results.add(result);
                    if (evalData != null) {
                        evaluationDataByIndex.put(results.size() - 1, evalData);
                    }

                    if (result.Status__c == 'Pass') {
                        passedCount++;
                    } else if (result.Status__c == 'Fail') {
                        failedCount++;
                    } else {
                        skippedCount++;
                    }
                }
            } catch (Exception e) {
                AFTC_Test_Result__c errorResult = new AFTC_Test_Result__c();
                errorResult.TestRun__c = testRunId;
                errorResult.TestCase__c = tc.Id;
                errorResult.Status__c = 'Error';
                errorResult.FailureReason__c = e.getMessage();
                errorResult.IsMultiTurn__c = tc.IsMultiTurn__c;
                results.add(errorResult);
                skippedCount++;
            }
            completedCount++;
        }

        if (!results.isEmpty()) {
            Database.insert(results, AccessLevel.USER_MODE);
        }

        if (!evaluationDataByIndex.isEmpty()) {
            List<AFTC_LLM_Evaluation__c> evaluations = new List<AFTC_LLM_Evaluation__c>();
            for (Integer idx : evaluationDataByIndex.keySet()) {
                if (idx >= results.size()) continue;
                TestExecutionService.LLMEvaluationData ed = evaluationDataByIndex.get(idx);
                AFTC_LLM_Evaluation__c eval = new AFTC_LLM_Evaluation__c();
                eval.TestResult__c = results[idx].Id;
                eval.EvaluatorModel__c = ed.evaluatorModel;
                eval.Verdict__c = ed.verdict;
                eval.Reasoning__c = ed.reasoning;
                evaluations.add(eval);
            }
            if (!evaluations.isEmpty()) {
                Database.insert(evaluations, AccessLevel.USER_MODE);
            }
        }

        if (!turnResultsByResultIndex.isEmpty()) {
            List<AFTC_Turn_Result__c> allTurnResults = new List<AFTC_Turn_Result__c>();
            for (Integer resultIdx : turnResultsByResultIndex.keySet()) {
                Id parentResultId = results[resultIdx].Id;
                for (AFTC_Turn_Result__c tr : turnResultsByResultIndex.get(resultIdx)) {
                    tr.TestResult__c = parentResultId;
                    allTurnResults.add(tr);
                }
            }
            if (!allTurnResults.isEmpty()) {
                Database.insert(allTurnResults, AccessLevel.USER_MODE);
            }
        }

        AFTC_Test_Run__c runUpdate = new AFTC_Test_Run__c(Id = testRunId);
        runUpdate.PassedCount__c = passedCount;
        runUpdate.FailedCount__c = failedCount;
        runUpdate.SkippedCount__c = skippedCount;
        Database.update(runUpdate, AccessLevel.USER_MODE);

        publishProgress();
    }

    public void finish(Database.BatchableContext bc) {
        AFTC_Test_Run__c run = new AFTC_Test_Run__c(Id = testRunId);
        run.Status__c = 'Completed';
        run.PassedCount__c = passedCount;
        run.FailedCount__c = failedCount;
        run.SkippedCount__c = skippedCount;
        run.TotalCases__c = completedCount;
        run.CompletedAt__c = Datetime.now();
        Database.update(run, AccessLevel.USER_MODE);

        AFTC_Progress__e evt = new AFTC_Progress__e();
        evt.RunId__c = String.valueOf(testRunId);
        evt.EventType__c = 'TestRunComplete';
        evt.CompletedCases__c = completedCount;
        evt.PassedCases__c = passedCount;
        evt.Message__c = 'Test run completed: ' + passedCount + ' passed, ' + failedCount + ' failed';
        EventBus.publish(evt);
    }

    private static Set<String> supportedModesFromString(String modesStr) {
        Set<String> modes = new Set<String>();
        if (String.isNotBlank(modesStr)) {
            for (String m : modesStr.split(';')) {
                String trimmed = m.trim();
                if (String.isNotBlank(trimmed)) {
                    modes.add(trimmed);
                }
            }
        }
        return modes;
    }

    private String resolveEffectiveMode(AFTC_Test_Case__c tc, Set<String> supportedModes) {
        String runMode = String.isNotBlank(executionMode) ? executionMode : 'Auto';
        String tcMode = tc.TestMode__c;
        String effective = String.isNotBlank(tcMode) ? tcMode : runMode;
        Boolean invocableOk = supportedModes.contains('Invocable') || supportedModes.isEmpty();

        if ('Auto'.equals(effective) || 'Hybrid'.equals(effective)) {
            if (String.isNotBlank(tc.EvalDefinitionName__c) && supportedModes.contains('TestingAPI')) {
                return 'TestingAPI';
            }
            if (String.isNotBlank(tc.SourceMessagingSessionId__c) && supportedModes.contains('MessagingSession')) {
                return 'MessagingSession';
            }
            if (invocableOk) {
                return 'AgentAPI';
            }
            return null;
        }
        if ('TestingAPI'.equals(effective)) {
            return 'TestingAPI';
        }
        if ('AgentAPI'.equals(effective) && invocableOk) {
            return 'AgentAPI';
        }
        if ('MessagingSession'.equals(effective) && supportedModes.contains('MessagingSession')) {
            return 'MessagingSession';
        }
        return effective;
    }

    private Object executeTestCase(AFTC_Test_Case__c tc, String effectiveMode, String agentApiName) {
        if (effectiveMode == null) {
            AFTC_Test_Result__c skipResult = new AFTC_Test_Result__c();
            skipResult.TestRun__c = testRunId;
            skipResult.TestCase__c = tc.Id;
            skipResult.Status__c = 'Skip';
            skipResult.FailureReason__c = 'No supported test mode available for this agent and test case. Sync agent to refresh Supported Test Modes.';
            return skipResult;
        }
        if ('MessagingSession'.equals(effectiveMode)) {
            AFTC_Test_Result__c skipResult = new AFTC_Test_Result__c();
            skipResult.TestRun__c = testRunId;
            skipResult.TestCase__c = tc.Id;
            skipResult.Status__c = 'Skip';
            skipResult.FailureReason__c = 'MessagingSession (Conversation Replay) execution not yet implemented. Use Invocable for now.';
            return (Object) skipResult;
        }
        if ('TestingAPI'.equals(effectiveMode)) {
            return (Object) executeViaTestingApi(tc, agentApiName);
        }
        return (Object) executeViaAgentApi(tc, agentApiName);
    }

    private Object executeViaTestingApi(AFTC_Test_Case__c tc, String agentApiName) {
        if (String.isNotBlank(tc.EvalDefinitionName__c)) {
            String evalRunId = TestExecutionService.startEvaluationRun(tc.EvalDefinitionName__c);
            Map<String, Object> status = waitForCompletion(evalRunId);
            List<Map<String, Object>> results = TestExecutionService.getRunResults(evalRunId);
            if (!results.isEmpty()) {
                return TestExecutionService.processTestingApiResult(testRunId, tc.Id, results[0]);
            }
        }
        // Fallback to Invocable when TestingAPI requested but no EvalDefinitionName configured
        if (String.isNotBlank(agentApiName)) {
            return executeViaAgentApi(tc, agentApiName);
        }
        AFTC_Test_Result__c result = new AFTC_Test_Result__c();
        result.TestRun__c = testRunId;
        result.TestCase__c = tc.Id;
        result.Status__c = 'Skip';
        result.FailureReason__c = 'No AiEvaluationDefinition configured and agent API name unavailable for fallback.';
        return result;
    }

    private TestExecutionService.AgentApiProcessResult executeViaAgentApi(AFTC_Test_Case__c tc, String agentApiName) {
        Map<String, Object> response = TestExecutionService.invokeAgentViaInvocable(
            agentApiName, tc.InputUtterance__c, null
        );
        return TestExecutionService.processAgentApiResult(testRunId, tc, response);
    }

    private Map<String, Object> waitForCompletion(String evalRunId) {
        Integer maxPolls = 20;
        for (Integer i = 0; i < maxPolls; i++) {
            Map<String, Object> status = TestExecutionService.pollRunStatus(evalRunId);
            String state = (String) status.get('status');
            if ('COMPLETED'.equalsIgnoreCase(state) || 'FAILED'.equalsIgnoreCase(state)) {
                return status;
            }
        }
        return new Map<String, Object>{'status' => 'TIMEOUT'};
    }

    private void publishProgress() {
        AFTC_Progress__e evt = new AFTC_Progress__e();
        evt.RunId__c = String.valueOf(testRunId);
        evt.EventType__c = 'TestProgress';
        evt.CompletedCases__c = completedCount;
        evt.PassedCases__c = passedCount;
        evt.Message__c = completedCount + ' completed: ' + passedCount + ' pass, ' + failedCount + ' fail';
        EventBus.publish(evt);
    }
}
