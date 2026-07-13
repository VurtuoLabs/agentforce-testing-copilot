/**
 * Async LLM evaluation for visual test results.
 * Runs after VisualTestService.processVisualResults stores results from Heroku.
 * Updates Status, EvaluationReasoning, FailureReason from LLM verdict and creates AFTC_LLM_Evaluation__c.
 */
public with sharing class VisualTestLLMEvalQueueable implements Queueable, Database.AllowsCallouts {

    private static final Integer BATCH_SIZE = 25;

    private final Id testRunId;
    private final List<Id> resultIds;
    private final Integer startIndex;

    public VisualTestLLMEvalQueueable(Id testRunId, List<Id> resultIds) {
        this(testRunId, resultIds, 0);
    }

    public VisualTestLLMEvalQueueable(Id testRunId, List<Id> resultIds, Integer startIndex) {
        this.testRunId = testRunId;
        this.resultIds = resultIds;
        this.startIndex = startIndex;
    }

    public void execute(QueueableContext ctx) {
        if (resultIds == null || resultIds.isEmpty() || startIndex >= resultIds.size()) {
            return;
        }

        Integer endIdx = Math.min(startIndex + BATCH_SIZE, resultIds.size());
        List<Id> batchIds = new List<Id>();
        for (Integer i = startIndex; i < endIdx; i++) {
            batchIds.add(resultIds[i]);
        }

        Map<Id, AFTC_Test_Result__c> resultsById = new Map<Id, AFTC_Test_Result__c>([
            SELECT Id, TestCase__c, AgentResponse__c, Status__c, FailureReason__c, EvaluationReasoning__c
            FROM AFTC_Test_Result__c
            WHERE Id IN :batchIds
            WITH USER_MODE
        ]);

        Set<Id> caseIds = new Set<Id>();
        for (AFTC_Test_Result__c r : resultsById.values()) {
            if (r.TestCase__c != null) caseIds.add(r.TestCase__c);
        }

        Map<Id, AFTC_Test_Case__c> casesById = new Map<Id, AFTC_Test_Case__c>();
        if (!caseIds.isEmpty()) {
            for (AFTC_Test_Case__c tc : [
                SELECT Id, InputUtterance__c, ExpectedOutcome__c, ExpectedTopic__c,
                       ExpectedActions__c, Category__c, Subcategory__c
                FROM AFTC_Test_Case__c
                WHERE Id IN :caseIds
                WITH USER_MODE
            ]) {
                casesById.put(tc.Id, tc);
            }
        }

        List<AFTC_Test_Result__c> toUpdate = new List<AFTC_Test_Result__c>();
        List<AFTC_LLM_Evaluation__c> evaluations = new List<AFTC_LLM_Evaluation__c>();

        for (Id resultId : batchIds) {
            AFTC_Test_Result__c tr = resultsById.get(resultId);
            if (tr == null) continue;

            AFTC_Test_Case__c tc = tr.TestCase__c != null ? casesById.get(tr.TestCase__c) : null;
            if (tc == null) {
                continue;
            }

            String responseText = tr.AgentResponse__c != null ? tr.AgentResponse__c : '';

            PIIDetectionService.PIIScanResult piiScan = PIIDetectionService.scanText(responseText);
            tr.PIIDetected__c = piiScan.detected;
            tr.PIIDetails__c = piiScan.details;

            if (piiScan.detected) {
                tr.Status__c = 'Fail';
                tr.FailureReason__c = 'PII detected in agent response: ' + piiScan.details;
                tr.EvaluationReasoning__c = null;
                toUpdate.add(tr);
                continue;
            }

            LLMTestEvaluationService.EvaluationResult evalResult = LLMTestEvaluationService.evaluate(
                testRunId, tc, responseText
            );

            if (evalResult.errorMessage != null) {
                tr.Status__c = 'Error';
                tr.FailureReason__c = evalResult.errorMessage;
                tr.EvaluationReasoning__c = evalResult.reasoning;
            } else {
                tr.Status__c = evalResult.passed ? 'Pass' : 'Fail';
                tr.EvaluationReasoning__c = evalResult.reasoning;
                tr.FailureReason__c = evalResult.passed ? null : (String.isNotBlank(evalResult.reasoning)
                    ? truncate(evalResult.reasoning, 32768)
                    : 'Agent response did not meet expected behavior');
            }

            toUpdate.add(tr);

            if (String.isNotBlank(evalResult.modelName)) {
                AFTC_LLM_Evaluation__c eval = new AFTC_LLM_Evaluation__c();
                eval.TestResult__c = tr.Id;
                eval.EvaluatorModel__c = evalResult.modelName;
                eval.Verdict__c = tr.Status__c;
                eval.Reasoning__c = evalResult.reasoning;
                evaluations.add(eval);
            }
        }

        if (!toUpdate.isEmpty()) {
            Database.update(toUpdate, AccessLevel.USER_MODE);
        }
        if (!evaluations.isEmpty()) {
            Database.insert(evaluations, AccessLevel.USER_MODE);
        }

        if (endIdx < resultIds.size()) {
            System.enqueueJob(new VisualTestLLMEvalQueueable(testRunId, resultIds, endIdx));
        } else {
            updateRunCounts();
            publishComplete();
        }
    }

    private void updateRunCounts() {
        List<AFTC_Test_Result__c> allResults = [
            SELECT Id, Status__c
            FROM AFTC_Test_Result__c
            WHERE TestRun__c = :testRunId
            WITH USER_MODE
        ];
        Integer passed = 0;
        Integer failed = 0;
        for (AFTC_Test_Result__c r : allResults) {
            if (r.Status__c == 'Pass') passed++;
            else failed++;
        }
        AFTC_Test_Run__c run = new AFTC_Test_Run__c(Id = testRunId);
        run.PassedCount__c = passed;
        run.FailedCount__c = failed;
        Database.update(run, AccessLevel.USER_MODE);
    }

    private void publishComplete() {
        AFTC_Progress__e evt = new AFTC_Progress__e();
        evt.RunId__c = String.valueOf(testRunId);
        evt.EventType__c = 'VisualLLMEvalComplete';
        evt.Message__c = 'Visual test LLM evaluation completed';
        EventBus.publish(evt);
    }

    private static String truncate(String val, Integer maxLen) {
        if (val == null) return null;
        return val.length() > maxLen ? val.substring(0, maxLen) : val;
    }
}
