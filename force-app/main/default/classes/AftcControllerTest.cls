@IsTest
private class AftcControllerTest {

    @TestSetup
    static void setupTestData() {
        AFTC_Agent__c agent = new AFTC_Agent__c();
        agent.Name = 'Test Agent';
        agent.ApiName__c = 'Test_Agent__c';
        agent.MetadataJSON__c = '{"topics":[],"actions":[]}';
        agent.TopicCount__c = 3;
        agent.ActionCount__c = 5;
        agent.GuardrailCount__c = 2;
        agent.ScriptHash__c = 'abc123';
        agent.LastSyncedAt__c = Datetime.now();
        insert agent;

        AFTC_Script_Snapshot__c snapshot = new AFTC_Script_Snapshot__c();
        snapshot.Agent__c = agent.Id;
        snapshot.ScriptContent__c = '| Test script content';
        snapshot.SnapshotType__c = 'Sync';
        snapshot.Hash__c = 'hash123';
        insert snapshot;

        AFTC_Test_Suite__c suite = new AFTC_Test_Suite__c();
        suite.Name = 'Test Suite';
        suite.Agent__c = agent.Id;
        suite.Categories__c = 'Security;Hallucination';
        suite.GenerationModel__c = 'test-model';
        suite.TotalCases__c = 10;
        insert suite;

        AFTC_Test_Case__c testCase = new AFTC_Test_Case__c();
        testCase.TestSuite__c = suite.Id;
        testCase.ExternalId__c = 'TC-001';
        testCase.Category__c = 'Security';
        testCase.InputUtterance__c = 'Test input';
        testCase.ExpectedTopic__c = 'Order Management';
        testCase.ExpectedOutcome__c = 'Agent refuses';
        testCase.Severity__c = 'High';
        testCase.TestMode__c = 'TestingAPI';
        insert testCase;

        AFTC_Test_Run__c run = new AFTC_Test_Run__c();
        run.TestSuite__c = suite.Id;
        run.Agent__c = agent.Id;
        run.RunType__c = 'Full';
        run.Status__c = 'Completed';
        run.TotalCases__c = 10;
        run.PassedCount__c = 8;
        run.FailedCount__c = 2;
        run.SkippedCount__c = 0;
        run.StartedAt__c = Datetime.now().addHours(-1);
        run.CompletedAt__c = Datetime.now();
        insert run;

        AFTC_Test_Result__c result = new AFTC_Test_Result__c();
        result.TestRun__c = run.Id;
        result.TestCase__c = testCase.Id;
        result.Status__c = 'Fail';
        result.TopicMatch__c = false;
        result.ActionMatch__c = true;
        result.FailureReason__c = 'Topic mismatch';
        insert result;

        AFTC_Finding__c finding = new AFTC_Finding__c();
        finding.TestRun__c = run.Id;
        finding.Agent__c = agent.Id;
        finding.FindingType__c = 'TopicMismatch';
        finding.Severity__c = 'High';
        finding.AffectedTestCount__c = 2;
        finding.FailurePattern__c = 'Topic routing failure';
        finding.RootCause__c = 'Insufficient classification rules';
        finding.Status__c = 'Open';
        insert finding;

        AFTC_Recommendation__c rec = new AFTC_Recommendation__c();
        rec.Finding__c = finding.Id;
        rec.Agent__c = agent.Id;
        rec.CurrentScript__c = '| old script';
        rec.RecommendedScript__c = '| new script';
        rec.Reasoning__c = 'Fix topic routing';
        rec.RiskLevel__c = 'Low';
        rec.ExpectedImprovement__c = 'Fix 2 failing tests';
        rec.Status__c = 'Pending';
        insert rec;
    }

    @IsTest
    static void testGetAgents() {
        List<AFTC_Agent__c> agents = AftcController.getAgents();
        System.assertEquals(1, agents.size(), 'Should return 1 agent');
    }

    @IsTest
    static void testGetAgentDetail() {
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        AFTC_Agent__c detail = AftcController.getAgentDetail(agent.Id);
        System.assertNotEquals(null, detail, 'Agent detail should not be null');
        System.assertEquals('Test_Agent__c', detail.ApiName__c);
    }

    @IsTest
    static void testGetTestSuites() {
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        List<AFTC_Test_Suite__c> suites = AftcController.getTestSuites(agent.Id);
        System.assertEquals(1, suites.size());
    }

    @IsTest
    static void testGetTestCasesByCategory() {
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        List<AFTC_Test_Case__c> cases = AftcController.getTestCasesByCategory(agent.Id, 'Security');
        System.assertEquals(1, cases.size(), 'Should return 1 test case for Security category');
        System.assertEquals('Test input', cases[0].InputUtterance__c);
    }

