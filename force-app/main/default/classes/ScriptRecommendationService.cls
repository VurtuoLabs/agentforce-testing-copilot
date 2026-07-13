public with sharing class ScriptRecommendationService {

    public static List<ScriptRecommendationService.PromptPreview> buildPromptPreview(Id testRunId) {
        return buildPromptPreview(testRunId, 'Open');
    }

    public static List<ScriptRecommendationService.PromptPreview> buildPromptPreview(Id testRunId, String statusFilter) {
        String status = String.isNotBlank(statusFilter) ? statusFilter : 'Open';
        List<AFTC_Finding__c> findings = [
            SELECT Id, Agent__c, FindingType__c, Severity__c, AffectedTestCount__c,
                   FailurePattern__c, RootCause__c
            FROM AFTC_Finding__c
            WHERE TestRun__c = :testRunId AND Status__c = :status
            WITH USER_MODE
            ORDER BY Severity__c ASC
        ];
        if (findings.isEmpty()) return new List<ScriptRecommendationService.PromptPreview>();

        Id agentId = findings[0].Agent__c;
        String currentScript = getLatestScript(agentId);
        if (currentScript == null) currentScript = '';

        List<ScriptRecommendationService.PromptPreview> previews = new List<ScriptRecommendationService.PromptPreview>();
        for (AFTC_Finding__c finding : findings) {
            ScriptRecommendationService.PromptPreview p = new ScriptRecommendationService.PromptPreview();
            p.findingType = finding.FindingType__c;
            p.affectedCount = (Integer) finding.AffectedTestCount__c;
            p.prompt = buildPrompt(finding, currentScript, null);
            previews.add(p);
        }
        return previews;
    }

    public static List<AFTC_Recommendation__c> generateRecommendations(Id testRunId, String additionalInstructions) {
        return generateRecommendations(testRunId, additionalInstructions, null, null);
    }

    public static List<AFTC_Recommendation__c> generateRecommendations(Id testRunId, String additionalInstructions, String modelApiName) {
        return generateRecommendations(testRunId, additionalInstructions, modelApiName, null);
    }

    /**
     * @param maxRecommendations When 1, processes only the first (highest-priority) finding. Used for serial autopilot flow.
     */
    public static List<AFTC_Recommendation__c> generateRecommendations(Id testRunId, String additionalInstructions, String modelApiName, Integer maxRecommendations) {
        List<AFTC_Finding__c> findings = [
            SELECT Id, Agent__c, TestRun__c, FindingType__c, Severity__c, AffectedTestCount__c,
                   FailurePattern__c, RootCause__c, ScriptSection__c
            FROM AFTC_Finding__c
            WHERE TestRun__c = :testRunId AND Status__c = 'Open'
            WITH USER_MODE
            ORDER BY Severity__c ASC
        ];

        if (findings.isEmpty()) {
            System.debug(LoggingLevel.WARN, 'ScriptRecommendationService: No Open findings for testRun ' + testRunId + ' - cannot generate recommendations');
            Id autopilotRunIdForLog = null;
            List<AFTC_Test_Run__c> r = [SELECT AutopilotRun__c FROM AFTC_Test_Run__c WHERE Id = :testRunId WITH USER_MODE LIMIT 1];
            if (!r.isEmpty() && r[0].AutopilotRun__c != null) {
                autopilotRunIdForLog = r[0].AutopilotRun__c;
                RecommendationStepLogger.log(autopilotRunIdForLog, testRunId, 'Stopped', 'No Open findings - cannot generate recommendations');
            }
            return new List<AFTC_Recommendation__c>();
        }

        System.debug(LoggingLevel.INFO, 'ScriptRecommendationService: Processing ' + findings.size() + ' Open findings for testRun ' + testRunId + ', maxRecommendations=' + maxRecommendations);
        Integer limitCount = (maxRecommendations != null && maxRecommendations > 0) ? maxRecommendations : findings.size();
        List<AFTC_Finding__c> findingsToProcess = new List<AFTC_Finding__c>();
        for (Integer i = 0; i < findings.size() && i < limitCount; i++) {
            findingsToProcess.add(findings[i]);
        }

        Id agentId = findings[0].Agent__c;
        String currentScript = getLatestScript(agentId);
        if (currentScript == null) currentScript = '';

        String extra = String.isNotBlank(additionalInstructions) ? additionalInstructions.trim() : null;

        // Get iteration context for multi-step pipeline
        Id autopilotRunId = null;
        Integer currentIteration = 1;
        List<AFTC_Test_Run__c> runs = [
            SELECT AutopilotRun__c, IterationNumber__c
            FROM AFTC_Test_Run__c
            WHERE Id = :testRunId WITH USER_MODE LIMIT 1
        ];
        if (!runs.isEmpty() && runs[0].AutopilotRun__c != null) {
            autopilotRunId = runs[0].AutopilotRun__c;
            currentIteration = runs[0].IterationNumber__c != null ? runs[0].IterationNumber__c.intValue() : 1;
        }

        List<AFTC_Recommendation__c> recommendations = new List<AFTC_Recommendation__c>();
        for (AFTC_Finding__c finding : findingsToProcess) {
            AFTC_Recommendation__c rec = generateForFindingMultiStep(
                finding, currentScript, extra, modelApiName, autopilotRunId, currentIteration, testRunId
            );
            if (rec != null) {
                recommendations.add(rec);
            } else {
                System.debug(LoggingLevel.WARN, 'ScriptRecommendationService: generateForFindingMultiStep returned null for finding ' + finding.Id + ' (type=' + finding.FindingType__c + ')');
            }
        }

        if (recommendations.isEmpty() && !findingsToProcess.isEmpty() && autopilotRunId != null) {
            RecommendationStepLogger.log(autopilotRunId, testRunId, 'Generating recommendation',
                'All ' + findingsToProcess.size() + ' finding(s) failed to produce valid recommendation (see prior log entries for parse/LLM errors)');
        }

        List<AFTC_Recommendation__c> inserted = new List<AFTC_Recommendation__c>();
        if (!recommendations.isEmpty()) {
            List<AFTC_Recommendation__c> toInsert = new List<AFTC_Recommendation__c>();
            for (AFTC_Recommendation__c rec : recommendations) {
                if (rec.Finding__c != null) {
                    toInsert.add(rec);
                }
            }
            if (!toInsert.isEmpty()) {
                try {
                    Database.insert(toInsert, AccessLevel.USER_MODE);
                    inserted.addAll(toInsert);
                    Set<Id> insertedForFindings = new Set<Id>();
                    for (AFTC_Recommendation__c rec : toInsert) insertedForFindings.add(rec.Finding__c);
                    List<AFTC_Finding__c> toUpdate = new List<AFTC_Finding__c>();
                    for (AFTC_Finding__c f : findingsToProcess) {
                        if (insertedForFindings.contains(f.Id)) {
                            f.Status__c = 'InProgress';
                            toUpdate.add(f);
                        }
                    }
                    if (!toUpdate.isEmpty()) {
                        Database.update(toUpdate, AccessLevel.USER_MODE);
                    }
                } catch (DmlException e) {
                    if (e.getMessage().contains('ENTITY_IS_DELETED')) {
                        inserted.addAll(recoverDeletedFindingsAndRetry(toInsert, findingsToProcess));
                    } else if (e.getMessage().contains('INVALID_CROSS_REFERENCE_KEY')) {
                        System.debug(LoggingLevel.WARN, 'ScriptRecommendationService: Insert failed - referenced record permanently deleted: ' + e.getMessage());
                    } else {
                        throw e;
                    }
                }
            }
        }

        return inserted;
    }

    /**
     * Undeletes soft-deleted findings referenced by recommendations, then retries insert.
     * Findings are consistently soft-deleted by an external process (Flow/automation) during
     * the ~3 min LLM pipeline. Without recovery, fully-generated recommendations are lost.
     */
    private static List<AFTC_Recommendation__c> recoverDeletedFindingsAndRetry(
        List<AFTC_Recommendation__c> toInsert, List<AFTC_Finding__c> findingsToProcess
    ) {
        Set<Id> findingIds = new Set<Id>();
        for (AFTC_Recommendation__c rec : toInsert) {
            if (rec.Finding__c != null) findingIds.add(rec.Finding__c);
        }
        try {
            List<AFTC_Finding__c> deletedFindings = [
                SELECT Id FROM AFTC_Finding__c WHERE Id IN :findingIds AND IsDeleted = true ALL ROWS
            ];
            if (deletedFindings.isEmpty()) {
                System.debug(LoggingLevel.WARN, 'ScriptRecommendationService: ENTITY_IS_DELETED but no soft-deleted findings found — referenced test run or agent may be deleted');
                return new List<AFTC_Recommendation__c>();
            }
            Database.undelete(deletedFindings, AccessLevel.SYSTEM_MODE);
            System.debug(LoggingLevel.INFO, 'ScriptRecommendationService: Recovered ' + deletedFindings.size() + ' soft-deleted finding(s), retrying recommendation insert');

            Database.insert(toInsert, AccessLevel.USER_MODE);
        } catch (Exception retryEx) {
            System.debug(LoggingLevel.WARN, 'ScriptRecommendationService: Recovery insert failed: ' + retryEx.getMessage());
            return new List<AFTC_Recommendation__c>();
        }

        // Best-effort: update finding status. Failures here must not discard the inserted recommendation.
        try {
            Set<Id> insertedForFindings = new Set<Id>();
            for (AFTC_Recommendation__c rec : toInsert) insertedForFindings.add(rec.Finding__c);
            List<AFTC_Finding__c> toUpdate = new List<AFTC_Finding__c>();
            for (AFTC_Finding__c f : findingsToProcess) {
                if (insertedForFindings.contains(f.Id)) {
                    f.Status__c = 'InProgress';
                    toUpdate.add(f);
                }
            }
            if (!toUpdate.isEmpty()) {
                Database.update(toUpdate, AccessLevel.SYSTEM_MODE);
            }
        } catch (Exception updateEx) {
            System.debug(LoggingLevel.WARN, 'ScriptRecommendationService: Finding status update after recovery failed (recommendation was saved): ' + updateEx.getMessage());
        }
        return toInsert;
    }

    public class PromptPreview {
        @AuraEnabled public String findingType;
        @AuraEnabled public Integer affectedCount;
        @AuraEnabled public String prompt;
    }

    private static String buildPrompt(AFTC_Finding__c finding, String currentScript, String additionalInstructions) {
        String rules = AgentScriptRulesProvider.getRules();
        String rulesPrefix = String.isNotBlank(rules)
            ? '# Agent Script Rules & Guide\n\n' + rules + '\n\n---\n\n'
            : '';
        return rulesPrefix + 'Given this Agent Script:\n' + currentScript + '\n\n'
            + 'And this finding:\n'
            + 'Type: ' + finding.FindingType__c + '\n'
            + 'Severity: ' + finding.Severity__c + '\n'
            + 'Affected Tests: ' + finding.AffectedTestCount__c + '\n'
            + 'Pattern: ' + finding.FailurePattern__c + '\n'
            + 'Root Cause: ' + finding.RootCause__c
            + (String.isNotBlank(additionalInstructions) ? '\n\nAdditional instructions:\n' + additionalInstructions : '')
            + '\n\n--- FIX STRATEGY ---\n'
            + 'Agent Script is executable logic. Prefer script constructs over long instructions.\n'
            + '- Conditional behavior → use instructions:-> with if/else\n'
            + '- Fetch data before reasoning → run @actions.X at top of instructions:->\n'
            + '- Actions only in certain states → available when @variables.condition\n'
            + '- State-dependent routing → transition to @topic.X in instructions:->\n'
            + 'VARIABLES: Feel free to add new variables (e.g., mutable boolean = False) when needed for determinism.\n'
            + 'ACTIONS: Do NOT add any action not already in the script. Only use existing @actions.*, @utils.*, @topic.*.\n'
            + 'Use instructions:-> when you need if/else, run, or transition. AVOID long prose for deterministic logic.\n'
            + '---\n\n'
            + 'Generate a specific fix. Return ONLY a single valid JSON OBJECT (not an array, not wrapped in markdown or code blocks).\n\n'
            + 'Required format - a single object with these exact keys:\n'
            + '{"currentLines":"exact lines to replace","recommendedLines":"replacement","fullScript":"complete corrected script","reasoning":"why","riskLevel":"Low|Medium|High","expectedImprovement":"description"}\n\n'
            + '1. "currentLines": EXACT script lines to replace - copy from the script above character-for-character\n'
            + '2. "recommendedLines": replacement script lines with your fix\n'
            + '3. "fullScript": REQUIRED - the COMPLETE corrected agent script from start to end with your fix applied\n'
            + '4. "reasoning": why this fixes the issue\n'
            + '5. "riskLevel": "Low", "Medium", or "High"\n'
            + '6. "expectedImprovement": estimated fix description\n\n'
            + 'CRITICAL: Return a single JSON object only. No ```json, no markdown, no arrays. fullScript must be the complete agent script.';
    }

    private static String buildRecommendationPromptWithoutRules(
        AFTC_Finding__c finding, String currentScript, String additionalInstructions,
        String testResultSummary, String previousFixSummary, String effectiveRootCause
    ) {
        String rules = AgentScriptRulesProvider.getRules();
        String rulesPrefix = String.isNotBlank(rules)
            ? '# Agent Script Rules & Guide\n\n' + rules + '\n\n---\n\n'
            : '';
        String rootCause = String.isNotBlank(effectiveRootCause) ? effectiveRootCause : finding.RootCause__c;
        String buf = rulesPrefix + 'Given this Agent Script:\n' + currentScript + '\n\n'
            + 'And this finding:\n'
            + 'Type: ' + finding.FindingType__c + '\n'
            + 'Severity: ' + finding.Severity__c + '\n'
            + 'Affected Tests: ' + finding.AffectedTestCount__c + '\n'
            + 'Pattern: ' + finding.FailurePattern__c + '\n'
            + 'Root Cause: ' + (String.isNotBlank(rootCause) ? rootCause : '');

        if (String.isNotBlank(testResultSummary)) {
            buf += '\n\nTest run summary (passed + failed):\n' + testResultSummary;
        }
        if (String.isNotBlank(previousFixSummary)) {
            buf += '\n\nWhat was fixed in previous iteration(s):\n' + previousFixSummary;
        }
        if (String.isNotBlank(additionalInstructions)) {
            buf += '\n\nAdditional instructions:\n' + additionalInstructions;
        }

        buf += '\n\n--- FIX STRATEGY ---\n'
            + 'Agent Script is executable logic. Prefer script constructs over long instructions.\n'
            + '- Conditional behavior → use instructions:-> with if/else\n'
            + '- Fetch data before reasoning → run @actions.X at top of instructions:->\n'
            + '- Actions only in certain states → available when @variables.condition\n'
            + '- State-dependent routing → transition to @topic.X in instructions:->\n'
            + 'VARIABLES: Feel free to add new variables (e.g., mutable boolean = False) when needed for determinism.\n'
            + 'ACTIONS: Do NOT add any action not already in the script. Only use existing @actions.*, @utils.*, @topic.*.\n'
            + 'Use instructions:-> when you need if/else, run, or transition. AVOID long prose for deterministic logic.\n'
            + '---\n\n'
            + 'Generate a specific fix. Return ONLY a single valid JSON OBJECT (not an array, not wrapped in markdown or code blocks).\n\n'
            + 'Required format - a single object with these exact keys:\n'
            + '{"currentLines":"exact lines to replace","recommendedLines":"replacement","fullScript":"complete corrected script","reasoning":"why","riskLevel":"Low|Medium|High","expectedImprovement":"description"}\n\n'
            + '1. "currentLines": EXACT script lines to replace - copy from the script above character-for-character\n'
            + '2. "recommendedLines": replacement script lines with your fix\n'
            + '3. "fullScript": REQUIRED - the COMPLETE corrected agent script from start to end with your fix applied\n'
            + '4. "reasoning": why this fixes the issue\n'
            + '5. "riskLevel": "Low", "Medium", or "High"\n'
            + '6. "expectedImprovement": estimated fix description\n\n'
            + 'CRITICAL: Return a single JSON object only. No ```json, no markdown, no arrays. fullScript must be the complete agent script.';
        return buf;
    }

    /**
     * Multi-step pipeline: (1a) summarize previous fixes if iter 2+, (1b) summarize test results,
     * (2) generate recommendation, (3) validate/fix script against Agent Script rules.
     * autopilotRunId is used for logging when present (test team UI).
     */
    private static AFTC_Recommendation__c generateForFindingMultiStep(
        AFTC_Finding__c finding, String currentScript, String additionalInstructions, String modelApiName,
        Id autopilotRunId, Integer currentIteration, Id testRunId
    ) {
        List<AFTC_Finding__c> stillExists = [
            SELECT Id FROM AFTC_Finding__c WHERE Id = :finding.Id WITH USER_MODE LIMIT 1
        ];
        if (stillExists.isEmpty()) {
            System.debug(LoggingLevel.WARN, 'ScriptRecommendationService: Finding ' + finding.Id + ' was deleted before pipeline - skipping');
            return null;
        }

        String previousFixSummary = '';
        if (currentIteration > 1 && autopilotRunId != null) {
            previousFixSummary = AutopilotContextService.summarizePreviousFixes(autopilotRunId, currentIteration, modelApiName, testRunId);
        }

        String testResultSummary = TestResultSummarizationService.summarizeTestResults(testRunId, modelApiName, null, autopilotRunId);

        String effectiveRootCause = RootCauseSummarizationService.summarizeRootCause(
            finding.RootCause__c, modelApiName, autopilotRunId, testRunId);

        if (autopilotRunId != null) {
            RecommendationStepLogger.log(autopilotRunId, testRunId, 'Generating recommendation',
                'Sending finding + script + summaries to LLM');
        }
        String prompt = buildRecommendationPromptWithoutRules(
            finding, currentScript, additionalInstructions, testResultSummary, previousFixSummary, effectiveRootCause
        );
        prompt = AutopilotContextService.prependContext(finding.TestRun__c, prompt, 'recommendation');

        try {
            String response = callModelsApi(prompt, modelApiName);
            ParseResult result = parseRecommendation(response, finding, currentScript, prompt);
            if (result.rec != null) {
                if (autopilotRunId != null) {
                    RecommendationStepLogger.log(autopilotRunId, testRunId, 'Validating script',
                        'Applying Agent Script rules to fix syntax');
                }
                String validatedScript = validateAndFixScript(result.rec.FullRecommendedScript__c, modelApiName);
                if (String.isNotBlank(validatedScript)) {
                    result.rec.FullRecommendedScript__c = validatedScript;
                }
                return result.rec;
            }

            String errMsg = String.isNotBlank(result.parseError) ? result.parseError : 'Invalid JSON format';
            String retryPrompt = prompt + '\n\n[RETRY] Your previous response failed to parse as JSON. Error: '
                + errMsg + '. Return ONLY a single valid JSON object with keys: currentLines, recommendedLines, fullScript, reasoning, riskLevel, expectedImprovement. No markdown, no code blocks, no arrays.';
            String retryResponse = callModelsApi(retryPrompt, modelApiName);
            ParseResult retryResult = parseRecommendation(retryResponse, finding, currentScript, retryPrompt);
            if (retryResult.rec != null) {
                if (autopilotRunId != null) {
                    RecommendationStepLogger.log(autopilotRunId, testRunId, 'Validating script',
                        'Applying Agent Script rules to fix syntax');
                }
                String validatedScript = validateAndFixScript(retryResult.rec.FullRecommendedScript__c, modelApiName);
                if (String.isNotBlank(validatedScript)) {
                    retryResult.rec.FullRecommendedScript__c = validatedScript;
                }
                return retryResult.rec;
            }
            String failReason = String.isNotBlank(retryResult.parseError) ? retryResult.parseError : 'LLM response could not be parsed';
            if (autopilotRunId != null) {
                RecommendationStepLogger.log(autopilotRunId, testRunId, 'Generating recommendation',
                    'Failed: ' + failReason);
            }
            System.debug(LoggingLevel.WARN, 'ScriptRecommendationService: Both parse attempts failed for finding ' + finding.Id + ': ' + failReason);
            return null;
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Failed to generate recommendation: ' + e.getMessage());
            if (autopilotRunId != null) {
                RecommendationStepLogger.log(autopilotRunId, testRunId, 'Generating recommendation',
                    'Error: ' + (e.getMessage().length() > 200 ? e.getMessage().substring(0, 200) + '...' : e.getMessage()));
            }
            return null;
        }
    }

    /**
     * Sends script + Agent Script rules to LLM to fix syntax errors. Returns corrected script or original on failure.
     */
    private static String validateAndFixScript(String fullScript, String modelApiName) {
        if (String.isBlank(fullScript)) return fullScript;

        String rules = AgentScriptRulesProvider.getRules();
        if (String.isBlank(rules)) return fullScript;

        String prompt = 'Here is an Agent Script that may have syntax errors. Apply the rules below and return ONLY the corrected script. '
            + 'Preserve logic; fix indentation, block order, naming, and any syntax issues. Do not wrap in markdown or code blocks.\n\n'
            + '--- AGENT SCRIPT RULES ---\n' + rules + '\n\n--- END RULES ---\n\n'
            + '--- SCRIPT TO FIX ---\n' + fullScript + '\n\n--- END ---\n\n'
            + 'Return ONLY the corrected Agent Script, nothing else.';

        try {
            String response = callModelsApi(prompt, modelApiName);
            if (String.isNotBlank(response)) {
                String cleaned = response.trim();
                if (cleaned.startsWith('```')) {
                    Integer start = cleaned.indexOf('\n') + 1;
                    Integer endIdx = cleaned.lastIndexOf('```');
                    if (endIdx > start) cleaned = cleaned.substring(start, endIdx).trim();
                }
                if (cleaned.length() > 50) return cleaned;
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'ScriptRecommendationService.validateAndFixScript: ' + e.getMessage());
        }
        return fullScript;
    }

    private class ParseResult {
        AFTC_Recommendation__c rec;
        String parseError;
    }

    private static String extractJsonFromResponse(String response) {
        if (String.isBlank(response)) return '{}';
        String s = response.trim();
        if (s.startsWith('```json')) {
            s = s.substring(7).trim();
        } else if (s.startsWith('```')) {
            s = s.substring(3).trim();
        }
        if (s.endsWith('```')) {
            s = s.substring(0, s.length() - 3).trim();
        }
        Integer startIdx = s.indexOf('{');
        if (startIdx >= 0) {
            Integer depth = 0;
            for (Integer i = startIdx; i < s.length(); i++) {
                String c = s.substring(i, i + 1);
                if (c == '{') depth++;
                else if (c == '}') {
                    depth--;
                    if (depth == 0) {
                        return s.substring(startIdx, i + 1);
                    }
                }
            }
        }
        return s;
    }

    private static String safeGetString(Map<String, Object> m, String key) {
        Object val = m.get(key);
        if (val == null) return null;
        return val instanceof String ? (String) val : String.valueOf(val);
    }

    private static ParseResult parseRecommendation(
        String jsonResponse, AFTC_Finding__c finding, String currentScript, String promptSent
    ) {
        ParseResult result = new ParseResult();
        result.rec = null;
        result.parseError = null;
        try {
            String jsonStr = extractJsonFromResponse(jsonResponse);
            if (String.isBlank(jsonStr) || !jsonStr.startsWith('{')) {
                result.parseError = 'Response was empty or did not start with {';
                return result;
            }
            Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(jsonStr);
            if (parsed == null || parsed.isEmpty()) {
                result.parseError = 'Parsed object was empty';
                return result;
            }

            AFTC_Recommendation__c rec = new AFTC_Recommendation__c();
            rec.Finding__c = finding.Id;
            rec.Agent__c = finding.Agent__c;
            if (Schema.SObjectType.AFTC_Recommendation__c.fields.getMap().containsKey('PromptSent__c')) {
                rec.PromptSent__c = promptSent;
            }
            rec.CurrentScript__c = safeGetString(parsed, 'currentLines');
            rec.RecommendedScript__c = safeGetString(parsed, 'recommendedLines');
            rec.FullRecommendedScript__c = safeGetString(parsed, 'fullScript');
            rec.Reasoning__c = safeGetString(parsed, 'reasoning');
            rec.RiskLevel__c = safeGetString(parsed, 'riskLevel');
            rec.ExpectedImprovement__c = safeGetString(parsed, 'expectedImprovement');
            rec.Status__c = 'Pending';

            if (String.isBlank(rec.RecommendedScript__c)) {
                result.parseError = 'recommendedLines was missing or empty';
                System.debug(LoggingLevel.WARN, 'ScriptRecommendationService.parseRecommendation: ' + result.parseError + '; jsonStr length=' + (jsonStr != null ? jsonStr.length() : 0));
                return result;
            }

            // Fallback: if LLM did not return fullScript, build it by replacing the section
            if (String.isBlank(rec.FullRecommendedScript__c) && String.isNotBlank(currentScript)
                    && String.isNotBlank(rec.CurrentScript__c) && String.isNotBlank(rec.RecommendedScript__c)) {
                Integer idx = currentScript.indexOf(rec.CurrentScript__c);
                if (idx >= 0) {
                    rec.FullRecommendedScript__c = currentScript.substring(0, idx)
                        + rec.RecommendedScript__c
                        + currentScript.substring(idx + rec.CurrentScript__c.length());
                }
            }
            result.rec = rec;
            return result;
        } catch (Exception e) {
            result.parseError = e.getMessage();
            System.debug(LoggingLevel.ERROR, 'ScriptRecommendationService.parseRecommendation failed: ' + e.getMessage() + '; jsonResponse (first 500 chars): ' + (String.isNotBlank(jsonResponse) ? jsonResponse.substring(0, Math.min(500, jsonResponse.length())) : 'null'));
            return result;
        }
    }

    private static String callModelsApi(String prompt) {
        return callModelsApi(prompt, null);
    }

    private static String callModelsApi(String prompt, String modelApiName) {
        String effectiveModel = String.isNotBlank(modelApiName) ? modelApiName : 'sfdc_ai__DefaultGPT4Omni';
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
            return response.Code200.generationDetails.generations[0].content;
        }
        System.debug(LoggingLevel.WARN, 'ScriptRecommendationService.callModelsApi: Models API returned no generations (model=' + effectiveModel + ')');
        return '{}';
    }

    private static String getLatestScript(Id agentId) {
        List<AFTC_Script_Snapshot__c> snapshots = [
            SELECT ScriptContent__c FROM AFTC_Script_Snapshot__c
            WHERE Agent__c = :agentId WITH USER_MODE
            ORDER BY CreatedDate DESC LIMIT 1
        ];
        return snapshots.isEmpty() ? '' : snapshots[0].ScriptContent__c;
    }

}
