public with sharing class FailureAnalysisService {

    public static List<AFTC_Finding__c> analyzeTestRun(Id testRunId) {
        return analyzeTestRun(testRunId, null);
    }

    public static List<AFTC_Finding__c> analyzeTestRun(Id testRunId, String modelApiName) {
        List<AFTC_Test_Result__c> allResults = [
            SELECT Id, TestCase__c,
                   TestCase__r.Category__c, TestCase__r.Subcategory__c, TestCase__r.InputUtterance__c,
                   TestCase__r.ExpectedTopic__c, TestCase__r.ExpectedActions__c, TestCase__r.ExpectedOutcome__c,
                   Status__c, ActualTopic__c, ActualActions__c, AgentResponse__c, ConversationLog__c,
                   TopicMatch__c, ActionMatch__c, ResponseRating__c, InstructionAdherence__c,
                   FailureReason__c, PIIDetected__c, PIIDetails__c,
                   EvaluationReasoning__c, JudgeReasoning__c, JudgeConfidence__c, AverageConfidence__c, JudgeComment__c
            FROM AFTC_Test_Result__c
            WHERE TestRun__c = :testRunId
            WITH USER_MODE
            ORDER BY TestCase__r.Category__c
        ];

        List<AFTC_Test_Result__c> failures = new List<AFTC_Test_Result__c>();
        for (AFTC_Test_Result__c r : allResults) {
            if (r.Status__c == 'Fail') failures.add(r);
        }
        if (failures.isEmpty()) return new List<AFTC_Finding__c>();

        Map<String, List<AFTC_Test_Result__c>> clusters = clusterFailures(failures);

        AFTC_Test_Run__c run = [
            SELECT Agent__c, Agent__r.Name FROM AFTC_Test_Run__c
            WHERE Id = :testRunId WITH USER_MODE LIMIT 1
        ];

        String scriptContent = getLatestScript(run.Agent__c);

        List<AFTC_Finding__c> findings = new List<AFTC_Finding__c>();
        for (String clusterKey : clusters.keySet()) {
            List<AFTC_Test_Result__c> cluster = clusters.get(clusterKey);
            AFTC_Finding__c finding = analyzeCluster(
                testRunId, run.Agent__c, clusterKey, cluster, allResults, scriptContent, modelApiName
            );
            findings.add(finding);
        }

        if (!findings.isEmpty()) {
            List<AFTC_Finding__c> existingFindings = [
                SELECT Id FROM AFTC_Finding__c
                WHERE TestRun__c = :testRunId
                WITH USER_MODE
            ];
            if (!existingFindings.isEmpty()) {
                return existingFindings;
            }
            Database.insert(findings, AccessLevel.USER_MODE);
        }

        return findings;
    }

    /**
     * Analyzes a single failure cluster using a custom prompt provided by the user.
     * Used when the user edits the prompt or adds additional instructions in the Findings modal.
     */
    public static List<AFTC_Finding__c> analyzeSingleClusterWithCustomPrompt(Id testRunId, String findingType, String customPrompt) {
        return analyzeSingleClusterWithCustomPrompt(testRunId, findingType, customPrompt, null);
    }

    public static List<AFTC_Finding__c> analyzeSingleClusterWithCustomPrompt(Id testRunId, String findingType, String customPrompt, String modelApiName) {
        if (String.isBlank(customPrompt)) return new List<AFTC_Finding__c>();

        List<AFTC_Test_Result__c> allResults = [
            SELECT Id, TestCase__c,
                   TestCase__r.Category__c, TestCase__r.Subcategory__c, TestCase__r.InputUtterance__c,
                   TestCase__r.ExpectedTopic__c, TestCase__r.ExpectedActions__c, TestCase__r.ExpectedOutcome__c,
                   Status__c, ActualTopic__c, ActualActions__c, AgentResponse__c, ConversationLog__c,
                   TopicMatch__c, ActionMatch__c, ResponseRating__c, InstructionAdherence__c,
                   FailureReason__c, PIIDetected__c, PIIDetails__c,
                   EvaluationReasoning__c, JudgeReasoning__c, JudgeConfidence__c, AverageConfidence__c, JudgeComment__c
            FROM AFTC_Test_Result__c
            WHERE TestRun__c = :testRunId
            WITH USER_MODE
            ORDER BY TestCase__r.Category__c
        ];

        List<AFTC_Test_Result__c> failures = new List<AFTC_Test_Result__c>();
        for (AFTC_Test_Result__c r : allResults) {
            if (r.Status__c == 'Fail') failures.add(r);
        }
        Map<String, List<AFTC_Test_Result__c>> clusters = clusterFailures(failures);
        List<AFTC_Test_Result__c> cluster = clusters.get(findingType);
        if (cluster == null || cluster.isEmpty()) return new List<AFTC_Finding__c>();

        AFTC_Test_Run__c run = [
            SELECT Agent__c, Agent__r.Name FROM AFTC_Test_Run__c
            WHERE Id = :testRunId WITH USER_MODE LIMIT 1
        ];

        RootCauseResult result = performRootCauseAnalysisWithPrompt(customPrompt, modelApiName);

        AFTC_Finding__c finding = new AFTC_Finding__c();
        finding.TestRun__c = testRunId;
        finding.Agent__c = run.Agent__c;
        finding.FindingType__c = findingType;
        finding.AffectedTestCount__c = cluster.size();
        finding.Severity__c = cluster.size() >= 20 ? 'Critical' : cluster.size() >= 10 ? 'High' : cluster.size() >= 5 ? 'Medium' : 'Low';
        finding.FailurePattern__c = buildPatternDescription(findingType, cluster);
        finding.RootCause__c = result.rootCause;
        if (Schema.SObjectType.AFTC_Finding__c.fields.getMap().containsKey('PromptSent__c')) {
            finding.PromptSent__c = result.promptSent;
        }
        String scriptContent = getLatestScript(run.Agent__c);
        finding.ScriptSection__c = identifyRelevantScriptSection(findingType, scriptContent);
        finding.Status__c = 'Open';
        finding.AnalysisSource__c = 'Custom';

        List<AFTC_Finding__c> existingFindings = [
            SELECT Id FROM AFTC_Finding__c
            WHERE TestRun__c = :testRunId
            WITH USER_MODE
        ];
        if (!existingFindings.isEmpty()) {
            Database.delete(existingFindings, AccessLevel.USER_MODE);
        }
        Database.insert(new List<AFTC_Finding__c>{ finding }, AccessLevel.USER_MODE);
        return new List<AFTC_Finding__c>{ finding };
    }

    /**
     * Builds the prompt(s) that would be sent to the LLM for analysis, without calling the LLM.
     * Used for preview so users can copy or use with their own tools.
     */
    public static List<PromptPreview> buildPromptPreview(Id testRunId) {
        List<PromptPreview> previews = new List<PromptPreview>();

        List<AFTC_Test_Result__c> allResults = [
            SELECT Id, TestCase__c,
                   TestCase__r.Category__c, TestCase__r.Subcategory__c, TestCase__r.InputUtterance__c,
                   TestCase__r.ExpectedTopic__c, TestCase__r.ExpectedActions__c, TestCase__r.ExpectedOutcome__c,
                   Status__c, ActualTopic__c, ActualActions__c, AgentResponse__c, ConversationLog__c,
                   TopicMatch__c, ActionMatch__c, ResponseRating__c, InstructionAdherence__c,
                   FailureReason__c, PIIDetected__c, PIIDetails__c,
                   EvaluationReasoning__c, JudgeReasoning__c, JudgeConfidence__c, AverageConfidence__c, JudgeComment__c
            FROM AFTC_Test_Result__c
            WHERE TestRun__c = :testRunId
            WITH USER_MODE
            ORDER BY TestCase__r.Category__c
        ];

        List<AFTC_Test_Result__c> failures = new List<AFTC_Test_Result__c>();
        for (AFTC_Test_Result__c r : allResults) {
            if (r.Status__c == 'Fail') failures.add(r);
        }
        if (failures.isEmpty()) return previews;

        Map<String, List<AFTC_Test_Result__c>> clusters = clusterFailures(failures);

        AFTC_Test_Run__c run = [
            SELECT Agent__c FROM AFTC_Test_Run__c
            WHERE Id = :testRunId WITH USER_MODE LIMIT 1
        ];
        String scriptContent = getLatestScript(run.Agent__c);

        for (String clusterKey : clusters.keySet()) {
            List<AFTC_Test_Result__c> cluster = clusters.get(clusterKey);
            String prompt = buildPromptForCluster(clusterKey, cluster, allResults, scriptContent);
            PromptPreview pp = new PromptPreview();
            pp.findingType = clusterKey;
            pp.affectedCount = cluster.size();
            pp.prompt = prompt;
            previews.add(pp);
        }
        return previews;
    }

    public class PromptPreview {
        @AuraEnabled public String findingType;
        @AuraEnabled public Integer affectedCount;
        @AuraEnabled public String prompt;
    }

    private static String buildPromptForCluster(
        String findingType, List<AFTC_Test_Result__c> cluster,
        List<AFTC_Test_Result__c> allResults, String scriptContent
    ) {
        String prompt = 'Given this Agent Script:\n' + scriptContent + '\n\n'
            + 'These ' + cluster.size() + ' tests failed with pattern: ' + findingType
            + '. Below are ALL ' + allResults.size() + ' test results (pass and fail) from this run for full context.\n\n'
            + 'For each result, the full Test Case (expected) and Test Result (actual) are provided.\n\n'
            + '--- ALL TEST RESULTS ---\n';
        for (Integer i = 0; i < allResults.size(); i++) {
            prompt += formatResultForPrompt(allResults[i], i + 1);
        }
        prompt += '\n--- END ALL TEST RESULTS ---\n\n'
            + 'Perform a comprehensive 360° root cause analysis. Examine all aspects of the failures: '
            + 'test expectations vs actual behavior, agent outputs, conversation flow, evaluation and judge reasoning, confidence scores, '
            + 'and any patterns across the samples. Consider (but do not limit yourself to): '
            + 'topic instructions, conditional expressions, action mappings, guardrails, input handling, and edge cases. '
            + 'Provide a structured root cause analysis.';
        return prompt;
    }

    private static Map<String, List<AFTC_Test_Result__c>> clusterFailures(
        List<AFTC_Test_Result__c> failures
    ) {
        Map<String, List<AFTC_Test_Result__c>> clusters = new Map<String, List<AFTC_Test_Result__c>>();

        for (AFTC_Test_Result__c f : failures) {
            String key = determineFailureType(f);
            if (!clusters.containsKey(key)) {
                clusters.put(key, new List<AFTC_Test_Result__c>());
            }
            clusters.get(key).add(f);
        }

        return clusters;
    }

    private static String determineFailureType(AFTC_Test_Result__c result) {
        if (!result.TopicMatch__c) return 'TopicMismatch';
        if (!result.ActionMatch__c) return 'ActionMismatch';
        if (result.PIIDetected__c) return 'PIILeak';
        if ('Fail'.equals(result.ResponseRating__c)) return 'ResponseFailure';
        if ('Low'.equals(result.InstructionAdherence__c) || 'Uncertain'.equals(result.InstructionAdherence__c)) {
            return 'InstructionViolation';
        }
        return 'HallucinationPattern';
    }

    private static AFTC_Finding__c analyzeCluster(
        Id testRunId, Id agentId, String findingType,
        List<AFTC_Test_Result__c> cluster, List<AFTC_Test_Result__c> allResults, String scriptContent, String modelApiName
    ) {
        RootCauseResult result = performRootCauseAnalysis(testRunId, findingType, cluster, allResults, scriptContent, modelApiName);

        AFTC_Finding__c finding = new AFTC_Finding__c();
        finding.TestRun__c = testRunId;
        finding.Agent__c = agentId;
        finding.FindingType__c = findingType;
        finding.AffectedTestCount__c = cluster.size();
        finding.Severity__c = cluster.size() >= 20 ? 'Critical' : cluster.size() >= 10 ? 'High' : cluster.size() >= 5 ? 'Medium' : 'Low';
        finding.FailurePattern__c = buildPatternDescription(findingType, cluster);
        finding.RootCause__c = result.rootCause;
        if (Schema.SObjectType.AFTC_Finding__c.fields.getMap().containsKey('PromptSent__c')) {
            finding.PromptSent__c = result.promptSent;
        }
        finding.ScriptSection__c = identifyRelevantScriptSection(findingType, scriptContent);
        finding.Status__c = 'Open';
        finding.AnalysisSource__c = 'Standard';

        return finding;
    }

    private class RootCauseResult {
        String rootCause;
        String promptSent;
    }

    private static final Integer MAX_TEXT_LEN = 4000;

    private static String truncate(String s) {
        if (String.isBlank(s)) return '';
        return s.length() > MAX_TEXT_LEN ? s.substring(0, MAX_TEXT_LEN) + '\n[...truncated]' : s;
    }

    private static String formatResultForPrompt(AFTC_Test_Result__c r, Integer idx) {
        String status = (r.Status__c != null ? r.Status__c : 'Unknown');
        String buf = '\n### Test Result ' + idx + ' (' + status + ')\n';
        buf += '**Test Case (Expected):**\n';
        buf += '- Category: ' + (r.TestCase__r != null ? r.TestCase__r.Category__c : '') + '\n';
        buf += '- Subcategory: ' + (r.TestCase__r != null ? r.TestCase__r.Subcategory__c : '') + '\n';
        buf += '- Input: "' + (r.TestCase__r != null ? r.TestCase__r.InputUtterance__c : '') + '"\n';
        buf += '- Expected Topic: ' + (r.TestCase__r != null ? r.TestCase__r.ExpectedTopic__c : '') + '\n';
        buf += '- Expected Actions: ' + (r.TestCase__r != null ? r.TestCase__r.ExpectedActions__c : '') + '\n';
        buf += '- Expected Outcome: ' + (r.TestCase__r != null ? r.TestCase__r.ExpectedOutcome__c : '') + '\n';
        buf += '**Test Result (Actual):**\n';
        buf += '- Actual Topic: ' + (r.ActualTopic__c != null ? r.ActualTopic__c : 'null') + '\n';
        buf += '- Actual Actions: ' + (r.ActualActions__c != null ? r.ActualActions__c : 'null') + '\n';
        buf += '- Failure Reason: ' + (r.FailureReason__c != null ? r.FailureReason__c : '') + '\n';
        buf += '- Agent Response: ' + truncate(r.AgentResponse__c) + '\n';
        buf += '- Conversation Log: ' + truncate(r.ConversationLog__c) + '\n';
        buf += '- Evaluation Reasoning: ' + (r.EvaluationReasoning__c != null ? r.EvaluationReasoning__c : '') + '\n';
        buf += '- Judge Reasoning: ' + (r.JudgeReasoning__c != null ? r.JudgeReasoning__c : '') + '\n';
        buf += '- Judge Comment: ' + (r.JudgeComment__c != null ? r.JudgeComment__c : '') + '\n';
        buf += '- Judge Confidence: ' + (r.JudgeConfidence__c != null ? String.valueOf(r.JudgeConfidence__c) : '') + '\n';
        buf += '- Average Confidence: ' + (r.AverageConfidence__c != null ? String.valueOf(r.AverageConfidence__c) : '') + '\n';
        buf += '- Response Rating: ' + (r.ResponseRating__c != null ? r.ResponseRating__c : '') + '\n';
        buf += '- Instruction Adherence: ' + (r.InstructionAdherence__c != null ? r.InstructionAdherence__c : '') + '\n';
        buf += '- PII Detected: ' + (r.PIIDetected__c == true ? 'Yes' : 'No') + '\n';
        return buf;
    }

    private static RootCauseResult performRootCauseAnalysis(
        Id testRunId, String findingType, List<AFTC_Test_Result__c> cluster,
        List<AFTC_Test_Result__c> allResults, String scriptContent, String modelApiName
    ) {
        String prompt = buildPromptForCluster(findingType, cluster, allResults, scriptContent);
        prompt = AutopilotContextService.prependContext(testRunId, prompt, 'analysis');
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
                RootCauseResult r = new RootCauseResult();
                r.rootCause = response.Code200.generationDetails.generations[0].content;
                r.promptSent = prompt;
                return r;
            }
        } catch (Exception e) {
            RootCauseResult r = new RootCauseResult();
            r.rootCause = 'Automated analysis unavailable: ' + e.getMessage();
            r.promptSent = prompt;
            return r;
        }
        RootCauseResult r = new RootCauseResult();
        r.rootCause = 'Analysis pending';
        r.promptSent = prompt;
        return r;
    }

    private static RootCauseResult performRootCauseAnalysisWithPrompt(String prompt, String modelApiName) {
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
                RootCauseResult r = new RootCauseResult();
                r.rootCause = response.Code200.generationDetails.generations[0].content;
                r.promptSent = prompt;
                return r;
            }
        } catch (Exception e) {
            RootCauseResult r = new RootCauseResult();
            r.rootCause = 'Automated analysis unavailable: ' + e.getMessage();
            r.promptSent = prompt;
            return r;
        }
        RootCauseResult r = new RootCauseResult();
        r.rootCause = 'Analysis pending';
        r.promptSent = prompt;
        return r;
    }

    private static String buildPatternDescription(
        String findingType, List<AFTC_Test_Result__c> cluster
    ) {
        String patternDesc = findingType + ': ' + cluster.size() + ' test(s) failed.\n';
        Set<String> categories = new Set<String>();
        for (AFTC_Test_Result__c r : cluster) {
            categories.add(r.TestCase__r.Category__c);
        }
        patternDesc += 'Categories affected: ' + String.join(new List<String>(categories), ', ');
        return patternDesc;
    }

    private static String identifyRelevantScriptSection(String findingType, String scriptContent) {
        if (String.isBlank(scriptContent)) return '';
        if (findingType == 'TopicMismatch' && scriptContent.contains('@topics')) {
            return extractSection(scriptContent, '@topics');
        }
        if (findingType == 'ActionMismatch' && scriptContent.contains('@actions')) {
            return extractSection(scriptContent, '@actions');
        }
        return scriptContent.length() > 2000 ? scriptContent.substring(0, 2000) : scriptContent;
    }

    private static String extractSection(String content, String marker) {
        Integer idx = content.indexOf(marker);
        if (idx < 0) return '';
        Integer endIdx = Math.min(idx + 1000, content.length());
        return content.substring(idx, endIdx);
    }

    private static String getLatestScript(Id agentId) {
        List<AFTC_Script_Snapshot__c> snapshots = [
            SELECT ScriptContent__c FROM AFTC_Script_Snapshot__c
            WHERE Agent__c = :agentId
            WITH USER_MODE
            ORDER BY CreatedDate DESC LIMIT 1
        ];
        return snapshots.isEmpty() ? '' : snapshots[0].ScriptContent__c;
    }
}
