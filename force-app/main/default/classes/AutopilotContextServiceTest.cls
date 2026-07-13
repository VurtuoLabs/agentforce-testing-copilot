@IsTest
private class AutopilotContextServiceTest {

    @TestSetup
    static void setup() {
        AFTC_Agent__c agent = new AFTC_Agent__c(Name = 'TestAgent', ApiName__c = 'TestAgent');
        insert agent;
        AFTC_Test_Suite__c suite = new AFTC_Test_Suite__c(Name = 'TestSuite', Agent__c = agent.Id);
        insert suite;

        AFTC_Autopilot_Run__c session = new AFTC_Autopilot_Run__c(
            Agent__c = agent.Id, TestSuite__c = suite.Id, Status__c = 'Running'
        );
        insert session;

        AFTC_Test_Run__c run1 = new AFTC_Test_Run__c(
            TestSuite__c = suite.Id, Agent__c = agent.Id, RunType__c = 'AutoPilot',
            AutopilotRun__c = session.Id, IterationNumber__c = 1, Status__c = 'Completed'
        );
        insert run1;

        AFTC_Test_Case__c tc = new AFTC_Test_Case__c(
            TestSuite__c = suite.Id, InputUtterance__c = 'hello',
            ExpectedTopic__c = 'Greeting', ExpectedOutcome__c = 'Say hi'
        );
        insert tc;

        AFTC_Test_Result__c res1 = new AFTC_Test_Result__c(
            TestRun__c = run1.Id, TestCase__c = tc.Id, Status__c = 'Pass'
        );
        insert res1;

        AFTC_Autopilot_Iteration__c iter1 = new AFTC_Autopilot_Iteration__c(
            AutopilotRun__c = session.Id, IterationNumber__c = 1, TestRun__c = run1.Id,
            PassRate__c = 100, Total__c = 1, Passed__c = 1, Failed__c = 0
        );
        insert iter1;
    }

    @IsTest
    static void testGetContextReturnsNullForNonAutopilotRun() {
        AFTC_Test_Run__c run = new AFTC_Test_Run__c(
            TestSuite__c = [SELECT Id FROM AFTC_Test_Suite__c LIMIT 1].Id,
            Agent__c = [SELECT Id FROM AFTC_Agent__c LIMIT 1].Id,
            RunType__c = 'Full', Status__c = 'Completed'
        );
        insert run;
        String ctx = AutopilotContextService.getContext(run.Id);
        System.assertEquals(null, ctx);
    }

    @IsTest
    static void testGetContextReturnsNullForIteration1() {
        AFTC_Test_Run__c run = [SELECT Id FROM AFTC_Test_Run__c WHERE AutopilotRun__c != null AND IterationNumber__c = 1 LIMIT 1];
        String ctx = AutopilotContextService.getContext(run.Id);
        System.assertEquals(null, ctx, 'Iteration 1 has no previous iterations');
    }

    @IsTest
    static void testPrependContextReturnsPromptUnchangedWhenNoContext() {
        String prompt = 'Original prompt';
        String result = AutopilotContextService.prependContext(null, prompt, 'analysis');
        System.assertEquals(prompt, result);
    }

    @IsTest
    static void testPrependContextWithIteration2AndRegressions() {
        AFTC_Autopilot_Run__c session = [SELECT Id FROM AFTC_Autopilot_Run__c LIMIT 1];
        AFTC_Test_Suite__c suite = [SELECT Id FROM AFTC_Test_Suite__c LIMIT 1];
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        AFTC_Test_Case__c tc = [SELECT Id FROM AFTC_Test_Case__c LIMIT 1];

        AFTC_Test_Run__c run2 = new AFTC_Test_Run__c(
            TestSuite__c = suite.Id, Agent__c = agent.Id, RunType__c = 'AutoPilot',
            AutopilotRun__c = session.Id, IterationNumber__c = 2, Status__c = 'Completed'
        );
        insert run2;

        AFTC_Test_Result__c res2 = new AFTC_Test_Result__c(
            TestRun__c = run2.Id, TestCase__c = tc.Id, Status__c = 'Fail'
        );
        insert res2;

        Test.startTest();
        String ctx = AutopilotContextService.getContext(run2.Id);
        String prompt = 'My analysis prompt';
        String result = AutopilotContextService.prependContext(run2.Id, prompt, 'analysis');
        Test.stopTest();

        System.assertNotEquals(null, ctx);
        System.assert(result.contains('AUTOPILOT CONTEXT'));
        System.assert(result.contains('Iteration 2'));
        System.assert(result.contains('REGRESSIONS'));
        System.assert(result.contains('hello'));
        System.assert(result.contains('My analysis prompt'));
    }

    @IsTest
    static void testSummarizePreviousFixesReturnsEmptyForIteration1() {
        AFTC_Autopilot_Run__c session = [SELECT Id FROM AFTC_Autopilot_Run__c LIMIT 1];
        Test.startTest();
        String result = AutopilotContextService.summarizePreviousFixes(session.Id, 1, null);
        Test.stopTest();
        System.assertEquals('', result, 'Iteration 1 has no previous fixes');
    }

    @IsTest
    static void testSummarizePreviousFixesReturnsEmptyForNullAutopilotRunId() {
        Test.startTest();
        String result = AutopilotContextService.summarizePreviousFixes(null, 2, null);
        Test.stopTest();
        System.assertEquals('', result);
    }

    @IsTest
    static void testSummarizePreviousFixesWithIteration2() {
        AFTC_Autopilot_Run__c session = [SELECT Id FROM AFTC_Autopilot_Run__c LIMIT 1];
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        AFTC_Finding__c finding = new AFTC_Finding__c(
            TestRun__c = [SELECT Id FROM AFTC_Test_Run__c LIMIT 1].Id,
            Agent__c = agent.Id, FindingType__c = 'TopicMismatch', Status__c = 'Fixed',
            RootCause__c = 'Test', FailurePattern__c = 'Test'
        );
        insert finding;
        AFTC_Recommendation__c rec = new AFTC_Recommendation__c(
            Finding__c = finding.Id, Agent__c = agent.Id, Status__c = 'Applied',
            Reasoning__c = 'Fixed topic routing', ExpectedImprovement__c = 'Better routing'
        );
        insert rec;
        AFTC_Autopilot_Iteration__c iter1 = [SELECT Id FROM AFTC_Autopilot_Iteration__c LIMIT 1];
        iter1.Recommendation__c = rec.Id;
        update iter1;

        Test.startTest();
        String result = AutopilotContextService.summarizePreviousFixes(session.Id, 2, null);
        Test.stopTest();

        // In test context LLM may return empty; we assert the method completes without error
        System.assertNotEquals(null, result);
    }
}
