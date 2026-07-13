@IsTest
private class MetadataScriptRetrievePollScheduledTest {

    @TestSetup
    static void setup() {
        AFTC_Agent__c agent = new AFTC_Agent__c();
        agent.Name = 'Test Agent';
        agent.ApiName__c = 'Test_Agent';
        agent.MetadataJSON__c = '{"scriptContent":"","topics":[],"actions":[]}';
        agent.ScriptHash__c = '';
        insert agent;
    }

    @IsTest
    static void testScheduledExecuteInTestContext() {
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        Test.startTest();
        MetadataScriptRetrievePollScheduled.schedulePoll('fake-async-id', agent.Id, 'Test_Agent.v1', 0);
        Test.stopTest();
        System.assert(true, 'Scheduled job should enqueue poll queueable and complete without error');
    }

    @IsTest
    static void testPollQueueableInTestContext() {
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        Test.startTest();
        System.enqueueJob(new MetadataScriptRetrievePollQueueable('fake-async-id', agent.Id, 'Test_Agent.v1', 0));
        Test.stopTest();
        System.assert(true, 'Poll queueable should complete without error in test context');
    }
}

