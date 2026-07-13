/**
 * Builds autopilot iteration context for LLM prompts.
 * Keeps all autopilot-specific logic separate from FailureAnalysisService and ScriptRecommendationService.
 */
public with sharing class AutopilotContextService {

    private static final Integer MAX_ITERATIONS_IN_CONTEXT = 5;
    private static final Integer MAX_REGRESSIONS_IN_CONTEXT = 15;
    private static final Integer MAX_CONTEXT_CHARS = 6000;

    public static String summarizePreviousFixes(Id autopilotRunId, Integer currentIteration, String modelApiName) {
        return summarizePreviousFixes(autopilotRunId, currentIteration, modelApiName, null);
    }

    /**
     * Summarizes what was fixed in previous iteration(s) for use in recommendation prompts.
     * Only invoked when currentIteration > 1 and autopilotRunId exists.
     * Returns empty string on failure.
     * @param testRunId When set, logs step to test team UI via RecommendationStepLogger
     */
    public static String summarizePreviousFixes(Id autopilotRunId, Integer currentIteration, String modelApiName, Id testRunId) {
        if (autopilotRunId == null || currentIteration == null || currentIteration <= 1) return '';

        if (testRunId != null) {
            RecommendationStepLogger.log(autopilotRunId, testRunId, 'Summarizing previous fixes',
                'Summarizing what was fixed in iteration(s) 1-' + (currentIteration - 1));
        }

        List<AFTC_Autopilot_Iteration__c> prevIters = [
            SELECT Id, IterationNumber__c, PassRate__c, Total__c, Passed__c, Failed__c,
                   Recommendation__r.Reasoning__c, Recommendation__r.ExpectedImprovement__c,
                   Recommendation__r.CurrentScript__c, Recommendation__r.RecommendedScript__c
            FROM AFTC_Autopilot_Iteration__c
            WHERE AutopilotRun__c = :autopilotRunId
              AND IterationNumber__c < :currentIteration
            WITH USER_MODE
            ORDER BY IterationNumber__c DESC
            LIMIT :MAX_ITERATIONS_IN_CONTEXT
        ];
        if (prevIters.isEmpty()) return '';

        String prompt = 'Summarize what was fixed in these previous autopilot iterations. '
            + 'Keep to 150-300 characters. Focus on: what script changes were made and what they aimed to fix.\n\n';
        for (AFTC_Autopilot_Iteration__c iter : prevIters) {
            String reason = iter.Recommendation__r != null ? iter.Recommendation__r.Reasoning__c : null;
            String improve = iter.Recommendation__r != null ? iter.Recommendation__r.ExpectedImprovement__c : null;
            prompt += 'Iteration ' + iter.IterationNumber__c + ': ';
            if (String.isNotBlank(reason)) prompt += 'Fix: ' + truncate(reason, 300) + '. ';
            if (String.isNotBlank(improve)) prompt += 'Expected: ' + truncate(improve, 200);
            prompt += '\n';
        }
        prompt += '\nProvide a concise summary of what was fixed.';

        String effectiveModel = String.isNotBlank(modelApiName) ? modelApiName : 'sfdc_ai__DefaultGPT4Omni';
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
            request.modelName = effectiveModel;

            aiplatform.ModelsAPI modelsAPI = new aiplatform.ModelsAPI();
            aiplatform.ModelsAPI.createChatGenerations_Response response =
                modelsAPI.createChatGenerations(request);
            if (response.Code200 != null && response.Code200.generationDetails != null
                    && response.Code200.generationDetails.generations != null
                    && !response.Code200.generationDetails.generations.isEmpty()) {
                return response.Code200.generationDetails.generations[0].content.trim();
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'AutopilotContextService.summarizePreviousFixes: ' + e.getMessage());
        }
        return '';
    }

    /**
     * Returns autopilot context string if testRun is part of an autopilot session, else null.
     */
    public static String getContext(Id testRunId) {
        if (testRunId == null) return null;
        List<AFTC_Test_Run__c> runs = [
            SELECT Id, AutopilotRun__c, IterationNumber__c
            FROM AFTC_Test_Run__c
            WHERE Id = :testRunId WITH USER_MODE LIMIT 1
        ];
        if (runs.isEmpty() || runs[0].AutopilotRun__c == null) return null;
        return buildContext(runs[0].AutopilotRun__c, testRunId, runs[0].IterationNumber__c != null ? runs[0].IterationNumber__c.intValue() : 1);
    }

    /**
     * Prepends autopilot context to prompt when applicable. Returns prompt unchanged if not autopilot.
     * @param purpose 'analysis' or 'recommendation' - used for purpose-specific instructions
     */
    public static String prependContext(Id testRunId, String prompt, String purpose) {
        String ctx = getContext(testRunId);
        if (String.isBlank(ctx)) return prompt;
        String instruction = 'analysis'.equalsIgnoreCase(purpose)
            ? 'CRITICAL - This is part of an autopilot session. Do not propose changes that would break tests that were passing in earlier iterations. If regressions are listed, identify whether they stem from recent script changes. Prioritize fixes that restore regressions without breaking newly fixed tests.\n\n'
            : 'CRITICAL - This is part of an autopilot session. Your fix MUST NOT break tests that were passing before (regressions listed above). If fixing a regression, ensure the change does not re-break tests fixed in earlier iterations. Prefer minimal, targeted changes over broad edits.\n\n';
        String full = ctx + '\n\n' + instruction + '--- END AUTOPILOT CONTEXT ---\n\n' + prompt;
        return full.length() > MAX_CONTEXT_CHARS ? full.substring(0, MAX_CONTEXT_CHARS) + '\n[...truncated]\n\n' + prompt : full;
    }

    private static String buildContext(Id autopilotRunId, Id currentRunId, Integer currentIteration) {
        if (currentIteration <= 1) return null;

        List<AFTC_Autopilot_Iteration__c> prevIters = [
            SELECT Id, IterationNumber__c, PassRate__c, Total__c, Passed__c, Failed__c,
                   TestRun__c, Recommendation__r.Reasoning__c, Recommendation__r.ExpectedImprovement__c
            FROM AFTC_Autopilot_Iteration__c
            WHERE AutopilotRun__c = :autopilotRunId
              AND IterationNumber__c < :currentIteration
            WITH USER_MODE
            ORDER BY IterationNumber__c DESC
            LIMIT :MAX_ITERATIONS_IN_CONTEXT
        ];
        if (prevIters.isEmpty()) return null;

        String sb = '--- AUTOPILOT CONTEXT (Iteration ' + currentIteration + ') ---\n';
        sb += 'Previous iterations:\n';

        for (AFTC_Autopilot_Iteration__c iter : prevIters) {
            Decimal pr = iter.PassRate__c != null ? iter.PassRate__c : 0;
            Integer tot = iter.Total__c != null ? iter.Total__c.intValue() : 0;
            Integer pass = iter.Passed__c != null ? iter.Passed__c.intValue() : 0;
            sb += '- Iteration ' + iter.IterationNumber__c + ': '
                + pr.setScale(0) + '% (' + pass + '/' + tot + ' passed)';
            if (iter.Recommendation__r != null) {
                String reason = iter.Recommendation__r.Reasoning__c;
                String improve = iter.Recommendation__r.ExpectedImprovement__c;
                if (String.isNotBlank(reason)) sb += '. Fix: ' + truncate(reason, 200);
                if (String.isNotBlank(improve)) sb += '. Expected: ' + truncate(improve, 150);
            }
            sb += '\n';
        }

        String regressions = buildRegressionsSection(prevIters, currentRunId);
        if (String.isNotBlank(regressions)) {
            sb += '\nREGRESSIONS (tests that passed before but now fail - DO NOT BREAK THESE AGAIN):\n';
            sb += regressions;
        }

        return sb;
    }

    private static String buildRegressionsSection(List<AFTC_Autopilot_Iteration__c> prevIters, Id currentRunId) {
        Id prevRunId = null;
        for (AFTC_Autopilot_Iteration__c iter : prevIters) {
            if (iter.TestRun__c != null) {
                prevRunId = iter.TestRun__c;
                break;
            }
        }
        if (prevRunId == null) return null;

        Set<Id> passedTestCaseIds = new Set<Id>();
        for (AFTC_Test_Result__c r : [
            SELECT TestCase__c FROM AFTC_Test_Result__c
            WHERE TestRun__c = :prevRunId AND Status__c = 'Pass'
            WITH USER_MODE
        ]) {
            if (r.TestCase__c != null) passedTestCaseIds.add(r.TestCase__c);
        }
        if (passedTestCaseIds.isEmpty()) return null;

        List<AFTC_Test_Result__c> regressions = [
            SELECT Id, TestCase__r.InputUtterance__c, TestCase__r.ExpectedTopic__c, TestCase__r.ExpectedOutcome__c
            FROM AFTC_Test_Result__c
            WHERE TestRun__c = :currentRunId
              AND Status__c = 'Fail'
              AND TestCase__c IN :passedTestCaseIds
            WITH USER_MODE
            LIMIT :MAX_REGRESSIONS_IN_CONTEXT
        ];
        if (regressions.isEmpty()) return null;

        String sb = '';
        for (AFTC_Test_Result__c r : regressions) {
            String input = r.TestCase__r != null ? r.TestCase__r.InputUtterance__c : '';
            String topic = r.TestCase__r != null ? r.TestCase__r.ExpectedTopic__c : '';
            String outcome = r.TestCase__r != null ? r.TestCase__r.ExpectedOutcome__c : '';
            sb += '- Input: ' + '"' + escape(input) + '"' + ' | Expected Topic: ' + escape(topic)
                + ' | Expected Outcome: ' + escape(outcome) + '\n';
        }
        return sb;
    }

    private static String truncate(String s, Integer maxLen) {
        if (String.isBlank(s)) return '';
        return s.length() > maxLen ? s.substring(0, maxLen) + '...' : s;
    }

    private static String escape(String s) {
        if (String.isBlank(s)) return '';
        return s.replace('\n', ' ').replace('\r', ' ').trim();
    }
}