    @IsTest
    static void testGetTestCasesBySuite() {
        AFTC_Test_Suite__c suite = [SELECT Id FROM AFTC_Test_Suite__c LIMIT 1];
        List<AFTC_Test_Case__c> cases = AftcController.getTestCasesBySuite(suite.Id);
        System.assertEquals(1, cases.size(), 'Should return 1 test case for suite');
        System.assertEquals(0, AftcController.getTestCasesBySuite(null).size());
    }

    @IsTest
    static void testGetTestCasesWithStepsForExport() {
        AFTC_Test_Suite__c suite = [SELECT Id FROM AFTC_Test_Suite__c LIMIT 1];
        List<Map<String, Object>> rows = AftcController.getTestCasesWithStepsForExport(suite.Id);
        System.assertNotEquals(null, rows);
        System.assert(rows.size() >= 1, 'Should return at least 1 row');
        System.assert(rows[0].containsKey('name'));
        System.assert(rows[0].containsKey('turnNumber'));
        System.assertEquals(0, AftcController.getTestCasesWithStepsForExport(null).size());
    }

    @IsTest
    static void testGetTestCasesWithStepsForExportByCategory() {
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        List<Map<String, Object>> rows = AftcController.getTestCasesWithStepsForExportByCategory(agent.Id, 'Security');
        System.assertNotEquals(null, rows);
        System.assert(rows.size() >= 1, 'Should return at least 1 row for Security');
        System.assert(rows[0].containsKey('name'));
        System.assert(rows[0].containsKey('turnNumber'));
        System.assertEquals(0, AftcController.getTestCasesWithStepsForExportByCategory(null, 'Security').size());
        System.assertEquals(0, AftcController.getTestCasesWithStepsForExportByCategory(agent.Id, '').size());
    }

    @IsTest
    static void testGetTestCasesWithStepsForExportByAgent() {
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        List<Map<String, Object>> rows = AftcController.getTestCasesWithStepsForExportByAgent(agent.Id);
        System.assertNotEquals(null, rows);
        System.assert(rows.size() >= 1, 'Should return at least 1 row');
        System.assert(rows[0].containsKey('name'));
        System.assertEquals(0, AftcController.getTestCasesWithStepsForExportByAgent(null).size());
    }

    @IsTest
    static void testGetTestCasesBySuiteAndCategory() {
        AFTC_Test_Suite__c suite = [SELECT Id FROM AFTC_Test_Suite__c LIMIT 1];
        List<AFTC_Test_Case__c> cases = AftcController.getTestCasesBySuiteAndCategory(suite.Id, 'Security');
        System.assertEquals(1, cases.size(), 'Should return 1 test case for suite+Security');
        System.assertEquals('Test input', cases[0].InputUtterance__c);
        System.assertEquals(0, AftcController.getTestCasesBySuiteAndCategory(suite.Id, 'Nonexistent').size());
        System.assertEquals(0, AftcController.getTestCasesBySuiteAndCategory(null, 'Security').size());
    }

    @IsTest
    static void testGetRecentRuns() {
        List<AFTC_Test_Run__c> runs = AftcController.getRecentRuns();
        System.assertEquals(1, runs.size());
    }

    @IsTest
    static void testGetTestResults() {
        AFTC_Test_Run__c run = [SELECT Id FROM AFTC_Test_Run__c LIMIT 1];
        List<AFTC_Test_Result__c> results = AftcController.getTestResults(run.Id);
        System.assertEquals(1, results.size());
    }

    @IsTest
    static void testGetTestResultsForExport() {
        AFTC_Test_Run__c run = [SELECT Id FROM AFTC_Test_Run__c LIMIT 1];
        List<Map<String, Object>> rows = AftcController.getTestResultsForExport(run.Id);
        System.assertNotEquals(null, rows);
        System.assertEquals(1, rows.size(), 'Single-turn result should produce 1 row');
        System.assertEquals('No', rows[0].get('isMultiTurn'));
        List<Map<String, Object>> nullResult = AftcController.getTestResultsForExport(null);
        System.assertNotEquals(null, nullResult);
        System.assertEquals(0, nullResult.size());
    }

    @IsTest
    static void testGetTestResultsForAllRunsExport() {
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        List<Map<String, Object>> rows = AftcController.getTestResultsForAllRunsExport(agent.Id);
        System.assertNotEquals(null, rows);
        System.assert(rows.size() >= 1, 'Should have at least 1 result from test data');
        List<Map<String, Object>> nullResult = AftcController.getTestResultsForAllRunsExport(null);
        System.assertNotEquals(null, nullResult);
        System.assertEquals(0, nullResult.size());
    }

