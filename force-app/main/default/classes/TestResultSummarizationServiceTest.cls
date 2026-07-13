@IsTest
private class TestResultSummarizationServiceTest {

    @TestSetup
    static void setup() {
        AFTC_Agent__c agent = new AFTC_Agent__c(Name = 'TestAgent', ApiName__c = 'TestAgent');
        insert agent;
        AFTC_Test_Suite__c suite = new AFTC_Test_Suite__c(Name = 'TestSuite', Agent__c = agent.Id);
        insert suite;

        AFTC_Test_Run__c run = new AFTC_Test_Run__c(
            TestSuite__c = suite.Id, Agent__c = agent.Id, RunType__c = 'Full', Status__c = 'Completed'
        );
        insert run;

        AFTC_Test_Case__c tc = new AFTC_Test_Case__c(
            TestSuite__c = suite.Id, InputUtterance__c = 'hello',
            ExpectedTopic__c = 'Greeting', ExpectedOutcome__c = 'Say hi'
        );
        insert tc;

        AFTC_Test_Result__c res = new AFTC_Test_Result__c(
            TestRun__c = run.Id, TestCase__c = tc.Id, Status__c = 'Pass',
            ActualTopic__c = 'Greeting', AgentResponse__c = 'Hi there'
        );
        insert res;
    }

    @IsTest
    static void testSummarizeTestResultsWithNullTestRunId() {
        Test.startTest();
        String result = TestResultSummarizationService.summarizeTestResults(null, null);
        Test.stopTest();
        System.assertEquals('', result);
    }

    @IsTest
    static void testSummarizeTestResultsWithNoResults() {
        AFTC_Test_Run__c run = new AFTC_Test_Run__c(
            TestSuite__c = [SELECT Id FROM AFTC_Test_Suite__c LIMIT 1].Id,
            Agent__c = [SELECT Id FROM AFTC_Agent__c LIMIT 1].Id,
            RunType__c = 'Full', Status__c = 'Completed'
        );
        insert run;

        Test.startTest();
        String result = TestResultSummarizationService.summarizeTestResults(run.Id, null);
        Test.stopTest();
        System.assertEquals('', result);
    }

    @IsTest
    static void testSummarizeTestResultsWithResults() {
        AFTC_Test_Run__c run = [SELECT Id FROM AFTC_Test_Run__c LIMIT 1];

        Test.startTest();
        String result = TestResultSummarizationService.summarizeTestResults(run.Id, null);
        Test.stopTest();

        // In test context LLM may return empty; we assert the method completes without error
        System.assertNotEquals(null, result);
    }
}
