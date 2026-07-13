/**
 * Summarizes test results (passed and failed) for use in recommendation generation.
 * Uses chunked summarization: max 100 results per LLM call; consolidation when > 5 batches.
 */
public with sharing class TestResultSummarizationService {

    private static final Integer MAX_RESULTS_PER_SUMMARY_BATCH = 100;
    private static final Integer MAX_BATCHES_BEFORE_CONSOLIDATION = 5;
    private static final Integer MAX_RESULT_TEXT_LEN = 800;

    /**
     * Summarizes all test results (passed + failed) for a test run.
     * Chunks into batches of 100; consolidates when > 5 batches.
     * Returns empty string on failure (caller proceeds with empty summary).
     */
    public static String summarizeTestResults(Id testRunId, String modelApiName) {
        return summarizeTestResults(testRunId, modelApiName, null);
    }

    public static String summarizeTestResults(Id testRunId, String modelApiName, String effectiveModel) {
        return summarizeTestResults(testRunId, modelApiName, effectiveModel, null);
    }

    /**
     * @param effectiveModel Override for model (used when modelApiName is null)
     * @param sessionId When set, logs each step to test team UI via RecommendationStepLogger
     */
    public static String summarizeTestResults(Id testRunId, String modelApiName, String effectiveModel, Id sessionId) {
        if (testRunId == null) return '';

        List<AFTC_Test_Result__c> allResults = [
            SELECT Id, TestCase__c,
                   TestCase__r.Category__c, TestCase__r.Subcategory__c, TestCase__r.InputUtterance__c,
                   TestCase__r.ExpectedTopic__c, TestCase__r.ExpectedActions__c, TestCase__r.ExpectedOutcome__c,
                   Status__c, ActualTopic__c, ActualActions__c, AgentResponse__c, ConversationLog__c,
                   FailureReason__c,
                   EvaluationReasoning__c, JudgeReasoning__c, JudgeComment__c
            FROM AFTC_Test_Result__c
            WHERE TestRun__c = :testRunId
            WITH USER_MODE
            ORDER BY TestCase__r.Category__c, TestCase__r.Subcategory__c
        ];

        if (allResults.isEmpty()) return '';

        try {
            Integer total = allResults.size();
            Integer batchCount = (total + MAX_RESULTS_PER_SUMMARY_BATCH - 1) / MAX_RESULTS_PER_SUMMARY_BATCH;
            if (sessionId != null) {
                RecommendationStepLogger.log(sessionId, testRunId, 'Summarizing test results',
                    'Starting: ' + total + ' results in ' + batchCount + ' batch(es)');
            }

            List<String> batchSummaries = new List<String>();
            Integer offset = 0;
            Integer batchNum = 0;

            while (offset < total) {
                batchNum++;
                if (sessionId != null && batchCount > 1) {
                    RecommendationStepLogger.log(sessionId, testRunId, 'Summarizing test results',
                        'Processing batch ' + batchNum + ' of ' + batchCount);
                }
                Integer batchSize = Math.min(MAX_RESULTS_PER_SUMMARY_BATCH, total - offset);
                List<AFTC_Test_Result__c> batch = new List<AFTC_Test_Result__c>();
                for (Integer i = 0; i < batchSize; i++) {
                    batch.add(allResults[offset + i]);
                }
                String batchSummary = summarizeBatch(batch, offset + 1, total, modelApiName, effectiveModel);
                if (String.isNotBlank(batchSummary)) {
                    batchSummaries.add(batchSummary);
                }
                offset += batchSize;
            }

            if (batchSummaries.isEmpty()) return '';

            if (batchSummaries.size() > MAX_BATCHES_BEFORE_CONSOLIDATION) {
                if (sessionId != null) {
                    RecommendationStepLogger.log(sessionId, testRunId, 'Summarizing test results',
                        'Consolidating ' + batchSummaries.size() + ' batch summaries');
                }
                return consolidateSummaries(batchSummaries, modelApiName, effectiveModel);
            }

            if (sessionId != null) {
                RecommendationStepLogger.log(sessionId, testRunId, 'Summarizing test results', 'Complete');
            }
            return String.join(batchSummaries, '\n\n');
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'TestResultSummarizationService: ' + e.getMessage());
            return '';
        }
    }

    private static String summarizeBatch(
        List<AFTC_Test_Result__c> batch,
        Integer startIdx,
        Integer totalResults,
        String modelApiName,
        String effectiveModel
    ) {
        String prompt = buildBatchPrompt(batch, startIdx, totalResults);
        String model = String.isNotBlank(modelApiName) ? modelApiName : (String.isNotBlank(effectiveModel) ? effectiveModel : 'sfdc_ai__DefaultGPT4Omni');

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
            request.modelName = model;

            aiplatform.ModelsAPI modelsAPI = new aiplatform.ModelsAPI();
            aiplatform.ModelsAPI.createChatGenerations_Response response =
                modelsAPI.createChatGenerations(request);
            if (response.Code200 != null && response.Code200.generationDetails != null
                    && response.Code200.generationDetails.generations != null
                    && !response.Code200.generationDetails.generations.isEmpty()) {
                return response.Code200.generationDetails.generations[0].content.trim();
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'TestResultSummarizationService.summarizeBatch: ' + e.getMessage());
        }
        return '';
    }

    private static String buildBatchPrompt(List<AFTC_Test_Result__c> batch, Integer startIdx, Integer totalResults) {
        String buf = 'Summarize these test results (results ' + startIdx + '-' + (startIdx + batch.size() - 1)
            + ' of ' + totalResults + ' total). Include both passed and failed. '
            + 'Focus on: what is working (passing tests), what is broken (failures), patterns, and key failure reasons. '
            + 'Keep the summary to 200-500 characters.\n\n--- TEST RESULTS ---\n';

        for (Integer i = 0; i < batch.size(); i++) {
            buf += formatResultCompact(batch[i], startIdx + i);
        }
        buf += '\n--- END ---\n\nProvide a concise summary.';
        return buf;
    }

    private static String formatResultCompact(AFTC_Test_Result__c r, Integer idx) {
        String status = r.Status__c != null ? r.Status__c : 'Unknown';
        String input = r.TestCase__r != null ? truncate(r.TestCase__r.InputUtterance__c, 120) : '';
        String expTopic = r.TestCase__r != null ? r.TestCase__r.ExpectedTopic__c : '';
        String actTopic = r.ActualTopic__c != null ? r.ActualTopic__c : '';
        String failureReason = r.FailureReason__c != null ? truncate(r.FailureReason__c, 150) : '';
        String agentResp = truncate(r.AgentResponse__c, 200);
        String judgeReason = truncate(r.JudgeReasoning__c, 150);

        String buf = '\n[' + idx + '] ' + status + ' | Input: "' + input + '"';
        buf += ' | Expected Topic: ' + expTopic + ' | Actual: ' + actTopic;
        if ('Fail'.equals(status)) {
            if (String.isNotBlank(failureReason)) buf += ' | Reason: ' + failureReason;
            if (String.isNotBlank(judgeReason)) buf += ' | Judge: ' + judgeReason;
        }
        if (String.isNotBlank(agentResp)) buf += ' | Response: ' + agentResp;
        buf += '\n';
        return buf;
    }

    private static String consolidateSummaries(List<String> batchSummaries, String modelApiName, String effectiveModel) {
        String prompt = 'Merge these batch summaries of a test run into one concise summary (200-500 chars). '
            + 'Preserve: what is working, what is broken, key failure patterns.\n\n';
        for (Integer i = 0; i < batchSummaries.size(); i++) {
            prompt += 'Batch ' + (i + 1) + ':\n' + batchSummaries[i] + '\n\n';
        }
        prompt += 'Provide a single merged summary.';

        String model = String.isNotBlank(modelApiName) ? modelApiName : (String.isNotBlank(effectiveModel) ? effectiveModel : 'sfdc_ai__DefaultGPT4Omni');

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
            request.modelName = model;

            aiplatform.ModelsAPI modelsAPI = new aiplatform.ModelsAPI();
            aiplatform.ModelsAPI.createChatGenerations_Response response =
                modelsAPI.createChatGenerations(request);
            if (response.Code200 != null && response.Code200.generationDetails != null
                    && response.Code200.generationDetails.generations != null
                    && !response.Code200.generationDetails.generations.isEmpty()) {
                return response.Code200.generationDetails.generations[0].content.trim();
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'TestResultSummarizationService.consolidateSummaries: ' + e.getMessage());
        }
        return String.join(batchSummaries, '\n\n');
    }

    private static String truncate(String s, Integer maxLen) {
        if (String.isBlank(s)) return '';
        return s.length() > maxLen ? s.substring(0, maxLen) + '...' : s;
    }
}