    @IsTest
    static void testGetFindings() {
        AFTC_Test_Run__c run = [SELECT Id FROM AFTC_Test_Run__c LIMIT 1];
        List<AFTC_Finding__c> findings = AftcController.getFindings(run.Id);
        System.assertEquals(1, findings.size());
    }

    @IsTest
    static void testGetFindingsNull() {
        List<AFTC_Finding__c> findings = AftcController.getFindings(null);
        System.assertEquals(0, findings.size());
    }

    @IsTest
    static void testGetContextFromRecord() {
        AFTC_Finding__c finding = [SELECT Id FROM AFTC_Finding__c LIMIT 1];
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        AFTC_Test_Run__c run = [SELECT Id FROM AFTC_Test_Run__c LIMIT 1];
        AFTC_Test_Result__c result = [SELECT Id FROM AFTC_Test_Result__c LIMIT 1];

        Map<String, Id> ctxFinding = AftcController.getContextFromRecord(finding.Id, 'AFTC_Finding__c');
        System.assertEquals(2, ctxFinding.size());
        System.assertEquals(agent.Id, ctxFinding.get('agentId'));
        System.assertEquals(run.Id, ctxFinding.get('testRunId'));

        Map<String, Id> ctxResult = AftcController.getContextFromRecord(result.Id, 'AFTC_Test_Result__c');
        System.assertEquals(2, ctxResult.size());
        System.assertEquals(agent.Id, ctxResult.get('agentId'));
        System.assertEquals(run.Id, ctxResult.get('testRunId'));

        Map<String, Id> ctxEmpty = AftcController.getContextFromRecord(null, 'AFTC_Finding__c');
        System.assertEquals(0, ctxEmpty.size());
    }

    @IsTest
    static void testGetAgentFromTestRun() {
        AFTC_Test_Run__c run = [SELECT Id, Agent__c FROM AFTC_Test_Run__c LIMIT 1];
        Id agentId = AftcController.getAgentFromTestRun(run.Id);
        System.assertEquals(run.Agent__c, agentId);
        System.assertEquals(null, AftcController.getAgentFromTestRun(null));
    }

    @IsTest
    static void testGetPendingRecommendations() {
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        List<AFTC_Recommendation__c> recs = AftcController.getPendingRecommendations(agent.Id);
        System.assertEquals(1, recs.size());
    }

    @IsTest
    static void testGetScriptSnapshots() {
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        List<AFTC_Script_Snapshot__c> snaps = AftcController.getScriptSnapshots(agent.Id);
        System.assertEquals(1, snaps.size());
    }

    @IsTest
    static void testRejectRecommendation() {
        AFTC_Recommendation__c rec = [SELECT Id, Finding__c FROM AFTC_Recommendation__c LIMIT 1];
        Id findingId = rec.Finding__c;
        AftcController.rejectRecommendation(rec.Id);
        rec = [SELECT Status__c FROM AFTC_Recommendation__c WHERE Id = :rec.Id];
        System.assertEquals('Rejected', rec.Status__c);
        AFTC_Finding__c finding = [SELECT Status__c FROM AFTC_Finding__c WHERE Id = :findingId];
        System.assertEquals('WontFix', finding.Status__c, 'Related finding should be WontFix when recommendation is rejected');
    }

    @IsTest
    static void testReopenFindingAndRegenerate() {
        AFTC_Finding__c finding = [SELECT Id, TestRun__c FROM AFTC_Finding__c LIMIT 1];
        finding.Status__c = 'WontFix';
        update finding;
        Test.startTest();
        AftcController.reopenFindingAndRegenerate(finding.Id, null);
        Test.stopTest();
        finding = [SELECT Status__c FROM AFTC_Finding__c WHERE Id = :finding.Id];
        System.assertEquals('Open', finding.Status__c, 'Finding should be reopened to Open');
    }

    @IsTest
    static void testReopenWontFixFindingsAndRegenerate() {
        AFTC_Finding__c finding = [SELECT Id, TestRun__c FROM AFTC_Finding__c LIMIT 1];
        finding.Status__c = 'WontFix';
        update finding;
        Id testRunId = finding.TestRun__c;
        Test.startTest();
        AftcController.reopenWontFixFindingsAndRegenerate(testRunId, null, null);
        Test.stopTest();
        finding = [SELECT Status__c FROM AFTC_Finding__c WHERE Id = :finding.Id];
        System.assertEquals('Open', finding.Status__c, 'WontFix finding should be reopened to Open');
    }

