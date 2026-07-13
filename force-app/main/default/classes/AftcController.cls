public with sharing class AftcController {

    private static final List<Map<String, String>> DEFAULT_MODEL_OPTIONS = new List<Map<String, String>>{
        new Map<String, String>{ 'label' => 'GPT-4o mini (default, fast)', 'value' => 'sfdc_ai__DefaultOpenAIGPT4OmniMini' },
        new Map<String, String>{ 'label' => 'GPT-4o', 'value' => 'sfdc_ai__DefaultGPT4Omni' },
        new Map<String, String>{ 'label' => 'GPT-4.1', 'value' => 'sfdc_ai__DefaultGPT41' },
        new Map<String, String>{ 'label' => 'GPT-4.1 Mini', 'value' => 'sfdc_ai__DefaultGPT41Mini' },
        new Map<String, String>{ 'label' => 'Claude Sonnet 4 (Bedrock)', 'value' => 'sfdc_ai__DefaultBedrockAnthropicClaude4Sonnet' },
        new Map<String, String>{ 'label' => 'Claude Sonnet 4.5 (Bedrock)', 'value' => 'sfdc_ai__DefaultBedrockAnthropicClaude45Sonnet' },
        new Map<String, String>{ 'label' => 'Claude Haiku 4.5 (Bedrock)', 'value' => 'sfdc_ai__DefaultBedrockAnthropicClaude45Haiku' },
        new Map<String, String>{ 'label' => 'Gemini 2.5 Flash (Vertex AI)', 'value' => 'sfdc_ai__DefaultVertexAIGemini25Flash001' },
        new Map<String, String>{ 'label' => 'Gemini 2.5 Pro (Vertex AI)', 'value' => 'sfdc_ai__DefaultVertexAIGeminiPro25' }
    };

    @AuraEnabled(cacheable=true)
    public static List<Map<String, String>> getModelOptions() {
        List<AFTC_LLM_Model__c> models = [
            SELECT Id, ModelApiName__c, Label__c, SortOrder__c
            FROM AFTC_LLM_Model__c
            WHERE IsActive__c = true
            WITH USER_MODE
            ORDER BY SortOrder__c ASC NULLS LAST, Label__c ASC
        ];
        if (models.isEmpty()) {
            return DEFAULT_MODEL_OPTIONS;
        }
        List<Map<String, String>> options = new List<Map<String, String>>();
        for (AFTC_LLM_Model__c m : models) {
            options.add(new Map<String, String>{
                'label' => m.Label__c,
                'value' => m.ModelApiName__c
            });
        }
        return options;
    }

    @AuraEnabled(cacheable=true)
    public static List<AFTC_Agent__c> getAgents() {
        return [
            SELECT Id, Name, ApiName__c, TopicCount__c, ActionCount__c,
                   GuardrailCount__c, ScriptHash__c, LastSyncedAt__c
            FROM AFTC_Agent__c
            WITH USER_MODE
            ORDER BY LastSyncedAt__c DESC
            LIMIT 50
        ];
    }

    @AuraEnabled(cacheable=true)
    public static AFTC_Agent__c getAgentDetail(Id agentId) {
        List<AFTC_Agent__c> agents = [
            SELECT Id, Name, ApiName__c, MetadataJSON__c, TopicCount__c,
                   ActionCount__c, GuardrailCount__c, ScriptHash__c, LastSyncedAt__c,
                   SupportedTestModes__c
            FROM AFTC_Agent__c
            WHERE Id = :agentId
            WITH USER_MODE
            LIMIT 1
        ];
        return agents.isEmpty() ? null : agents[0];
    }

    @AuraEnabled(cacheable=true)
    public static List<AFTC_Test_Suite__c> getTestSuites(Id agentId) {
        return [
            SELECT Id, Name, Agent__c, Categories__c, GenerationModel__c, TotalCases__c, GenerationStatus__c, ExpectedCases__c
            FROM AFTC_Test_Suite__c
            WHERE Agent__c = :agentId
            WITH USER_MODE
            ORDER BY CreatedDate DESC
        ];
    }

    @AuraEnabled(cacheable=true)
    public static List<AFTC_Test_Run__c> getRecentRuns() {
        return [
            SELECT Id, Name, Agent__r.Name, TestSuite__r.Name, RunType__c,
                   Status__c, TotalCases__c, PassedCount__c, FailedCount__c,
                   SkippedCount__c, PassRate__c, StartedAt__c, CompletedAt__c,
                   Duration__c, TokensUsed__c, EstimatedCost__c
            FROM AFTC_Test_Run__c
            WITH USER_MODE
            ORDER BY StartedAt__c DESC
            LIMIT 20
        ];
    }

    @AuraEnabled(cacheable=true)
    public static List<AFTC_Test_Result__c> getTestResults(Id testRunId) {
        return [
            SELECT Id, Name, TestCase__r.Name, TestCase__r.ExternalId__c, TestCase__r.Category__c,
                   TestCase__r.InputUtterance__c, TestCase__r.ExpectedOutcome__c, Status__c, ActualTopic__c,
                   TopicMatch__c, ActionMatch__c, ResponseRating__c,
                   InstructionAdherence__c, LatencyMs__c, FailureReason__c,
                   PIIDetected__c, IsMultiTurn__c, TurnsPassed__c, TurnsTotal__c,
                   ConversationLog__c, EvaluationReasoning__c, JudgeReasoning__c,
                   JudgeConfidence__c, JudgeComment__c, AverageConfidence__c,
                   AgentResponse__c, ScreenshotFileId__c, VisualStatus__c
            FROM AFTC_Test_Result__c
            WHERE TestRun__c = :testRunId
            WITH USER_MODE
            ORDER BY Status__c ASC
            LIMIT 2000
        ];
    }

    @AuraEnabled(cacheable=true)
    public static Map<String, Id> getContextFromRecord(Id recordId, String objectApiName) {
        Map<String, Id> result = new Map<String, Id>();
        if (recordId == null || String.isBlank(objectApiName)) return result;
        if (objectApiName == 'AFTC_Finding__c') {
            List<AFTC_Finding__c> findings = [
                SELECT Id, Agent__c, TestRun__c FROM AFTC_Finding__c
                WHERE Id = :recordId WITH USER_MODE LIMIT 1
            ];
            if (!findings.isEmpty()) {
                result.put('agentId', findings[0].Agent__c);
                result.put('testRunId', findings[0].TestRun__c);
            }
        } else if (objectApiName == 'AFTC_Test_Result__c') {
            List<AFTC_Test_Result__c> results = [
                SELECT Id, TestRun__c, TestRun__r.Agent__c FROM AFTC_Test_Result__c
                WHERE Id = :recordId WITH USER_MODE LIMIT 1
            ];
            if (!results.isEmpty() && results[0].TestRun__r != null) {
                result.put('agentId', results[0].TestRun__r.Agent__c);
                result.put('testRunId', results[0].TestRun__c);
            }
        }
        return result;
    }

    @AuraEnabled(cacheable=true)
    public static List<AFTC_Finding__c> getFindings(Id testRunId) {
        return getFindingsBySource(testRunId, 'Standard');
    }

    @AuraEnabled(cacheable=true)
    public static List<AFTC_Finding__c> getFindingsBySource(Id testRunId, String analysisSource) {
        if (testRunId == null) return new List<AFTC_Finding__c>();
        String promptField = Schema.SObjectType.AFTC_Finding__c.fields.getMap().containsKey('PromptSent__c')
            ? ', PromptSent__c' : '';
        String soql = 'SELECT Id, Name, FindingType__c, Severity__c, AffectedTestCount__c,'
            + ' FailurePattern__c, RootCause__c, ScriptSection__c, Status__c, AnalysisSource__c,'
            + ' SelectedByModel__c, JudgeReasoning__c' + promptField
            + ' FROM AFTC_Finding__c WHERE TestRun__c = :testRunId';
        if (analysisSource == 'Standard') {
            soql += ' AND (AnalysisSource__c = \'Standard\' OR AnalysisSource__c = \'Custom\' OR AnalysisSource__c = null)';
        } else if (String.isNotBlank(analysisSource)) {
            soql += ' AND AnalysisSource__c = :analysisSource';
        }
        soql += ' WITH USER_MODE ORDER BY Severity__c ASC';
        return Database.query(soql);
    }

    @AuraEnabled(cacheable=true)
    public static List<AFTC_Recommendation__c> getPendingRecommendations(Id agentId) {
        String promptField = Schema.SObjectType.AFTC_Recommendation__c.fields.getMap().containsKey('PromptSent__c')
            ? ', PromptSent__c' : '';
        String soql = 'SELECT Id, Name, Finding__c, Finding__r.FindingType__c, Finding__r.FailurePattern__c,'
            + ' CurrentScript__c, RecommendedScript__c, FullRecommendedScript__c, Reasoning__c,'
            + ' RiskLevel__c, ExpectedImprovement__c, Status__c' + promptField
            + ' FROM AFTC_Recommendation__c WHERE Agent__c = :agentId AND Status__c = \'Pending\''
            + ' WITH USER_MODE ORDER BY Finding__r.Severity__c ASC';
        return (List<AFTC_Recommendation__c>) Database.query(soql);
    }

    @AuraEnabled(cacheable=true)
    public static List<AFTC_Recommendation__c> getRecommendationsForTestRun(Id testRunId) {
        if (testRunId == null) return new List<AFTC_Recommendation__c>();
        String promptField = Schema.SObjectType.AFTC_Recommendation__c.fields.getMap().containsKey('PromptSent__c')
            ? ', PromptSent__c' : '';
        String soql = 'SELECT Id, Name, Finding__c, Finding__r.FindingType__c, Finding__r.FailurePattern__c,'
            + ' CurrentScript__c, RecommendedScript__c, FullRecommendedScript__c, Reasoning__c,'
            + ' RiskLevel__c, ExpectedImprovement__c, Status__c' + promptField
            + ' FROM AFTC_Recommendation__c WHERE Finding__r.TestRun__c = :testRunId AND Status__c = \'Pending\''
            + ' WITH USER_MODE ORDER BY Finding__r.Severity__c ASC';
        return (List<AFTC_Recommendation__c>) Database.query(soql);
    }

    @AuraEnabled(cacheable=true)
    public static List<AFTC_Script_Snapshot__c> getScriptSnapshots(Id agentId) {
        return [
            SELECT Id, Name, SnapshotType__c, Hash__c, CreatedDate
            FROM AFTC_Script_Snapshot__c
            WHERE Agent__c = :agentId
            WITH USER_MODE
            ORDER BY CreatedDate DESC
            LIMIT 20
        ];
    }

    @AuraEnabled(cacheable=true)
    public static String getLatestScriptContent(Id agentId) {
        if (agentId == null) return '';
        List<AFTC_Script_Snapshot__c> snapshots = [
            SELECT ScriptContent__c FROM AFTC_Script_Snapshot__c
            WHERE Agent__c = :agentId WITH USER_MODE
            ORDER BY CreatedDate DESC LIMIT 1
        ];
        return snapshots.isEmpty() ? '' : (snapshots[0].ScriptContent__c != null ? snapshots[0].ScriptContent__c : '');
    }

    @AuraEnabled(cacheable=true)
    public static List<AFTC_Script_Change__c> getScriptChanges(Id agentId) {
        return [
            SELECT Id, Name, DeployStatus__c, ImprovementDelta__c,
                   Recommendation__r.Name, RevalidationRun__r.PassRate__c,
                   CreatedDate
            FROM AFTC_Script_Change__c
            WHERE Agent__c = :agentId
            WITH USER_MODE
            ORDER BY CreatedDate DESC
        ];
    }

    @AuraEnabled
    public static List<Map<String, String>> discoverOrgAgents() {
        return AgentParserService.listAllBots();
    }

    @AuraEnabled(cacheable=true)
    public static Id getAgentFromTestRun(Id testRunId) {
        if (testRunId == null) return null;
        List<AFTC_Test_Run__c> runs = [
            SELECT Agent__c FROM AFTC_Test_Run__c
            WHERE Id = :testRunId WITH USER_MODE LIMIT 1
        ];
        return runs.isEmpty() ? null : runs[0].Agent__c;
    }

    @AuraEnabled(cacheable=true)
    public static List<AFTC_Test_Run__c> getRunsByAgent(Id agentId) {
        return [
            SELECT Id, Name, Agent__r.Name, TestSuite__r.Name, RunType__c,
                   Status__c, TotalCases__c, PassedCount__c, FailedCount__c,
                   SkippedCount__c, PassRate__c, StartedAt__c, CompletedAt__c,
                   Duration__c, TokensUsed__c, EstimatedCost__c
            FROM AFTC_Test_Run__c
            WHERE Agent__c = :agentId
            WITH USER_MODE
            ORDER BY StartedAt__c DESC
            LIMIT 20
        ];
    }

    @AuraEnabled
    public static List<Id> syncMultipleAgents(List<String> botDeveloperNames) {
        List<Id> agentIds = new List<Id>();
        for (String devName : botDeveloperNames) {
            AFTC_Agent__c agent = AgentParserService.parseAgent(devName);
            agentIds.add(agent.Id);
        }
        return agentIds;
    }

    @AuraEnabled
    public static Id syncAgent(String botDeveloperName) {
        AFTC_Agent__c agent = AgentParserService.parseAgent(botDeveloperName);
        return agent.Id;
    }

    @AuraEnabled
    public static Id startTestGeneration(Id agentId, String suiteName, List<String> categories, Integer casesPerCategory, String modelApiName, String domainContext, String additionalInstructions) {
        return startTestGenerationWithOptions(agentId, suiteName, categories, casesPerCategory, modelApiName, domainContext, additionalInstructions, false);
    }

    @AuraEnabled
    public static Id startTestGenerationWithOptions(Id agentId, String suiteName, List<String> categories, Integer casesPerCategory, String modelApiName, String domainContext, String additionalInstructions, Boolean multiTurnEnabled) {
        List<String> cats = (categories != null && !categories.isEmpty())
            ? categories
            : TestGenerationService.getCategories();
        Integer casesPer = (casesPerCategory != null && casesPerCategory > 0) ? Math.min(casesPerCategory, 300) : 10;
        AFTC_Test_Suite__c suite = TestGenerationService.createTestSuite(agentId, suiteName, cats, modelApiName);
        suite.GenerationStatus__c = 'Generating';
        suite.ExpectedCases__c = cats.size() * casesPer;
        Database.update(suite, AccessLevel.USER_MODE);
        Database.executeBatch(new TestGenBatch(suite.Id, agentId, cats, casesPerCategory, modelApiName, domainContext, additionalInstructions, multiTurnEnabled), 1);
        return suite.Id;
    }

    @AuraEnabled
    public static Id startTestRun(Id suiteId, Id agentId, String runType, String executionMode, String judgeProvider) {
        return startTestRunWithOptions(suiteId, agentId, runType, executionMode, judgeProvider, null);
    }

    @AuraEnabled
    public static Id startTestRunWithOptions(Id suiteId, Id agentId, String runType, String executionMode, String judgeProvider, String channelUrl) {
        AFTC_Test_Run__c run = new AFTC_Test_Run__c();
        run.TestSuite__c = suiteId;
        run.Agent__c = agentId;
        run.RunType__c = runType;
        run.ExecutionMode__c = String.isNotBlank(executionMode) ? executionMode : 'Auto';
        run.JudgeProvider__c = String.isNotBlank(judgeProvider) ? judgeProvider : null;
        run.Status__c = 'Queued';
        run.StartedAt__c = Datetime.now();
        if (String.isNotBlank(channelUrl)) {
            run.ChannelUrl__c = channelUrl;
        }
        Database.insert(run, AccessLevel.USER_MODE);

        if ('Visual'.equals(run.ExecutionMode__c)) {
            if (String.isBlank(channelUrl)) {
                throw new AuraHandledException('Channel URL is required for Visual test runs');
            }
            Database.executeBatch(new VisualRunBatch(run.Id, channelUrl, suiteId), 1);
        } else {
            Database.executeBatch(new TestExecBatch(run.Id, run.ExecutionMode__c), 5);
        }
        return run.Id;
    }

    /**
     * Starts a test run for the Test Team autopilot loop. Uses RunType = 'AutoPilot'.
     * Use startAutopilotSessionAndRun for full persistence.
     */
    @AuraEnabled
    public static Id startAutoPilotTestRun(Id suiteId, Id agentId, String executionMode, String judgeProvider) {
        return startTestRunWithOptions(suiteId, agentId, 'AutoPilot', executionMode, judgeProvider, null);
    }

    /**
     * Creates an autopilot session, persists config, and starts the first test run.
     * Returns sessionId and runId for the LWC to track and persist logs/iterations.
     */
    @AuraEnabled
    public static Map<String, Object> startAutopilotSessionAndRun(
        Id suiteId,
        Id agentId,
        String executionMode,
        String judgeProvider,
        String applyMode,
        Integer maxIterations
    ) {
        Integer maxIter = maxIterations != null ? maxIterations : 10;
        Id sessionId = AutopilotPersistenceService.createSession(
            agentId, suiteId, executionMode, judgeProvider,
            String.isNotBlank(applyMode) ? applyMode : 'ReplaceSection',
            maxIter
        );
        AutopilotPersistenceService.appendLog(sessionId, 'Starting', 'Autopilot started. Max iterations: ' + maxIter);

        Id runId = startAutoPilotTestRunWithSession(suiteId, agentId, executionMode, judgeProvider, sessionId, 1);
        AutopilotPersistenceService.appendLog(sessionId, 'Tests', 'Test run started. Waiting for completion...');

        return new Map<String, Object>{
            'sessionId' => sessionId,
            'runId' => runId
        };
    }

    /**
     * Starts an autopilot test run linked to an existing session (for iteration 2+).
     */
    @AuraEnabled
    public static Id startAutoPilotTestRunWithSession(
        Id suiteId,
        Id agentId,
        String executionMode,
        String judgeProvider,
        Id sessionId,
        Integer iterationNumber
    ) {
        Integer iter = iterationNumber != null ? iterationNumber : 1;
        List<AFTC_Test_Run__c> existing = [
            SELECT Id FROM AFTC_Test_Run__c
            WHERE AutopilotRun__c = :sessionId AND IterationNumber__c = :iter
            WITH USER_MODE LIMIT 1
        ];
        if (!existing.isEmpty()) {
            return existing[0].Id;
        }
        AFTC_Test_Run__c run = new AFTC_Test_Run__c();
        run.TestSuite__c = suiteId;
        run.Agent__c = agentId;
        run.RunType__c = 'AutoPilot';
        run.ExecutionMode__c = String.isNotBlank(executionMode) ? executionMode : 'Auto';
        run.JudgeProvider__c = String.isNotBlank(judgeProvider) ? judgeProvider : null;
        run.Status__c = 'Queued';
        run.StartedAt__c = Datetime.now();
        run.AutopilotRun__c = sessionId;
        run.IterationNumber__c = iter;
        Database.insert(run, AccessLevel.USER_MODE);

        Database.executeBatch(new TestExecBatch(run.Id, run.ExecutionMode__c), 5);
        return run.Id;
    }

    @AuraEnabled
    public static void appendAutopilotLog(Id sessionId, String phase, String message) {
        AutopilotPersistenceService.appendLog(sessionId, phase, message);
    }

    @AuraEnabled
    public static void createAutopilotIteration(
        Id sessionId,
        Integer iterationNumber,
        Id testRunId,
        Decimal passRate,
        Integer total,
        Integer passed,
        Integer failed
    ) {
        AutopilotPersistenceService.createIteration(sessionId, iterationNumber, testRunId, passRate, total, passed, failed);
    }

    @AuraEnabled
    public static void completeAutopilotSession(
        Id sessionId,
        String status,
        Decimal finalPassRate,
        Integer totalIterations,
        Boolean stopRequested,
        String errorMessage
    ) {
        AutopilotPersistenceService.completeSession(sessionId, status, finalPassRate, totalIterations, stopRequested, errorMessage);
    }

    @AuraEnabled
    public static void setAutopilotStopRequested(Id sessionId) {
        AutopilotPersistenceService.setStopRequested(sessionId);
    }

    /**
     * Returns autopilot runs for the picklist. Filters by agent when provided.
     * cacheable=false so picklist shows fresh data after page refresh.
     */
    @AuraEnabled(cacheable=false)
    public static List<Map<String, Object>> getAutopilotRuns(Id agentId) {
        List<AFTC_Autopilot_Run__c> runs;
        if (agentId != null) {
            runs = [
                SELECT Id, Name, TestSuite__r.Name, Status__c, StartedAt__c,
                    CompletedAt__c, FinalPassRate__c, TotalIterations__c, DurationSeconds__c, MaxIterations__c
                FROM AFTC_Autopilot_Run__c
                WHERE Agent__c = :agentId
                WITH USER_MODE
                ORDER BY StartedAt__c DESC
                LIMIT 50
            ];
        } else {
            runs = [
                SELECT Id, Name, Agent__r.Name, TestSuite__r.Name, Status__c, StartedAt__c,
                    CompletedAt__c, FinalPassRate__c, TotalIterations__c, DurationSeconds__c, MaxIterations__c
                FROM AFTC_Autopilot_Run__c
                WITH USER_MODE
                ORDER BY StartedAt__c DESC
                LIMIT 50
            ];
        }
        List<Map<String, Object>> options = new List<Map<String, Object>>();
        options.add(new Map<String, Object>{ 'label' => '-- View past run --', 'value' => '' });
        for (AFTC_Autopilot_Run__c r : runs) {
            String started = r.StartedAt__c != null ? r.StartedAt__c.format('MMM d, yyyy HH:mm') : '';
            String suiteName = r.TestSuite__r != null ? r.TestSuite__r.Name : '';
            String agentName = '';
            if (agentId == null && r.Agent__r != null) agentName = r.Agent__r.Name;
            String status = r.Status__c != null ? r.Status__c : '';
            Decimal passRate = r.FinalPassRate__c != null ? r.FinalPassRate__c : 0;
            Integer iters = r.TotalIterations__c != null ? r.TotalIterations__c.intValue() : 0;
            String label = r.Name + ' | ' + started + ' | ' + status + ' | ' + passRate + '% | ' + iters + ' iter';
            if (String.isNotBlank(suiteName)) label += ' | ' + suiteName;
            if (agentId == null && String.isNotBlank(agentName)) label += ' | ' + agentName;
            options.add(new Map<String, Object>{ 'label' => label, 'value' => r.Id });
        }
        return options;
    }

    /**
     * Returns full details for an autopilot run: session info, iterations, and logs.
     */
    @AuraEnabled(cacheable=false)
    public static Map<String, Object> getAutopilotRunDetails(Id autopilotRunId) {
        Map<String, Object> result = new Map<String, Object>();
        if (autopilotRunId == null) return result;
        List<AFTC_Autopilot_Run__c> runs = [
            SELECT Id, Name, Agent__c, Agent__r.Name, TestSuite__c, TestSuite__r.Name,
                ExecutionMode__c, JudgeProvider__c, ApplyMode__c, MaxIterations__c,
                StartedAt__c, CompletedAt__c, DurationSeconds__c, Status__c,
                FinalPassRate__c, TotalIterations__c, StopRequested__c, ErrorMessage__c
            FROM AFTC_Autopilot_Run__c WHERE Id = :autopilotRunId WITH USER_MODE LIMIT 1
        ];
        if (runs.isEmpty()) return result;
        AFTC_Autopilot_Run__c r = runs[0];
        result.put('id', r.Id);
        result.put('name', r.Name);
        result.put('agentName', r.Agent__r != null ? r.Agent__r.Name : '');
        result.put('suiteName', r.TestSuite__r != null ? r.TestSuite__r.Name : '');
        result.put('executionMode', r.ExecutionMode__c);
        result.put('judgeProvider', r.JudgeProvider__c);
        result.put('applyMode', r.ApplyMode__c);
        result.put('maxIterations', r.MaxIterations__c);
        result.put('startedAt', r.StartedAt__c != null ? r.StartedAt__c.format('MMM d, yyyy HH:mm:ss') : '');
        result.put('completedAt', r.CompletedAt__c != null ? r.CompletedAt__c.format('MMM d, yyyy HH:mm:ss') : '');
        result.put('durationSeconds', r.DurationSeconds__c);
        result.put('status', r.Status__c);
        result.put('finalPassRate', r.FinalPassRate__c);
        result.put('totalIterations', r.TotalIterations__c);
        result.put('stopRequested', r.StopRequested__c);
        result.put('errorMessage', r.ErrorMessage__c);

        List<AFTC_Autopilot_Iteration__c> iters = [
            SELECT Id, IterationNumber__c, Phase__c, PassRate__c, Total__c, Passed__c, Failed__c,
                Timestamp__c, TestRun__c
            FROM AFTC_Autopilot_Iteration__c
            WHERE AutopilotRun__c = :autopilotRunId WITH USER_MODE ORDER BY IterationNumber__c ASC
        ];
        List<Map<String, Object>> iterList = new List<Map<String, Object>>();
        for (AFTC_Autopilot_Iteration__c i : iters) {
            iterList.add(new Map<String, Object>{
                'id' => i.Id,
                'iteration' => i.IterationNumber__c != null ? i.IterationNumber__c.intValue() : 0,
                'phase' => i.Phase__c,
                'passRate' => i.PassRate__c,
                'total' => i.Total__c,
                'passed' => i.Passed__c,
                'failed' => i.Failed__c,
                'timestamp' => i.Timestamp__c != null ? i.Timestamp__c.format('HH:mm:ss') : ''
            });
        }
        result.put('iterations', iterList);

        List<AFTC_Autopilot_Log__c> logs = [
            SELECT Id, Phase__c, Message__c, Timestamp__c, Sequence__c
            FROM AFTC_Autopilot_Log__c
            WHERE AutopilotRun__c = :autopilotRunId WITH USER_MODE ORDER BY Sequence__c ASC NULLS LAST, Timestamp__c ASC
        ];
        List<Map<String, Object>> logList = new List<Map<String, Object>>();
        for (AFTC_Autopilot_Log__c l : logs) {
            logList.add(new Map<String, Object>{
                'id' => l.Id,
                'phase' => l.Phase__c,
                'message' => l.Message__c,
                'timestamp' => l.Timestamp__c != null ? l.Timestamp__c.format('HH:mm:ss') : ''
            });
        }
        result.put('logs', logList);
        return result;
    }

    /**
     * Activates the latest draft BotVersion for the agent. Used after deploy in autopilot loop.
     */
    @AuraEnabled
    public static Boolean activateLatestAgentVersion(Id agentId) {
        return AgentVersionActivationService.activateLatestVersion(agentId);
    }

    /**
     * Returns pass rate and counts for a test run. Used by Test Team autopilot to check completion.
     */
    @AuraEnabled(cacheable=false)
    public static Map<String, Object> getAutoPilotStatus(Id testRunId) {
        Map<String, Object> result = new Map<String, Object>();
        if (testRunId == null) {
            result.put('passRate', 0);
            result.put('total', 0);
            result.put('passed', 0);
            result.put('failed', 0);
            result.put('status', 'Unknown');
            return result;
        }
        List<AFTC_Test_Run__c> runs = [
            SELECT Id, Status__c, TotalCases__c, PassedCount__c, PassRate__c
            FROM AFTC_Test_Run__c
            WHERE Id = :testRunId WITH USER_MODE LIMIT 1
        ];
        if (runs.isEmpty()) {
            result.put('passRate', 0);
            result.put('total', 0);
            result.put('passed', 0);
            result.put('failed', 0);
            result.put('status', 'NotFound');
            return result;
        }
        AFTC_Test_Run__c run = runs[0];
        Decimal total = run.TotalCases__c != null ? run.TotalCases__c : 0;
        Decimal passed = run.PassedCount__c != null ? run.PassedCount__c : 0;
        Decimal passRate = run.PassRate__c != null ? run.PassRate__c : (total > 0 ? (passed / total * 100) : 0);
        result.put('passRate', passRate);
        result.put('total', total);
        result.put('passed', passed);
        result.put('failed', total - passed);
        result.put('status', run.Status__c);
        return result;
    }

    @AuraEnabled
    public static List<FailureAnalysisService.PromptPreview> getAnalysisPromptPreview(Id testRunId) {
        if (testRunId == null) return new List<FailureAnalysisService.PromptPreview>();
        return FailureAnalysisService.buildPromptPreview(testRunId);
    }

    /**
     * Returns true if the test run is part of an autopilot session that is currently running.
     * Used to block re-analysis while autopilot is in progress (avoids race with RecommendQueueable).
     */
    @AuraEnabled(cacheable=true)
    public static Boolean isAutopilotRunningForTestRun(Id testRunId) {
        if (testRunId == null) return false;
        List<AFTC_Test_Run__c> runs = [
            SELECT Id, AutopilotRun__c FROM AFTC_Test_Run__c
            WHERE Id = :testRunId AND AutopilotRun__c != null
            WITH USER_MODE LIMIT 1
        ];
        if (runs.isEmpty()) return false;
        List<AFTC_Autopilot_Run__c> sessions = [
            SELECT Id FROM AFTC_Autopilot_Run__c
            WHERE Id = :runs[0].AutopilotRun__c AND Status__c = 'Running'
            WITH USER_MODE LIMIT 1
        ];
        return !sessions.isEmpty();
    }

    private static Boolean isAnalysisQueueableAlreadyQueued() {
        List<AsyncApexJob> jobs = [
            SELECT Id FROM AsyncApexJob
            WHERE ApexClass.Name = 'AnalysisQueueable'
            AND Status IN ('Queued', 'Preparing', 'Processing')
            LIMIT 1
        ];
        return !jobs.isEmpty();
    }

    @AuraEnabled
    public static void triggerAnalysis(Id testRunId, String customPrompt, String findingType, String modelApiName, Boolean fromAutopilot) {
        // Block manual re-analysis from Result Analyzer while autopilot is running.
        // Allow when called from autopilot flow (fromAutopilot=true) for next iteration.
        if (fromAutopilot != true && isAutopilotRunningForTestRun(testRunId)) {
            throw new AuraHandledException(
                'Cannot re-analyze while autopilot is running. Wait for the current iteration to complete.'
            );
        }
        if (fromAutopilot == true && isAnalysisQueueableAlreadyQueued()) {
            return;
        }
        if (String.isNotBlank(customPrompt) && String.isNotBlank(findingType)) {
            System.enqueueJob(new AnalysisQueueable(testRunId, customPrompt, findingType, modelApiName));
        } else {
            System.enqueueJob(new AnalysisQueueable(testRunId, modelApiName));
        }
    }

    @AuraEnabled
    public static void triggerLLMJudgeAnalysis(Id testRunId, List<String> analyzerModels, String judgeModel) {
        System.enqueueJob(new LLMJudgeQueueable(testRunId, analyzerModels, judgeModel));
    }

    /**
     * Start LLM-as-Judge Test Suite execution: select test suite, each analyzer LLM evaluates
     * each test case, Judge selects best verdict per test case.
     * Creates a Test Run and executes via batch.
     */
    @AuraEnabled
    public static Id startLLMJudgeTestSuite(Id testSuiteId, Id agentId, List<String> analyzerModels, String judgeModel) {
        AFTC_Test_Suite__c suite = [
            SELECT Id, Agent__c FROM AFTC_Test_Suite__c
            WHERE Id = :testSuiteId WITH USER_MODE LIMIT 1
        ];
        Id effectiveAgentId = agentId != null ? agentId : suite.Agent__c;
        if (effectiveAgentId == null) {
            throw new AuraHandledException('Agent is required');
        }

        AFTC_Test_Run__c run = new AFTC_Test_Run__c();
        run.TestSuite__c = testSuiteId;
        run.Agent__c = effectiveAgentId;
        run.RunType__c = 'LLMJudge';
        run.ExecutionMode__c = 'AgentAPI';
        run.JudgeProvider__c = String.isNotBlank(judgeModel) ? judgeModel : null;
        run.Status__c = 'Running';
        run.StartedAt__c = Datetime.now();
        Database.insert(run, AccessLevel.USER_MODE);

        Database.executeBatch(new LLMJudgeTestSuiteBatch(run.Id, analyzerModels, judgeModel), 3);
        return run.Id;
    }

    @AuraEnabled
    public static List<ScriptRecommendationService.PromptPreview> getRecommendationPromptPreview(Id testRunId) {
        if (testRunId == null) return new List<ScriptRecommendationService.PromptPreview>();
        return ScriptRecommendationService.buildPromptPreview(testRunId);
    }

    @AuraEnabled
    public static List<ScriptRecommendationService.PromptPreview> getRecommendationPromptPreviewForWontFix(Id testRunId) {
        if (testRunId == null) return new List<ScriptRecommendationService.PromptPreview>();
        return ScriptRecommendationService.buildPromptPreview(testRunId, 'WontFix');
    }

    @AuraEnabled
    public static void triggerRecommendations(Id testRunId, String additionalInstructions, String modelApiName) {
        System.enqueueJob(new RecommendQueueable(testRunId, additionalInstructions, modelApiName, null));
    }

    /**
     * When maxRecommendations=1, generates only for the first finding (serial autopilot flow).
     */
    @AuraEnabled
    public static void triggerRecommendationsWithLimit(Id testRunId, String additionalInstructions, String modelApiName, Integer maxRecommendations) {
        System.enqueueJob(new RecommendQueueable(testRunId, additionalInstructions, modelApiName, maxRecommendations));
    }

    @AuraEnabled
    public static Id approveAndApply(Id recommendationId, String applyMode) {
        return AgentScriptDeployService.applyRecommendation(recommendationId, applyMode);
    }

    @AuraEnabled
    public static Id applyAndRevalidate(Id recommendationId, String applyMode) {
        // applyRecommendation enqueues chained Queueables; revalidation runs in DeploySnapshotQueueable when shouldRevalidate=true
        return AgentScriptDeployService.applyRecommendation(recommendationId, applyMode, true);
    }

    @AuraEnabled
    public static void rejectRecommendation(Id recommendationId) {
        rejectRecommendations(new List<Id>{ recommendationId });
    }

    @AuraEnabled
    public static List<Id> approveAndApplyBulk(List<Id> recommendationIds, String applyMode) {
        return AgentScriptDeployService.applyRecommendations(recommendationIds, applyMode, false);
    }

    @AuraEnabled
    public static List<Id> applyAndRevalidateBulk(List<Id> recommendationIds, String applyMode) {
        return AgentScriptDeployService.applyRecommendations(recommendationIds, applyMode, true);
    }

    @AuraEnabled
    public static void rejectRecommendations(List<Id> recommendationIds) {
        if (recommendationIds == null || recommendationIds.isEmpty()) return;
        List<AFTC_Recommendation__c> recs = [
            SELECT Id, Finding__c FROM AFTC_Recommendation__c
            WHERE Id IN :recommendationIds
            WITH USER_MODE
        ];
        if (recs.isEmpty()) return;
        Set<Id> findingIds = new Set<Id>();
        for (AFTC_Recommendation__c r : recs) {
            if (r.Finding__c != null) findingIds.add(r.Finding__c);
        }
        List<AFTC_Recommendation__c> toUpdate = new List<AFTC_Recommendation__c>();
        for (AFTC_Recommendation__c r : recs) {
            toUpdate.add(new AFTC_Recommendation__c(Id = r.Id, Status__c = 'Rejected'));
        }
        Database.update(toUpdate, AccessLevel.USER_MODE);
        if (!findingIds.isEmpty()) {
            List<AFTC_Finding__c> findingsToWontFix = new List<AFTC_Finding__c>();
            for (Id fid : findingIds) {
                findingsToWontFix.add(new AFTC_Finding__c(Id = fid, Status__c = 'WontFix'));
            }
            Database.update(findingsToWontFix, AccessLevel.USER_MODE);
        }
    }

    /**
     * Reopen a WontFix finding and trigger recommendation regeneration for its test run.
     * Allows users to try again after rejecting a recommendation.
     */
    @AuraEnabled
    public static void reopenFindingAndRegenerate(Id findingId, String additionalInstructions) {
        if (findingId == null) return;
        List<AFTC_Finding__c> findings = [
            SELECT Id, TestRun__c, Status__c FROM AFTC_Finding__c
            WHERE Id = :findingId WITH USER_MODE LIMIT 1
        ];
        if (findings.isEmpty()) {
            throw new AuraHandledException('Finding not found');
        }
        AFTC_Finding__c f = findings[0];
        if (f.TestRun__c == null) {
            throw new AuraHandledException('Finding has no associated test run');
        }
        if (f.Status__c != 'WontFix') {
            throw new AuraHandledException('Only WontFix findings can be reopened for regeneration');
        }
        f.Status__c = 'Open';
        Database.update(new List<AFTC_Finding__c>{ f }, AccessLevel.USER_MODE);
        System.enqueueJob(new RecommendQueueable(f.TestRun__c, additionalInstructions, null));
    }

    /**
     * Reopen all WontFix findings for a test run and trigger recommendation regeneration.
     * Used when user clicks "Generate Fix Recommendations" but all findings are WontFix.
     */
    @AuraEnabled
    public static void reopenWontFixFindingsAndRegenerate(Id testRunId, String additionalInstructions, String modelApiName) {
        if (testRunId == null) return;
        List<AFTC_Finding__c> findings = [
            SELECT Id FROM AFTC_Finding__c
            WHERE TestRun__c = :testRunId AND Status__c = 'WontFix'
            WITH USER_MODE
        ];
        if (findings.isEmpty()) return;
        for (AFTC_Finding__c f : findings) {
            f.Status__c = 'Open';
        }
        Database.update(findings, AccessLevel.USER_MODE);
        System.enqueueJob(new RecommendQueueable(testRunId, additionalInstructions, modelApiName));
    }

    @AuraEnabled(cacheable=true)
    public static Map<String, Decimal> getCostSavings(Id testRunId) {
        return CostTrackingService.calculateSavings(testRunId);
    }

    @AuraEnabled(cacheable=true)
    public static Map<String, Object> getLLMConsensus(Id testResultId) {
        return MultiLLMEvalService.computeConsensus(testResultId);
    }

    @AuraEnabled(cacheable=true)
    public static List<AFTC_Test_Case__c> getTestCasesByCategory(Id agentId, String category) {
        if (agentId == null || String.isBlank(category)) return new List<AFTC_Test_Case__c>();
        return [
            SELECT Id, Name, ExternalId__c, Category__c, Subcategory__c,
                   InputUtterance__c, ExpectedTopic__c, ExpectedOutcome__c,
                   Severity__c, TestMode__c, IsMultiTurn__c, TurnCount__c
            FROM AFTC_Test_Case__c
            WHERE TestSuite__r.Agent__c = :agentId
                  AND Category__c = :category
            WITH USER_MODE
            ORDER BY Name ASC
            LIMIT 200
        ];
    }

    @AuraEnabled(cacheable=true)
    public static List<AFTC_Test_Case__c> getTestCasesBySuite(Id suiteId) {
        if (suiteId == null) return new List<AFTC_Test_Case__c>();
        return [
            SELECT Id, Name, ExternalId__c, Category__c, Subcategory__c,
                   InputUtterance__c, ExpectedTopic__c, ExpectedOutcome__c,
                   Severity__c, TestMode__c, IsMultiTurn__c, TurnCount__c
            FROM AFTC_Test_Case__c
            WHERE TestSuite__c = :suiteId
            WITH USER_MODE
            ORDER BY Category__c ASC NULLS LAST, Name ASC
            LIMIT 500
        ];
    }

    @AuraEnabled(cacheable=true)
    public static List<AFTC_Test_Case__c> getTestCasesBySuiteAndCategory(Id suiteId, String category) {
        if (suiteId == null || String.isBlank(category)) return new List<AFTC_Test_Case__c>();
        return [
            SELECT Id, Name, ExternalId__c, Category__c, Subcategory__c,
                   InputUtterance__c, ExpectedTopic__c, ExpectedOutcome__c,
                   Severity__c, TestMode__c, IsMultiTurn__c, TurnCount__c
            FROM AFTC_Test_Case__c
            WHERE TestSuite__c = :suiteId AND Category__c = :category
            WITH USER_MODE
            ORDER BY Name ASC
            LIMIT 200
        ];
    }

    @AuraEnabled(cacheable=true)
    public static List<Map<String, Object>> getTestCasesWithStepsForExportByCategory(Id agentId, String category) {
        if (agentId == null || String.isBlank(category)) return new List<Map<String, Object>>();
        List<AFTC_Test_Case__c> cases = getTestCasesByCategory(agentId, category);
        return buildExportRowsWithSteps(cases);
    }

    @AuraEnabled(cacheable=true)
    public static List<Map<String, Object>> getTestCasesWithStepsForExportByAgent(Id agentId) {
        if (agentId == null) return new List<Map<String, Object>>();
        List<AFTC_Test_Case__c> cases = [
            SELECT Id, Name, ExternalId__c, Category__c, Subcategory__c,
                   InputUtterance__c, ExpectedTopic__c, ExpectedOutcome__c,
                   Severity__c, TestMode__c, IsMultiTurn__c, TurnCount__c
            FROM AFTC_Test_Case__c
            WHERE TestSuite__r.Agent__c = :agentId
            WITH USER_MODE
            ORDER BY Category__c ASC NULLS LAST, Name ASC
            LIMIT 2000
        ];
        return buildExportRowsWithSteps(cases);
    }

    private static List<Map<String, Object>> buildExportRowsWithSteps(List<AFTC_Test_Case__c> cases) {
        if (cases == null || cases.isEmpty()) return new List<Map<String, Object>>();
        Set<Id> caseIds = new Set<Id>();
        for (AFTC_Test_Case__c tc : cases) caseIds.add(tc.Id);
        List<AFTC_Test_Step__c> allSteps = [
            SELECT Id, TestCase__c, TurnNumber__c, InputUtterance__c, ExpectedTopic__c,
                   ExpectedOutcome__c, DependsOnPrevious__c
            FROM AFTC_Test_Step__c
            WHERE TestCase__c IN :caseIds
            WITH USER_MODE
            ORDER BY TestCase__c, TurnNumber__c ASC
        ];
        Map<Id, List<AFTC_Test_Step__c>> stepsByCase = new Map<Id, List<AFTC_Test_Step__c>>();
        for (AFTC_Test_Step__c s : allSteps) {
            if (!stepsByCase.containsKey(s.TestCase__c)) stepsByCase.put(s.TestCase__c, new List<AFTC_Test_Step__c>());
            stepsByCase.get(s.TestCase__c).add(s);
        }
        List<Map<String, Object>> rows = new List<Map<String, Object>>();
        for (AFTC_Test_Case__c tc : cases) {
            List<AFTC_Test_Step__c> steps = stepsByCase.get(tc.Id);
            Boolean isMultiTurn = tc.IsMultiTurn__c == true && steps != null && !steps.isEmpty();
            if (isMultiTurn) {
                for (AFTC_Test_Step__c step : steps) {
                    rows.add(buildExportRow(tc, step));
                }
            } else {
                rows.add(buildExportRow(tc, null));
            }
        }
        return rows;
    }

    @AuraEnabled(cacheable=true)
    public static List<Map<String, Object>> getTestCasesWithStepsForExport(Id suiteId) {
        if (suiteId == null) return new List<Map<String, Object>>();
        List<AFTC_Test_Case__c> cases = getTestCasesBySuite(suiteId);
        if (cases.isEmpty()) return new List<Map<String, Object>>();
        return buildExportRowsWithSteps(cases);
    }

    private static Map<String, Object> buildExportRow(AFTC_Test_Case__c tc, AFTC_Test_Step__c step) {
        Map<String, Object> row = new Map<String, Object>();
        row.put('caseId', tc.Id != null ? String.valueOf(tc.Id) : '');
        row.put('name', tc.Name != null ? tc.Name : '');
        row.put('externalId', tc.ExternalId__c != null ? tc.ExternalId__c : '');
        row.put('category', tc.Category__c != null ? tc.Category__c.replace('_', ' ') : '');
        row.put('subcategory', tc.Subcategory__c != null ? tc.Subcategory__c : '');
        row.put('severity', tc.Severity__c != null ? tc.Severity__c : '');
        row.put('expectedTopic', tc.ExpectedTopic__c != null ? tc.ExpectedTopic__c : '');
        row.put('turnNumber', step != null ? String.valueOf(step.TurnNumber__c) : '1');
        row.put('utterance', step != null && step.InputUtterance__c != null ? step.InputUtterance__c : (tc.InputUtterance__c != null ? tc.InputUtterance__c : ''));
        row.put('expectedOutcome', step != null && step.ExpectedOutcome__c != null ? step.ExpectedOutcome__c : (tc.ExpectedOutcome__c != null ? tc.ExpectedOutcome__c : ''));
        row.put('turnExpectedTopic', step != null && step.ExpectedTopic__c != null ? step.ExpectedTopic__c : '');
        row.put('dependsOnPrevious', step != null && step.DependsOnPrevious__c ? 'Yes' : '');
        return row;
    }

    @AuraEnabled(cacheable=true)
    public static List<AFTC_Test_Step__c> getTestSteps(Id testCaseId) {
        if (testCaseId == null) return new List<AFTC_Test_Step__c>();
        return [
            SELECT Id, Name, TurnNumber__c, InputUtterance__c, ExpectedTopic__c,
                   ExpectedActions__c, ExpectedOutcome__c, ValidationRule__c,
                   DependsOnPrevious__c
            FROM AFTC_Test_Step__c
            WHERE TestCase__c = :testCaseId
            WITH USER_MODE
            ORDER BY TurnNumber__c ASC
        ];
    }

    @AuraEnabled(cacheable=true)
    public static List<AFTC_Turn_Result__c> getTurnResults(Id testResultId) {
        if (testResultId == null) return new List<AFTC_Turn_Result__c>();
        return [
            SELECT Id, Name, TurnNumber__c, InputSent__c, AgentResponse__c,
                   Status__c, TopicMatch__c, ActionMatch__c, LatencyMs__c,
                   FailureReason__c, ScreenshotFileId__c,
                   TestStep__r.ExpectedOutcome__c
            FROM AFTC_Turn_Result__c
            WHERE TestResult__c = :testResultId
            WITH USER_MODE
            ORDER BY TurnNumber__c ASC
        ];
    }

    /**
     * Returns test results flattened for CSV export (single-turn: 1 row per result, multi-turn: 1 row per turn).
     */
    @AuraEnabled(cacheable=true)
    public static List<Map<String, Object>> getTestResultsForExport(Id testRunId) {
        if (testRunId == null) return new List<Map<String, Object>>();
        List<AFTC_Test_Result__c> results = [
            SELECT Id, Name, TestCase__r.Category__c, TestCase__r.InputUtterance__c,
                   TestCase__r.ExpectedOutcome__c, Status__c, FailureReason__c,
                   AgentResponse__c, LatencyMs__c, IsMultiTurn__c, TurnsPassed__c, TurnsTotal__c,
                   TestRun__r.Name, TestRun__r.TestSuite__r.Name, TestRun__r.StartedAt__c
            FROM AFTC_Test_Result__c
            WHERE TestRun__c = :testRunId
            WITH USER_MODE
            ORDER BY Status__c ASC, Name ASC
            LIMIT 2000
        ];
        if (results.isEmpty()) return new List<Map<String, Object>>();
        Set<Id> resultIds = new Set<Id>();
        for (AFTC_Test_Result__c r : results) resultIds.add(r.Id);
        List<AFTC_Turn_Result__c> turns = [
            SELECT Id, TestResult__c, TurnNumber__c, InputSent__c, AgentResponse__c,
                   Status__c, LatencyMs__c, FailureReason__c, TestStep__r.ExpectedOutcome__c
            FROM AFTC_Turn_Result__c
            WHERE TestResult__c IN :resultIds
            WITH USER_MODE
            ORDER BY TestResult__c, TurnNumber__c ASC
        ];
        Map<Id, List<AFTC_Turn_Result__c>> turnsByResult = new Map<Id, List<AFTC_Turn_Result__c>>();
        for (AFTC_Turn_Result__c t : turns) {
            if (!turnsByResult.containsKey(t.TestResult__c)) turnsByResult.put(t.TestResult__c, new List<AFTC_Turn_Result__c>());
            turnsByResult.get(t.TestResult__c).add(t);
        }
        return buildTestResultsExportRows(results, turnsByResult);
    }

    /**
     * Returns test results for all runs of an agent, flattened for CSV export.
     */
    @AuraEnabled(cacheable=true)
    public static List<Map<String, Object>> getTestResultsForAllRunsExport(Id agentId) {
        if (agentId == null) return new List<Map<String, Object>>();
        List<AFTC_Test_Run__c> runs = [
            SELECT Id FROM AFTC_Test_Run__c
            WHERE Agent__c = :agentId
            WITH USER_MODE
            ORDER BY StartedAt__c DESC NULLS LAST
            LIMIT 50
        ];
        if (runs.isEmpty()) return new List<Map<String, Object>>();
        Set<Id> runIds = new Set<Id>();
        for (AFTC_Test_Run__c r : runs) runIds.add(r.Id);
        List<AFTC_Test_Result__c> results = [
            SELECT Id, Name, TestCase__r.Category__c, TestCase__r.InputUtterance__c,
                   TestCase__r.ExpectedOutcome__c, Status__c, FailureReason__c,
                   AgentResponse__c, LatencyMs__c, IsMultiTurn__c, TurnsPassed__c, TurnsTotal__c,
                   TestRun__c, TestRun__r.Name, TestRun__r.TestSuite__r.Name, TestRun__r.StartedAt__c
            FROM AFTC_Test_Result__c
            WHERE TestRun__c IN :runIds
            WITH USER_MODE
            ORDER BY TestRun__r.StartedAt__c DESC, Status__c ASC, Name ASC
            LIMIT 5000
        ];
        if (results.isEmpty()) return new List<Map<String, Object>>();
        Set<Id> resultIds = new Set<Id>();
        for (AFTC_Test_Result__c r : results) resultIds.add(r.Id);
        List<AFTC_Turn_Result__c> turns = [
            SELECT Id, TestResult__c, TurnNumber__c, InputSent__c, AgentResponse__c,
                   Status__c, LatencyMs__c, FailureReason__c, TestStep__r.ExpectedOutcome__c
            FROM AFTC_Turn_Result__c
            WHERE TestResult__c IN :resultIds
            WITH USER_MODE
            ORDER BY TestResult__c, TurnNumber__c ASC
        ];
        Map<Id, List<AFTC_Turn_Result__c>> turnsByResult = new Map<Id, List<AFTC_Turn_Result__c>>();
        for (AFTC_Turn_Result__c t : turns) {
            if (!turnsByResult.containsKey(t.TestResult__c)) turnsByResult.put(t.TestResult__c, new List<AFTC_Turn_Result__c>());
            turnsByResult.get(t.TestResult__c).add(t);
        }
        return buildTestResultsExportRows(results, turnsByResult);
    }

    private static List<Map<String, Object>> buildTestResultsExportRows(
        List<AFTC_Test_Result__c> results,
        Map<Id, List<AFTC_Turn_Result__c>> turnsByResult
    ) {
        List<Map<String, Object>> rows = new List<Map<String, Object>>();
        String runName, suiteName, runDate, category, utterance, expected, status, failureReason, agentResponse, latency;
        String turnsLabel;
        for (AFTC_Test_Result__c r : results) {
            runName = r.TestRun__r != null ? (r.TestRun__r.Name != null ? r.TestRun__r.Name : '') : '';
            suiteName = r.TestRun__r != null && r.TestRun__r.TestSuite__r != null
                ? (r.TestRun__r.TestSuite__r.Name != null ? r.TestRun__r.TestSuite__r.Name : '') : '';
            runDate = r.TestRun__r != null && r.TestRun__r.StartedAt__c != null
                ? r.TestRun__r.StartedAt__c.format('yyyy-MM-dd HH:mm') : '';
            category = r.TestCase__r != null && r.TestCase__r.Category__c != null ? r.TestCase__r.Category__c : '';
            turnsLabel = (r.IsMultiTurn__c && r.TurnsPassed__c != null && r.TurnsTotal__c != null)
                ? (r.TurnsPassed__c + '/' + r.TurnsTotal__c) : '';
            List<AFTC_Turn_Result__c> turnList = turnsByResult.get(r.Id);
            Boolean isMultiTurn = r.IsMultiTurn__c == true && turnList != null && !turnList.isEmpty();
            if (isMultiTurn) {
                for (AFTC_Turn_Result__c t : turnList) {
                    utterance = t.InputSent__c != null ? t.InputSent__c : '';
                    expected = t.TestStep__r != null && t.TestStep__r.ExpectedOutcome__c != null ? t.TestStep__r.ExpectedOutcome__c : '';
                    status = t.Status__c != null ? t.Status__c : '';
                    failureReason = t.FailureReason__c != null ? t.FailureReason__c : '';
                    agentResponse = t.AgentResponse__c != null ? t.AgentResponse__c : '';
                    latency = t.LatencyMs__c != null ? String.valueOf(t.LatencyMs__c) : '';
                    rows.add(new Map<String, Object>{
                        'runName' => runName,
                        'suiteName' => suiteName,
                        'runDate' => runDate,
                        'category' => category,
                        'isMultiTurn' => 'Yes',
                        'turnNumber' => t.TurnNumber__c != null ? String.valueOf(t.TurnNumber__c) : '',
                        'inputUtterance' => utterance,
                        'agentResponse' => agentResponse,
                        'expectedOutcome' => expected,
                        'status' => status,
                        'failureReason' => failureReason,
                        'latencyMs' => latency,
                        'resultStatus' => r.Status__c != null ? r.Status__c : '',
                        'turnsPassed' => turnsLabel
                    });
                }
            } else {
                utterance = r.TestCase__r != null && r.TestCase__r.InputUtterance__c != null ? r.TestCase__r.InputUtterance__c : '';
                expected = r.TestCase__r != null && r.TestCase__r.ExpectedOutcome__c != null ? r.TestCase__r.ExpectedOutcome__c : '';
                status = r.Status__c != null ? r.Status__c : '';
                failureReason = r.FailureReason__c != null ? r.FailureReason__c : '';
                agentResponse = r.AgentResponse__c != null ? r.AgentResponse__c : '';
                latency = r.LatencyMs__c != null ? String.valueOf(r.LatencyMs__c) : '';
                rows.add(new Map<String, Object>{
                    'runName' => runName,
                    'suiteName' => suiteName,
                    'runDate' => runDate,
                    'category' => category,
                    'isMultiTurn' => 'No',
                    'turnNumber' => '1',
                    'inputUtterance' => utterance,
                    'agentResponse' => agentResponse,
                    'expectedOutcome' => expected,
                    'status' => status,
                    'failureReason' => failureReason,
                    'latencyMs' => latency,
                    'resultStatus' => status,
                    'turnsPassed' => ''
                });
            }
        }
        return rows;
    }

    @AuraEnabled(cacheable=true)
    public static List<Map<String, Object>> getCategoryCountsBySuite(Id agentId) {
        if (agentId == null) return new List<Map<String, Object>>();
        List<AFTC_Test_Case__c> cases = [
            SELECT TestSuite__c, TestSuite__r.Name, Category__c
            FROM AFTC_Test_Case__c
            WHERE TestSuite__r.Agent__c = :agentId AND Category__c != null
            WITH USER_MODE
        ];
        Map<String, Map<String, Integer>> suiteCategoryMap = new Map<String, Map<String, Integer>>();
        Map<String, String> suiteIdToName = new Map<String, String>();
        for (AFTC_Test_Case__c tc : cases) {
            String suiteId = tc.TestSuite__c;
            String suiteName = tc.TestSuite__r != null ? tc.TestSuite__r.Name : '';
            String cat = tc.Category__c;
            suiteIdToName.put(suiteId, suiteName);
            if (!suiteCategoryMap.containsKey(suiteId)) {
                suiteCategoryMap.put(suiteId, new Map<String, Integer>());
            }
            Map<String, Integer> catMap = suiteCategoryMap.get(suiteId);
            catMap.put(cat, catMap.get(cat) == null ? 1 : catMap.get(cat) + 1);
        }
        List<Map<String, Object>> result = new List<Map<String, Object>>();
        for (String suiteId : suiteCategoryMap.keySet()) {
            for (String cat : suiteCategoryMap.get(suiteId).keySet()) {
                result.add(new Map<String, Object>{
                    'suiteId' => suiteId,
                    'suiteName' => suiteIdToName.get(suiteId),
                    'category' => cat,
                    'count' => suiteCategoryMap.get(suiteId).get(cat)
                });
            }
        }
        return result;
    }

    @AuraEnabled(cacheable=true)
    public static List<Map<String, Object>> getCategoryCountsByAgent(Id agentId) {
        if (agentId == null) return new List<Map<String, Object>>();
        List<AFTC_Test_Case__c> cases = [
            SELECT Category__c
            FROM AFTC_Test_Case__c
            WHERE TestSuite__r.Agent__c = :agentId AND Category__c != null
            WITH USER_MODE
        ];
        Map<String, Integer> countMap = new Map<String, Integer>();
        for (AFTC_Test_Case__c tc : cases) {
            String cat = tc.Category__c;
            countMap.put(cat, countMap.get(cat) == null ? 1 : countMap.get(cat) + 1);
        }
        List<Map<String, Object>> result = new List<Map<String, Object>>();
        for (String cat : countMap.keySet()) {
            result.add(new Map<String, Object>{
                'category' => cat,
                'count' => countMap.get(cat)
            });
        }
        return result;
    }

    @AuraEnabled
    public static ConversationDataService.FetchResult fetchConversationTurns(Id messagingSessionId) {
        return ConversationDataService.fetchConversationTurns(messagingSessionId);
    }

    @AuraEnabled
    public static Map<String, Object> importFromMessagingSessions(Id agentId, Id suiteId, List<String> messagingSessionIds) {
        Map<String, Object> result = new Map<String, Object>();
        result.put('success', false);
        result.put('createdCount', 0);
        result.put('errorCount', 0);
        result.put('errors', new List<String>());

        if (agentId == null || suiteId == null || messagingSessionIds == null || messagingSessionIds.isEmpty()) {
            result.put('errorMessage', 'Agent, suite, and at least one MessagingSession Id are required');
            return result;
        }

        Integer created = 0;
        List<String> errors = new List<String>();

        for (String sessionIdStr : messagingSessionIds) {
            Id sessionId;
            try {
                sessionId = Id.valueOf(sessionIdStr.trim());
            } catch (Exception e) {
                errors.add('Invalid Id: ' + sessionIdStr);
                continue;
            }

            ConversationDataService.FetchResult fetch = ConversationDataService.fetchConversationTurns(sessionId);
            if (!fetch.success) {
                errors.add('Session ' + sessionIdStr + ': ' + fetch.errorMessage);
                continue;
            }

            if (fetch.turns == null || fetch.turns.isEmpty()) {
                errors.add('Session ' + sessionIdStr + ': No conversation turns found');
                continue;
            }

            try {
                AFTC_Test_Case__c tc = new AFTC_Test_Case__c();
                tc.TestSuite__c = suiteId;
                tc.Category__c = 'Multi_turn_Conversation';
                tc.TestMode__c = 'MessagingSession';
                tc.SourceMessagingSessionId__c = sessionIdStr;
                tc.IsMultiTurn__c = true;
                tc.TurnCount__c = fetch.turns.size();
                tc.InputUtterance__c = fetch.turns[0].userMessage;
                tc.ExpectedOutcome__c = fetch.turns[0].botResponse;
                tc.Severity__c = 'Medium';
                Database.insert(tc, AccessLevel.USER_MODE);

                List<AFTC_Test_Step__c> steps = new List<AFTC_Test_Step__c>();
                for (ConversationDataService.ConversationTurn turn : fetch.turns) {
                    AFTC_Test_Step__c step = new AFTC_Test_Step__c();
                    step.TestCase__c = tc.Id;
                    step.TurnNumber__c = turn.turnNumber;
                    step.InputUtterance__c = turn.userMessage;
                    step.ExpectedOutcome__c = turn.botResponse;
                    steps.add(step);
                }
                Database.insert(steps, AccessLevel.USER_MODE);
                created++;
            } catch (Exception e) {
                errors.add('Session ' + sessionIdStr + ': ' + e.getMessage());
            }
        }

        result.put('success', errors.isEmpty());
        result.put('createdCount', created);
        result.put('errorCount', errors.size());
        result.put('errors', errors);
        result.put('errorMessage', errors.isEmpty() ? null : String.join(errors, '; '));
        return result;
    }

    // ── Field Categorization ──

    @AuraEnabled(cacheable=true)
    public static FieldCategorizationService.FieldCategorizationResult loadFieldCategorization(Id agentId) {
        return FieldCategorizationService.loadFieldCategorization(agentId);
    }

    @AuraEnabled
    public static FieldCategorizationService.FieldCategorizationResult analyzeFieldCategorization(Id agentId) {
        FieldCategorizationService.FieldCategorizationResult result = FieldCategorizationService.analyzeFieldCategorization(agentId);
        FieldCategorizationService.saveFieldCategorization(agentId, result);
        return result;
    }

    @AuraEnabled
    public static List<FieldCategorizationService.CategorizationSuggestion> getFieldCategorizationSuggestions(String fieldsJson, String modelApiName) {
        return FieldCategorizationService.getCategorizationSuggestions(fieldsJson, modelApiName);
    }

    @AuraEnabled
    public static void saveFieldCategorizationSuggestions(Id agentId, String suggestionsJson) {
        List<FieldCategorizationService.CategorizationSuggestion> suggestions = new List<FieldCategorizationService.CategorizationSuggestion>();
        if (String.isNotBlank(suggestionsJson)) {
            try {
                List<Object> arr = (List<Object>) JSON.deserializeUntyped(suggestionsJson);
                for (Object o : arr) {
                    Map<String, Object> m = (Map<String, Object>) o;
                    FieldCategorizationService.CategorizationSuggestion s = new FieldCategorizationService.CategorizationSuggestion();
                    s.objectName = (String) m.get('objectName');
                    s.fieldName = (String) m.get('fieldName');
                    s.suggestedSensitivity = (String) m.get('suggestedSensitivity');
                    s.reasoning = (String) m.get('reasoning');
                    s.suggestedCompliance = new List<String>();
                    Object comp = m.get('suggestedCompliance');
                    if (comp instanceof List<Object>) {
                        for (Object c : (List<Object>) comp) {
                            if (c != null) s.suggestedCompliance.add(String.valueOf(c));
                        }
                    }
                    suggestions.add(s);
                }
            } catch (Exception e) {
                throw new AuraHandledException('Invalid suggestions JSON: ' + e.getMessage());
            }
        }
        FieldCategorizationService.saveFieldCategorizationSuggestions(agentId, suggestions);
    }

    // ── Permission Analysis ──

    @AuraEnabled
    public static PermissionAnalysisService.PermissionAnalysisResult analyzeAgentPermissions(Id agentId, String overrideUsername) {
        return PermissionAnalysisService.analyzeAgentPermissions(agentId, overrideUsername);
    }

    @AuraEnabled
    public static PermissionAnalysisService.AgentUserInfo resolveAgentUser(Id agentId) {
        return PermissionAnalysisService.resolveAgentUser(agentId);
    }

    @AuraEnabled
    public static List<Map<String, String>> searchUsers(String searchTerm) {
        return PermissionAnalysisService.searchUsers(searchTerm);
    }

    @AuraEnabled
    public static void updateAgentUser(Id agentId, String username) {
        PermissionAnalysisService.updateAgentUser(agentId, username);
    }

    @AuraEnabled(cacheable=true)
    public static List<Map<String, Object>> getCategoryBreakdownBySuite(Id agentId) {
        if (agentId == null) return new List<Map<String, Object>>();
        List<AFTC_Test_Result__c> results = [
            SELECT TestRun__r.TestSuite__r.Name, TestCase__r.Category__c, Status__c
            FROM AFTC_Test_Result__c
            WHERE TestRun__r.Agent__c = :agentId
                  AND TestRun__r.TestSuite__r.Name != null
                  AND TestCase__r.Category__c != null
            WITH USER_MODE
            LIMIT 10000
        ];
        Map<String, Integer> totalMap = new Map<String, Integer>();
        Map<String, Integer> passMap = new Map<String, Integer>();
        for (AFTC_Test_Result__c r : results) {
            String suiteName = r.TestRun__r.TestSuite__r.Name;
            String cat = r.TestCase__r.Category__c;
            String key = suiteName + '|' + cat;
            totalMap.put(key, totalMap.get(key) == null ? 1 : totalMap.get(key) + 1);
            if (r.Status__c == 'Pass') {
                passMap.put(key, passMap.get(key) == null ? 1 : passMap.get(key) + 1);
            }
        }
        List<Map<String, Object>> result = new List<Map<String, Object>>();
        for (String key : totalMap.keySet()) {
            String[] parts = key.split('\\|', 2);
            String suiteName = parts.size() >= 2 ? parts[0] : key;
            String cat = parts.size() >= 2 ? parts[1] : '';
            Integer total = totalMap.get(key);
            Integer passed = passMap.get(key) != null ? passMap.get(key) : 0;
            Integer failed = total - passed;
            result.add(new Map<String, Object>{
                'suiteName' => suiteName,
                'category' => cat,
                'total' => total,
                'passed' => passed,
                'failed' => failed,
                'passRate' => total > 0 ? ((Decimal) passed / total * 100).setScale(1) : 0
            });
        }
        return result;
    }

    // ── Debug Log Analyzer ──────────────────────────────────────────

    @AuraEnabled
    public static List<Map<String, Object>> captureDebugLogs(Integer limitCount) {
        if (limitCount == null || limitCount <= 0) limitCount = 20;
        return DebugLogService.captureRecentLogs(limitCount);
    }

    @AuraEnabled
    public static List<DebugLogService.LogEntry> getDebugLogBody(String logId) {
        String body = DebugLogService.getLogBody(logId);
        return DebugLogService.parseLog(body);
    }

    @AuraEnabled
    public static List<DebugLogService.CallTreeNode> getCallTree(String logId) {
        String body = DebugLogService.getLogBody(logId);
        return DebugLogService.buildCallTree(body);
    }

    @AuraEnabled
    public static DebugLogService.AgentEventLogResult queryAgentEventLogs(Integer limitCount, String conversationDefinitionId) {
        if (limitCount == null || limitCount <= 0) limitCount = 50;
        return DebugLogService.queryAgentEventLogs(limitCount, conversationDefinitionId);
    }

    @AuraEnabled(cacheable=false)
    public static DebugLogService.LogMetadata getApexLogMetadata(String logId) {
        if (String.isBlank(logId)) return null;
        return DebugLogService.getApexLogMetadata(logId);
    }

    @AuraEnabled
    public static DebugLogService.AnalysisResult analyzeDebugLogWithLLM(String logBody, String modelName) {
        return DebugLogService.analyzeLog(logBody, modelName);
    }
}
