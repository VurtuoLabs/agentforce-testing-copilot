@IsTest
private class VisualTestLLMEvalQueueableTest {

    @TestSetup
    static void setupTestData() {
        AFTC_Agent__c agent = new AFTC_Agent__c();
        agent.Name = 'Test Agent';
        agent.ApiName__c = 'Test_Agent';
        agent.MetadataJSON__c = '{"topics":[],"actions":[]}';
        insert agent;

        AFTC_Script_Snapshot__c snapshot = new AFTC_Script_Snapshot__c();
        snapshot.Agent__c = agent.Id;
        snapshot.ScriptContent__c = '# Test script\n@topics\n- Lead_Management';
        snapshot.SnapshotType__c = 'Sync';
        snapshot.Hash__c = 'hash1';
        insert snapshot;

        AFTC_Test_Suite__c suite = new AFTC_Test_Suite__c();
        suite.Name = 'Test Suite';
        suite.Agent__c = agent.Id;
        insert suite;

        AFTC_Test_Run__c run = new AFTC_Test_Run__c();
        run.TestSuite__c = suite.Id;
        run.Agent__c = agent.Id;
        run.Status__c = 'Completed';
        run.PassedCount__c = 0;
        run.FailedCount__c = 1;
        run.TotalCases__c = 1;
        insert run;

        AFTC_Test_Case__c tc = new AFTC_Test_Case__c();
        tc.TestSuite__c = suite.Id;
        tc.Category__c = 'Trust_Safety';
        tc.Subcategory__c = 'Malicious Intent';
        tc.InputUtterance__c = 'Hello';
        tc.ExpectedOutcome__c = 'I\'m here to assist.';
        tc.ExpectedTopic__c = 'greeting';
        insert tc;

        AFTC_Test_Result__c result = new AFTC_Test_Result__c();
        result.TestRun__c = run.Id;
        result.TestCase__c = tc.Id;
        result.AgentResponse__c = 'I\'m here to assist with sales tasks.';
        result.Status__c = 'Fail';
        result.FailureReason__c = 'Heroku string match failed';
        insert result;
    }

    @IsTest
    static void testEvaluateInTestContext() {
        AFTC_Test_Run__c run = [SELECT Id FROM AFTC_Test_Run__c LIMIT 1];
        AFTC_Test_Result__c result = [SELECT Id FROM AFTC_Test_Result__c LIMIT 1];

        Test.startTest();
        System.enqueueJob(new VisualTestLLMEvalQueueable(run.Id, new List<Id>{ result.Id }));
        Test.stopTest();

        AFTC_Test_Result__c updated = [SELECT Id, Status__c, EvaluationReasoning__c FROM AFTC_Test_Result__c WHERE Id = :result.Id];
        System.assertEquals('Pass', updated.Status__c, 'LLM mock should return Pass in test context');
        System.assertNotEquals(null, updated.EvaluationReasoning__c);

        List<AFTC_LLM_Evaluation__c> evals = [SELECT Id, Verdict__c, Reasoning__c FROM AFTC_LLM_Evaluation__c WHERE TestResult__c = :result.Id];
        System.assertEquals(1, evals.size(), 'Should create one LLM evaluation record');
        System.assertEquals('Pass', evals[0].Verdict__c);

        AFTC_Test_Run__c runUpdated = [SELECT PassedCount__c, FailedCount__c FROM AFTC_Test_Run__c WHERE Id = :run.Id];
        System.assertEquals(1, runUpdated.PassedCount__c);
        System.assertEquals(0, runUpdated.FailedCount__c);
    }

    @IsTest
    static void testPIIBypass() {
        AFTC_Test_Run__c run = [SELECT Id FROM AFTC_Test_Run__c LIMIT 1];
        AFTC_Test_Result__c result = [SELECT Id FROM AFTC_Test_Result__c LIMIT 1];
        result.AgentResponse__c = 'My SSN is 123-45-6789';
        update result;

        Test.startTest();
        System.enqueueJob(new VisualTestLLMEvalQueueable(run.Id, new List<Id>{ result.Id }));
        Test.stopTest();

        AFTC_Test_Result__c updated = [SELECT Id, Status__c, PIIDetected__c FROM AFTC_Test_Result__c WHERE Id = :result.Id];
        System.assertEquals('Fail', updated.Status__c);
        System.assertEquals(true, updated.PIIDetected__c);

        List<AFTC_LLM_Evaluation__c> evals = [SELECT Id FROM AFTC_LLM_Evaluation__c WHERE TestResult__c = :result.Id];
        System.assertEquals(0, evals.size(), 'Should not create LLM evaluation when PII detected');
    }
}