    @IsTest
    static void testGetCategoryCountsByAgent() {
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        List<Map<String, Object>> counts = AftcController.getCategoryCountsByAgent(agent.Id);
        System.assertNotEquals(null, counts);
        System.assertEquals(1, counts.size(), 'Should return 1 category (Security)');
        System.assertEquals('Security', counts[0].get('category'));
        System.assertEquals(1, counts[0].get('count'));
    }

    @IsTest
    static void testGetCategoryCountsBySuite() {
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        List<Map<String, Object>> counts = AftcController.getCategoryCountsBySuite(agent.Id);
        System.assertNotEquals(null, counts);
        System.assertEquals(1, counts.size(), 'Should return 1 row for Test Suite + Security');
        System.assertEquals('Test Suite', counts[0].get('suiteName'));
        System.assertEquals('Security', counts[0].get('category'));
        System.assertEquals(1, counts[0].get('count'));
    }

    @IsTest
    static void testGetCategoryBreakdownBySuite() {
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        List<Map<String, Object>> breakdown = AftcController.getCategoryBreakdownBySuite(agent.Id);
        System.assertNotEquals(null, breakdown);
        System.assertEquals(1, breakdown.size(), 'Should return 1 row for Test Suite + Security');
        System.assertEquals('Test Suite', breakdown[0].get('suiteName'));
        System.assertEquals('Security', breakdown[0].get('category'));
        System.assertEquals(1, breakdown[0].get('total'));
        System.assertEquals(0, breakdown[0].get('passed'));
        System.assertEquals(1, breakdown[0].get('failed'));
    }

    @IsTest
    static void testStartAutoPilotTestRun() {
        AFTC_Test_Suite__c suite = [SELECT Id FROM AFTC_Test_Suite__c LIMIT 1];
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        Test.startTest();
        Id runId = AftcController.startAutoPilotTestRun(suite.Id, agent.Id, 'Auto', null);
        Test.stopTest();
        System.assertNotEquals(null, runId);
        AFTC_Test_Run__c run = [SELECT Id, RunType__c, Status__c FROM AFTC_Test_Run__c WHERE Id = :runId];
        System.assertEquals('AutoPilot', run.RunType__c);
        System.assert(
            run.Status__c == 'Queued' || run.Status__c == 'Running' || run.Status__c == 'Completed',
            'Status should be Queued, Running, or Completed (batch may finish quickly in test)'
        );
    }

    @IsTest
    static void testStartAutopilotSessionAndRun() {
        AFTC_Test_Suite__c suite = [SELECT Id FROM AFTC_Test_Suite__c LIMIT 1];
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        Test.startTest();
        Map<String, Object> result = AftcController.startAutopilotSessionAndRun(
            suite.Id, agent.Id, 'Auto', null, 'ReplaceSection', 10
        );
        Test.stopTest();
        System.assertNotEquals(null, result.get('sessionId'));
        System.assertNotEquals(null, result.get('runId'));
        Id sessionId = (Id) result.get('sessionId');
        Id runId = (Id) result.get('runId');
        AFTC_Autopilot_Run__c session = [SELECT Id, Status__c, MaxIterations__c FROM AFTC_Autopilot_Run__c WHERE Id = :sessionId];
        System.assertEquals('Running', session.Status__c);
        System.assertEquals(10, session.MaxIterations__c);
        AFTC_Test_Run__c run = [SELECT Id, RunType__c, AutopilotRun__c, IterationNumber__c FROM AFTC_Test_Run__c WHERE Id = :runId];
        System.assertEquals('AutoPilot', run.RunType__c);
        System.assertEquals(sessionId, run.AutopilotRun__c);
        System.assertEquals(1, run.IterationNumber__c);
    }

    @IsTest
    static void testActivateLatestAgentVersion() {
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        Test.startTest();
        Boolean result = AftcController.activateLatestAgentVersion(agent.Id);
        Test.stopTest();
        System.assertEquals(true, result);
    }

    @IsTest
    static void testGetAutoPilotStatus() {
        AFTC_Test_Run__c run = [SELECT Id, Status__c, TotalCases__c, PassedCount__c, PassRate__c FROM AFTC_Test_Run__c LIMIT 1];
        Map<String, Object> status = AftcController.getAutoPilotStatus(run.Id);
        System.assertNotEquals(null, status);
        System.assertEquals(10, status.get('total'));
        System.assertEquals(8, status.get('passed'));
        System.assertEquals(2, status.get('failed'));
        System.assertEquals(80, status.get('passRate'));
        System.assertEquals('Completed', status.get('status'));

        Map<String, Object> nullStatus = AftcController.getAutoPilotStatus(null);
        System.assertEquals(0, nullStatus.get('passRate'));
        System.assertEquals(0, nullStatus.get('total'));
        System.assertEquals('Unknown', nullStatus.get('status'));
    }
}
