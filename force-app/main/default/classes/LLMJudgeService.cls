/**
 * LLM-as-Judge Service: Multi-LLM findings with judge selection.
 * - Multiple analyzer LLMs generate findings independently
 * - Judge LLM reviews and selects which findings to present
 * - Each LLM generates recommendations per finding
 * - Judge selects the best recommendation per finding
 */
public with sharing class LLMJudgeService {

    public class JudgeResult {
        public List<AFTC_Finding__c> findings;
        public List<AFTC_Recommendation__c> recommendations;
        public String message;
    }

    public static JudgeResult runAnalysis(
        Id testRunId,
        List<String> analyzerModels,
        String judgeModel
    ) {
        JudgeResult result = new JudgeResult();
        result.findings = new List<AFTC_Finding__c>();
        result.recommendations = new List<AFTC_Recommendation__c>();

        if (analyzerModels == null || analyzerModels.isEmpty()) {
            result.message = 'At least one analyzer model is required';
            return result;
        }
        if (String.isBlank(judgeModel)) {
            result.message = 'Judge model is required';
            return result;
        }

        // Remove existing LLMJudge findings for this run
        List<AFTC_Finding__c> existingFindings = [
            SELECT Id FROM AFTC_Finding__c
            WHERE TestRun__c = :testRunId AND AnalysisSource__c = 'LLMJudge'
            WITH USER_MODE
        ];
        if (!existingFindings.isEmpty()) {
            Database.delete(existingFindings, AccessLevel.USER_MODE);
        }

        List<AFTC_Test_Result__c> failures = [
            SELECT Id, TestCase__c, TestCase__r.Category__c, TestCase__r.InputUtterance__c,
                   TestCase__r.ExpectedTopic__c, TestCase__r.ExpectedActions__c,
                   Status__c, ActualTopic__c, ActualActions__c, AgentResponse__c,
                   TopicMatch__c, ActionMatch__c, ResponseRating__c,
                   InstructionAdherence__c, FailureReason__c, PIIDetected__c
            FROM AFTC_Test_Result__c
            WHERE TestRun__c = :testRunId AND Status__c = 'Fail'
            WITH USER_MODE
            ORDER BY TestCase__r.Category__c
        ];

        if (failures.isEmpty()) {
            result.message = 'No failures to analyze';
            return result;
        }

        AFTC_Test_Run__c run = [
            SELECT Agent__c, Agent__r.Name FROM AFTC_Test_Run__c
            WHERE Id = :testRunId WITH USER_MODE LIMIT 1
        ];
        String scriptContent = getLatestScript(run.Agent__c);
        Map<String, List<AFTC_Test_Result__c>> clusters = clusterFailures(failures);

        // Phase 1: Each analyzer LLM produces findings per cluster
        List<CandidateFinding> allCandidates = new List<CandidateFinding>();
        Integer clusterIdx = 0;
        for (String clusterKey : clusters.keySet()) {
            List<AFTC_Test_Result__c> cluster = clusters.get(clusterKey);
            String patternDesc = buildPatternDescription(clusterKey, cluster);
            String scriptSection = identifyRelevantScriptSection(clusterKey, scriptContent);
            Integer severityOrdinal = cluster.size() >= 20 ? 4 : cluster.size() >= 10 ? 3 : cluster.size() >= 5 ? 2 : 1;
            String severity = severityOrdinal == 4 ? 'Critical' : severityOrdinal == 3 ? 'High' : severityOrdinal == 2 ? 'Medium' : 'Low';

            for (String modelName : analyzerModels) {
                String rootCause = analyzeClusterWithModel(clusterKey, cluster, scriptContent, modelName);
                CandidateFinding cf = new CandidateFinding();
                cf.modelName = modelName;
                cf.findingType = clusterKey;
                cf.affectedCount = cluster.size();
                cf.severity = severity;
                cf.failurePattern = patternDesc;
                cf.rootCause = rootCause;
                cf.scriptSection = scriptSection;
                cf.clusterIdx = clusterIdx;
                allCandidates.add(cf);
            }
            clusterIdx++;
        }

        // Phase 2: Judge selects which findings to include
        List<Integer> selectedIndices = judgeSelectFindings(allCandidates, judgeModel);
        if (selectedIndices == null || selectedIndices.isEmpty()) {
            result.message = 'Judge did not select any findings';
            return result;
        }

        // Deduplicate by cluster - take best per cluster (first selected per cluster)
        Set<Integer> seenClusters = new Set<Integer>();
        List<CandidateFinding> selectedCandidates = new List<CandidateFinding>();
        for (Integer idx : selectedIndices) {
            if (idx >= 0 && idx < allCandidates.size()) {
                CandidateFinding cf = allCandidates[idx];
                if (!seenClusters.contains(cf.clusterIdx)) {
                    seenClusters.add(cf.clusterIdx);
                    selectedCandidates.add(cf);
                }
            }
        }

        // Insert findings with model provenance and judge reasoning
        for (CandidateFinding cf : selectedCandidates) {
            AFTC_Finding__c finding = new AFTC_Finding__c();
            finding.TestRun__c = testRunId;
            finding.Agent__c = run.Agent__c;
            finding.FindingType__c = cf.findingType;
            finding.AffectedTestCount__c = cf.affectedCount;
            finding.Severity__c = cf.severity;
            finding.FailurePattern__c = cf.failurePattern;
            finding.RootCause__c = cf.rootCause;
            finding.ScriptSection__c = cf.scriptSection;
            finding.Status__c = 'Open';
            finding.AnalysisSource__c = 'LLMJudge';
            finding.SelectedByModel__c = cf.modelName;
            finding.JudgeReasoning__c = cf.judgeReasoning;
            result.findings.add(finding);
        }
        Database.insert(result.findings, AccessLevel.USER_MODE);

        // Phase 3 & 4: Each LLM generates recommendations; Judge picks best per finding
        for (Integer i = 0; i < result.findings.size(); i++) {
            AFTC_Finding__c finding = result.findings[i];
            CandidateFinding cf = selectedCandidates[i];
            List<String> recTexts = new List<String>();
            for (String modelName : analyzerModels) {
                String recJson = generateRecommendationWithModel(finding, scriptContent, modelName);
                if (String.isNotBlank(recJson)) {
                    recTexts.add(recJson);
                }
            }
            if (recTexts.isEmpty()) continue;

            Integer bestIdx = judgeSelectRecommendation(recTexts, cf.rootCause, judgeModel);
            if (bestIdx >= 0 && bestIdx < recTexts.size()) {
                String recPrompt = buildRecommendationPrompt(finding, scriptContent);
                AFTC_Recommendation__c rec = parseAndCreateRecommendation(
                    recTexts[bestIdx], finding, recPrompt
                );
                if (rec != null) {
                    result.recommendations.add(rec);
                }
            }
        }

        if (!result.recommendations.isEmpty()) {
            Database.insert(result.recommendations, AccessLevel.USER_MODE);
            for (AFTC_Finding__c f : result.findings) {
                f.Status__c = 'InProgress';
            }
            Database.update(result.findings, AccessLevel.USER_MODE);
        }

        result.message = result.findings.size() + ' findings, ' + result.recommendations.size() + ' recommendations (LLM Judge)';
        return result;
    }

    private static String analyzeClusterWithModel(
        String findingType,
        List<AFTC_Test_Result__c> cluster,
        String scriptContent,
        String modelName
    ) {
        String prompt = 'Given this Agent Script:\n' + scriptContent + '\n\n'
            + 'These ' + cluster.size() + ' tests failed with pattern: ' + findingType + '\n\n'
            + 'Sample failures:\n';
        Integer sampleCount = Math.min(5, cluster.size());
        for (Integer i = 0; i < sampleCount; i++) {
            AFTC_Test_Result__c f = cluster[i];
            prompt += '- Input: "' + f.TestCase__r.InputUtterance__c + '"'
                + ' | Expected: ' + f.TestCase__r.ExpectedTopic__c
                + ' | Actual: ' + f.ActualTopic__c + '\n';
        }
        prompt += '\nAnalyze the root cause. Consider:\n'
            + '1. Are topic instructions too vague?\n'
            + '2. Are conditional expressions missing edge cases?\n'
            + '3. Are action mappings incomplete?\n'
            + '4. Are guardrails too restrictive or permissive?\n'
            + 'Provide a structured root cause analysis.';

        return callModel(prompt, modelName);
    }

    private static List<Integer> judgeSelectFindings(
        List<CandidateFinding> candidates,
        String judgeModel
    ) {
        String prompt = 'You are a judge reviewing findings from multiple LLM analyzers.\n\n';
        prompt += 'Below are findings (each from a different model). Some may be duplicates or overlapping.\n';
        prompt += 'Select which findings to include for the user. Prefer: unique insights, high quality root cause, no redundancy.\n\n';
        for (Integer i = 0; i < candidates.size(); i++) {
            CandidateFinding cf = candidates[i];
            prompt += '--- Finding ' + i + ' (from ' + cf.modelName + ') ---\n';
            prompt += 'Type: ' + cf.findingType + ' | Severity: ' + cf.severity + ' | Affected: ' + cf.affectedCount + '\n';
            prompt += 'Root cause: ' + cf.rootCause + '\n\n';
        }
        prompt += 'Return ONLY valid JSON: {"selectedIndices": [0, 2, 5], "reasoning": {"0":"why this was selected", "2":"why this was selected"}} ';
        prompt += 'where reasoning keys match the selected indices.';

        String response = callModel(prompt, judgeModel);
        try {
            String jsonStr = extractJson(response);
            Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(jsonStr);
            Object arr = parsed.get('selectedIndices');

            Object reasoningObj = parsed.get('reasoning');
            if (reasoningObj instanceof Map<String, Object>) {
                Map<String, Object> reasoningMap = (Map<String, Object>) reasoningObj;
                for (String key : reasoningMap.keySet()) {
                    Integer idx = Integer.valueOf(key);
                    if (idx >= 0 && idx < candidates.size()) {
                        candidates[idx].judgeReasoning = safeStr(reasoningMap.get(key));
                    }
                }
            }

            if (arr instanceof List<Object>) {
                List<Integer> indices = new List<Integer>();
                for (Object o : (List<Object>) arr) {
                    if (o instanceof Integer) {
                        indices.add((Integer) o);
                    } else if (o instanceof Decimal) {
                        indices.add(((Decimal) o).intValue());
                    }
                }
                return indices;
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Judge findings parse error: ' + e.getMessage());
        }
        return new List<Integer>{ 0 };
    }

    private static String buildRecommendationPrompt(AFTC_Finding__c finding, String currentScript) {
        String rules = AgentScriptRulesProvider.getRules();
        String rulesPrefix = String.isNotBlank(rules)
            ? '# Agent Script Rules & Guide\n\n' + rules + '\n\n---\n\n'
            : '';
        return rulesPrefix + 'Given this Agent Script:\n' + currentScript + '\n\n'
            + 'And this finding:\n'
            + 'Type: ' + finding.FindingType__c + '\n'
            + 'Severity: ' + finding.Severity__c + '\n'
            + 'Pattern: ' + finding.FailurePattern__c + '\n'
            + 'Root Cause: ' + finding.RootCause__c
            + '\n\nGenerate a specific fix. Return ONLY valid JSON (no markdown):\n'
            + '{"currentLines":"exact lines to replace","recommendedLines":"replacement","fullScript":"complete corrected script","reasoning":"why","riskLevel":"Low|Medium|High","expectedImprovement":"description"}';
    }

    private static String generateRecommendationWithModel(
        AFTC_Finding__c finding,
        String currentScript,
        String modelName
    ) {
        String prompt = buildRecommendationPrompt(finding, currentScript);
        return callModel(prompt, modelName);
    }

    private static Integer judgeSelectRecommendation(
        List<String> recommendationJsons,
        String findingContext,
        String judgeModel
    ) {
        String prompt = 'You are a judge. Review these script fix recommendations for a test failure.\n\n';
        prompt += 'Finding context: ' + findingContext + '\n\n';
        for (Integer i = 0; i < recommendationJsons.size(); i++) {
            prompt += '--- Recommendation ' + i + ' ---\n' + recommendationJsons[i] + '\n\n';
        }
        prompt += 'Return ONLY valid JSON: {"bestIndex": 0, "reason": "brief reason"}';

        String response = callModel(prompt, judgeModel);
        try {
            String jsonStr = extractJson(response);
            Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(jsonStr);
            Object idx = parsed.get('bestIndex');
            if (idx instanceof Integer) {
                return (Integer) idx;
            }
            if (idx instanceof Decimal) {
                return ((Decimal) idx).intValue();
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Judge recommendation parse error: ' + e.getMessage());
        }
        return 0;
    }

    private static AFTC_Recommendation__c parseAndCreateRecommendation(
        String jsonResponse,
        AFTC_Finding__c finding,
        String promptSent
    ) {
        try {
            String jsonStr = extractJson(jsonResponse);
            if (String.isBlank(jsonStr) || !jsonStr.startsWith('{')) return null;
            Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(jsonStr);

            AFTC_Recommendation__c rec = new AFTC_Recommendation__c();
            rec.Finding__c = finding.Id;
            rec.Agent__c = finding.Agent__c;
            if (Schema.SObjectType.AFTC_Recommendation__c.fields.getMap().containsKey('PromptSent__c')) {
                rec.PromptSent__c = promptSent;
            }
            rec.CurrentScript__c = safeStr(parsed.get('currentLines'));
            rec.RecommendedScript__c = safeStr(parsed.get('recommendedLines'));
            rec.FullRecommendedScript__c = safeStr(parsed.get('fullScript'));
            rec.Reasoning__c = safeStr(parsed.get('reasoning'));
            rec.RiskLevel__c = safeStr(parsed.get('riskLevel'));
            rec.ExpectedImprovement__c = safeStr(parsed.get('expectedImprovement'));
            rec.Status__c = 'Pending';

            if (String.isBlank(rec.RecommendedScript__c)) return null;

            String currentScript = getLatestScript(finding.Agent__c);
            if (String.isBlank(rec.FullRecommendedScript__c) && String.isNotBlank(currentScript)
                    && String.isNotBlank(rec.CurrentScript__c) && String.isNotBlank(rec.RecommendedScript__c)) {
                Integer idx = currentScript.indexOf(rec.CurrentScript__c);
                if (idx >= 0) {
                    rec.FullRecommendedScript__c = currentScript.substring(0, idx)
                        + rec.RecommendedScript__c
                        + currentScript.substring(idx + rec.CurrentScript__c.length());
                }
            }
            return rec;
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Parse recommendation: ' + e.getMessage());
            return null;
        }
    }

    private static String callModel(String prompt, String modelName) {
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
            request.modelName = String.isNotBlank(modelName) ? modelName : 'sfdc_ai__DefaultGPT4Omni';

            aiplatform.ModelsAPI modelsAPI = new aiplatform.ModelsAPI();
            aiplatform.ModelsAPI.createChatGenerations_Response response =
                modelsAPI.createChatGenerations(request);
            if (response.Code200 != null && response.Code200.generationDetails != null
                    && response.Code200.generationDetails.generations != null
                    && !response.Code200.generationDetails.generations.isEmpty()) {
                return response.Code200.generationDetails.generations[0].content;
            }
        } catch (Exception e) {
            return 'Error: ' + e.getMessage();
        }
        return '';
    }

    private static String extractJson(String s) {
        if (String.isBlank(s)) return '{}';
        s = s.trim();
        if (s.startsWith('```json')) s = s.substring(7).trim();
        else if (s.startsWith('```')) s = s.substring(3).trim();
        if (s.endsWith('```')) s = s.substring(0, s.length() - 3).trim();
        Integer startIdx = s.indexOf('{');
        if (startIdx >= 0) {
            Integer depth = 0;
            for (Integer i = startIdx; i < s.length(); i++) {
                String c = s.substring(i, i + 1);
                if (c == '{') depth++;
                else if (c == '}') { depth--; if (depth == 0) return s.substring(startIdx, i + 1); }
            }
        }
        return s;
    }

    private static String safeStr(Object o) {
        return o == null ? null : (o instanceof String ? (String) o : String.valueOf(o));
    }

    private static Map<String, List<AFTC_Test_Result__c>> clusterFailures(
        List<AFTC_Test_Result__c> failures
    ) {
        Map<String, List<AFTC_Test_Result__c>> clusters = new Map<String, List<AFTC_Test_Result__c>>();
        for (AFTC_Test_Result__c f : failures) {
            String key = determineFailureType(f);
            if (!clusters.containsKey(key)) clusters.put(key, new List<AFTC_Test_Result__c>());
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

    private static String buildPatternDescription(String findingType, List<AFTC_Test_Result__c> cluster) {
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
        return content.substring(idx, Math.min(idx + 1000, content.length()));
    }

    private static String getLatestScript(Id agentId) {
        List<AFTC_Script_Snapshot__c> snapshots = [
            SELECT ScriptContent__c FROM AFTC_Script_Snapshot__c
            WHERE Agent__c = :agentId WITH USER_MODE
            ORDER BY CreatedDate DESC LIMIT 1
        ];
        return snapshots.isEmpty() ? '' : snapshots[0].ScriptContent__c;
    }

    private class CandidateFinding {
        String modelName;
        String findingType;
        Integer affectedCount;
        String severity;
        String failurePattern;
        String rootCause;
        String scriptSection;
        Integer clusterIdx;
        String judgeReasoning;
    }
}
