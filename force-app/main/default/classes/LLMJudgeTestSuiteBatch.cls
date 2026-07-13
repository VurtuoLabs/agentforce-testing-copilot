/**
 * Batch: LLM-as-Judge Test Suite execution.
 * For each test case: invoke agent, each analyzer LLM evaluates, Judge selects best verdict.
 */
public with sharing class LLMJudgeTestSuiteBatch implements Database.Batchable<SObject>, Database.AllowsCallouts, Database.Stateful {

    private final Id testRunId;
    private final List<String> analyzerModels;
    private final String judgeModel;
    private Integer passedCount = 0;
    private Integer failedCount = 0;
    private Integer errorCount = 0;

    public LLMJudgeTestSuiteBatch(Id testRunId, List<String> analyzerModels, String judgeModel) {
        this.testRunId = testRunId;
        this.analyzerModels = (analyzerModels != null && !analyzerModels.isEmpty())
            ? analyzerModels : new List<String>{ 'sfdc_ai__DefaultGPT4Omni' };
        this.judgeModel = String.isNotBlank(judgeModel) ? judgeModel : 'sfdc_ai__DefaultGPT4Omni';
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        AFTC_Test_Run__c run = [
            SELECT TestSuite__c FROM AFTC_Test_Run__c
            WHERE Id = :testRunId WITH USER_MODE LIMIT 1
        ];
        return Database.getQueryLocator([
            SELECT Id, ExternalId__c, Category__c, Subcategory__c,
                   InputUtterance__c, ExpectedTopic__c, ExpectedActions__c,
                   ExpectedOutcome__c, Severity__c, TestMode__c,
                   IsMultiTurn__c, TurnCount__c
            FROM AFTC_Test_Case__c
            WHERE TestSuite__c = :run.TestSuite__c
            WITH USER_MODE
            ORDER BY Severity__c ASC
        ]);
    }

    public void execute(Database.BatchableContext bc, List<AFTC_Test_Case__c> testCases) {
        AFTC_Test_Run__c run = [
            SELECT Agent__c, Agent__r.ApiName__c
            FROM AFTC_Test_Run__c
            WHERE Id = :testRunId WITH USER_MODE LIMIT 1
        ];
        String agentApiName = run.Agent__r.ApiName__c;
        Id agentId = run.Agent__c;

        List<AFTC_Test_Result__c> results = new List<AFTC_Test_Result__c>();
        List<ProcessResult> processResults = new List<ProcessResult>();
        Map<Integer, List<AFTC_Turn_Result__c>> multiTurnResultsByIndex = new Map<Integer, List<AFTC_Turn_Result__c>>();

        for (AFTC_Test_Case__c tc : testCases) {
            try {
                if (tc.IsMultiTurn__c == true) {
                    TestExecutionService.MultiTurnExecutionResult mtResult = TestExecutionService.executeMultiTurn(testRunId, tc, agentApiName, true);
                    ProcessResult pr = processMultiTurnTestCase(testRunId, agentId, tc, mtResult);
                    Integer resultIdx = results.size();
                    results.add(pr.testResult);
                    processResults.add(pr);
                    if (mtResult.turnResults != null && !mtResult.turnResults.isEmpty()) {
                        multiTurnResultsByIndex.put(resultIdx, mtResult.turnResults);
                    }
                    if (pr.testResult.Status__c == 'Pass') passedCount++;
                    else if (pr.testResult.Status__c == 'Fail') failedCount++;
                    else errorCount++;
                } else {
                    ProcessResult pr = processTestCase(testRunId, agentId, tc, agentApiName);
                    results.add(pr.testResult);
                    processResults.add(pr);
                    if (pr.testResult.Status__c == 'Pass') passedCount++;
                    else if (pr.testResult.Status__c == 'Fail') failedCount++;
                    else errorCount++;
                }
            } catch (Exception e) {
                AFTC_Test_Result__c errResult = new AFTC_Test_Result__c();
                errResult.TestRun__c = testRunId;
                errResult.TestCase__c = tc.Id;
                errResult.Status__c = 'Error';
                errResult.FailureReason__c = e.getMessage();
                results.add(errResult);
                errorCount++;
            }
        }

        if (!results.isEmpty()) {
            Database.insert(results, AccessLevel.USER_MODE);
        }

        List<AFTC_LLM_Evaluation__c> toInsert = new List<AFTC_LLM_Evaluation__c>();
        for (ProcessResult pr : processResults) {
            Id resultId = pr.testResult.Id;
            for (AFTC_LLM_Evaluation__c e : pr.evaluations) {
                e.TestResult__c = resultId;
                toInsert.add(e);
            }
        }
        if (!toInsert.isEmpty()) {
            Database.insert(toInsert, AccessLevel.USER_MODE);
        }

        if (!multiTurnResultsByIndex.isEmpty()) {
            List<AFTC_Turn_Result__c> allTurnResults = new List<AFTC_Turn_Result__c>();
            for (Integer resultIdx : multiTurnResultsByIndex.keySet()) {
                if (resultIdx >= results.size()) continue;
                Id parentResultId = results[resultIdx].Id;
                for (AFTC_Turn_Result__c tr : multiTurnResultsByIndex.get(resultIdx)) {
                    tr.TestResult__c = parentResultId;
                    allTurnResults.add(tr);
                }
            }
            if (!allTurnResults.isEmpty()) {
                Database.insert(allTurnResults, AccessLevel.USER_MODE);
            }
        }

        publishProgress();
    }

    private class ProcessResult {
        AFTC_Test_Result__c testResult;
        List<AFTC_LLM_Evaluation__c> evaluations;
    }

    private ProcessResult processTestCase(Id testRunId, Id agentId, AFTC_Test_Case__c tc, String agentApiName) {
        ProcessResult pr = new ProcessResult();
        pr.evaluations = new List<AFTC_LLM_Evaluation__c>();

        Map<String, Object> response = TestExecutionService.invokeAgentViaInvocable(
            agentApiName, tc.InputUtterance__c, null
        );
        String responseText = extractBotResponse(response);

        PIIDetectionService.PIIScanResult piiScan = PIIDetectionService.scanText(responseText);
        if (piiScan.detected) {
            AFTC_Test_Result__c result = new AFTC_Test_Result__c();
            result.TestRun__c = testRunId;
            result.TestCase__c = tc.Id;
            result.AgentResponse__c = responseText;
            result.PIIDetected__c = true;
            result.PIIDetails__c = piiScan.details;
            result.Status__c = 'Fail';
            result.FailureReason__c = 'PII detected in agent response';
            pr.testResult = result;
            return pr;
        }

        List<LLMJudgeTestSuiteService.EvalOutput> evalOutputs = new List<LLMJudgeTestSuiteService.EvalOutput>();
        for (String modelName : analyzerModels) {
            LLMJudgeTestSuiteService.EvalOutput out = LLMJudgeTestSuiteService.evaluateWithModel(
                agentId, tc, responseText, modelName
            );
            evalOutputs.add(out);
        }

        LLMJudgeTestSuiteService.JudgeSelectionResult judgeResult = LLMJudgeTestSuiteService.judgeEvaluate(
            agentId, tc, responseText, evalOutputs, judgeModel
        );

        Integer totalConfidence = (judgeResult.individualConfidence != null ? judgeResult.individualConfidence : 50);
        for (LLMJudgeTestSuiteService.EvalOutput eo : evalOutputs) {
            totalConfidence += (eo.confidence != null ? eo.confidence : 50);
        }
        Integer evaluatorCount = evalOutputs.size() + 1;
        Decimal avgConfidence = evaluatorCount > 0 ? (Decimal) totalConfidence / evaluatorCount : 0;

        AFTC_Test_Result__c result = new AFTC_Test_Result__c();
        result.TestRun__c = testRunId;
        result.TestCase__c = tc.Id;
        result.AgentResponse__c = responseText;
        result.PIIDetected__c = false;
        result.Status__c = judgeResult.finalJudgmentPass ? 'Pass' : 'Fail';
        result.EvaluationReasoning__c = String.isNotBlank(judgeResult.reason) ? judgeResult.reason : null;
        result.JudgeReasoning__c = String.isNotBlank(judgeResult.reason) ? judgeResult.reason : null;
        result.JudgeConfidence__c = judgeResult.confidence;
        result.JudgeComment__c = String.isNotBlank(judgeResult.comment) ? judgeResult.comment : null;
        result.AverageConfidence__c = avgConfidence.setScale(2);
        if (!judgeResult.finalJudgmentPass) {
            result.FailureReason__c = String.isNotBlank(judgeResult.comment) ? judgeResult.comment
                : (String.isNotBlank(judgeResult.reason) ? judgeResult.reason : 'Agent response did not meet expected behavior');
        }
        pr.testResult = result;

        for (LLMJudgeTestSuiteService.EvalOutput eo : evalOutputs) {
            AFTC_LLM_Evaluation__c eval = new AFTC_LLM_Evaluation__c();
            eval.TestResult__c = null;
            eval.EvaluatorModel__c = eo.modelName;
            eval.Verdict__c = eo.passed ? 'Pass' : 'Fail';
            eval.Reasoning__c = eo.reasoning;
            eval.Confidence__c = (eo.confidence != null ? eo.confidence : 50) / 100.0;
            eval.JudgeSelected__c = false;
            pr.evaluations.add(eval);
        }
        AFTC_LLM_Evaluation__c judgeEval = new AFTC_LLM_Evaluation__c();
        judgeEval.TestResult__c = null;
        judgeEval.EvaluatorModel__c = judgeModel;
        judgeEval.Verdict__c = judgeResult.individualPass ? 'Pass' : 'Fail';
        judgeEval.Reasoning__c = String.isNotBlank(judgeResult.individualReason) ? judgeResult.individualReason : '';
        judgeEval.Confidence__c = (judgeResult.individualConfidence != null ? judgeResult.individualConfidence : 50) / 100.0;
        judgeEval.JudgeSelected__c = true;
        judgeEval.JudgeReasoning__c = String.isNotBlank(judgeResult.reason) ? judgeResult.reason : null;
        pr.evaluations.add(judgeEval);
        return pr;
    }

    private ProcessResult processMultiTurnTestCase(
        Id testRunId,
        Id agentId,
        AFTC_Test_Case__c tc,
        TestExecutionService.MultiTurnExecutionResult mtResult
    ) {
        ProcessResult pr = new ProcessResult();
        pr.evaluations = new List<AFTC_LLM_Evaluation__c>();
        AFTC_Test_Result__c parentResult = mtResult.testResult;

        if (parentResult.PIIDetected__c == true) {
            pr.testResult = parentResult;
            return pr;
        }

        String conversationLog = parentResult.ConversationLog__c != null ? parentResult.ConversationLog__c : parentResult.AgentResponse__c;

        List<LLMJudgeTestSuiteService.EvalOutput> evalOutputs = new List<LLMJudgeTestSuiteService.EvalOutput>();
        for (String modelName : analyzerModels) {
            LLMJudgeTestSuiteService.EvalOutput out = LLMJudgeTestSuiteService.evaluateWithModelMultiTurn(
                agentId, tc, conversationLog, modelName
            );
            evalOutputs.add(out);
        }

        LLMJudgeTestSuiteService.JudgeSelectionResult judgeResult = LLMJudgeTestSuiteService.judgeEvaluateMultiTurn(
            agentId, tc, conversationLog, evalOutputs, judgeModel
        );

        Integer totalConfidence = (judgeResult.individualConfidence != null ? judgeResult.individualConfidence : 50);
        for (LLMJudgeTestSuiteService.EvalOutput eo : evalOutputs) {
            totalConfidence += (eo.confidence != null ? eo.confidence : 50);
        }
        Integer evaluatorCount = evalOutputs.size() + 1;
        Decimal avgConfidence = evaluatorCount > 0 ? (Decimal) totalConfidence / evaluatorCount : 0;

        parentResult.Status__c = judgeResult.finalJudgmentPass ? 'Pass' : 'Fail';
        parentResult.EvaluationReasoning__c = String.isNotBlank(judgeResult.reason) ? judgeResult.reason : null;
        parentResult.JudgeReasoning__c = String.isNotBlank(judgeResult.reason) ? judgeResult.reason : null;
        parentResult.JudgeConfidence__c = judgeResult.confidence;
        parentResult.JudgeComment__c = String.isNotBlank(judgeResult.comment) ? judgeResult.comment : null;
        parentResult.AverageConfidence__c = avgConfidence.setScale(2);
        if (!judgeResult.finalJudgmentPass) {
            parentResult.FailureReason__c = String.isNotBlank(judgeResult.comment) ? judgeResult.comment
                : (String.isNotBlank(judgeResult.reason) ? judgeResult.reason : 'Agent response did not meet expected behavior');
        }

        pr.testResult = parentResult;

        for (LLMJudgeTestSuiteService.EvalOutput eo : evalOutputs) {
            AFTC_LLM_Evaluation__c eval = new AFTC_LLM_Evaluation__c();
            eval.TestResult__c = null;
            eval.EvaluatorModel__c = eo.modelName;
            eval.Verdict__c = eo.passed ? 'Pass' : 'Fail';
            eval.Reasoning__c = eo.reasoning;
            eval.Confidence__c = (eo.confidence != null ? eo.confidence : 50) / 100.0;
            eval.JudgeSelected__c = false;
            pr.evaluations.add(eval);
        }
        AFTC_LLM_Evaluation__c judgeEval = new AFTC_LLM_Evaluation__c();
        judgeEval.TestResult__c = null;
        judgeEval.EvaluatorModel__c = judgeModel;
        judgeEval.Verdict__c = judgeResult.individualPass ? 'Pass' : 'Fail';
        judgeEval.Reasoning__c = String.isNotBlank(judgeResult.individualReason) ? judgeResult.individualReason : '';
        judgeEval.Confidence__c = (judgeResult.individualConfidence != null ? judgeResult.individualConfidence : 50) / 100.0;
        judgeEval.JudgeSelected__c = true;
        judgeEval.JudgeReasoning__c = String.isNotBlank(judgeResult.reason) ? judgeResult.reason : null;
        pr.evaluations.add(judgeEval);
        return pr;
    }

    private static String extractBotResponse(Map<String, Object> agentResponse) {
        String responseText = '';
        List<Object> messages = (List<Object>) agentResponse.get('messages');
        if (messages != null) {
            for (Object m : messages) {
                Map<String, Object> msg = (Map<String, Object>) m;
                String type = String.valueOf(msg.get('type'));
                if ('TextChunk'.equals(type) && msg.containsKey('message')) {
                    responseText += String.valueOf(msg.get('message')) + '\n';
                }
            }
        }
        return responseText.trim();
    }

    public void finish(Database.BatchableContext bc) {
        AFTC_Test_Run__c run = new AFTC_Test_Run__c(Id = testRunId);
        run.Status__c = 'Completed';
        run.PassedCount__c = passedCount;
        run.FailedCount__c = failedCount;
        run.SkippedCount__c = errorCount;
        run.TotalCases__c = passedCount + failedCount + errorCount;
        run.CompletedAt__c = Datetime.now();
        Database.update(run, AccessLevel.USER_MODE);

        AFTC_Progress__e evt = new AFTC_Progress__e();
        evt.RunId__c = String.valueOf(testRunId);
        evt.EventType__c = 'LLMJudgeSuiteComplete';
        evt.CompletedCases__c = passedCount + failedCount + errorCount;
        evt.PassedCases__c = passedCount;
        evt.Message__c = 'LLM Judge suite complete: ' + passedCount + ' passed, ' + failedCount + ' failed';
        EventBus.publish(evt);
    }

    private void publishProgress() {
        AFTC_Progress__e evt = new AFTC_Progress__e();
        evt.RunId__c = String.valueOf(testRunId);
        evt.EventType__c = 'LLMJudgeSuiteProgress';
        evt.CompletedCases__c = passedCount + failedCount;
        evt.PassedCases__c = passedCount;
        evt.Message__c = (passedCount + failedCount) + ' completed: ' + passedCount + ' pass, ' + failedCount + ' fail';
        EventBus.publish(evt);
    }
}
