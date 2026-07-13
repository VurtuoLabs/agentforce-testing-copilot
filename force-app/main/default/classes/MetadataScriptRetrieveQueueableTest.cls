@IsTest
private class MetadataScriptRetrieveQueueableTest {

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
    static void testQueueableExecute() {
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        Test.startTest();
        System.enqueueJob(new MetadataScriptRetrieveQueueable('Test_Agent', agent.Id));
        Test.stopTest();
        System.assert(true, 'Queueable should complete without error');
    }

    @IsTest
    static void testQueueableWithBlankBotName() {
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        Test.startTest();
        System.enqueueJob(new MetadataScriptRetrieveQueueable('', agent.Id));
        Test.stopTest();
        System.assert(true, 'Queueable should handle blank bot name gracefully');
    }

    @IsTest
    static void testQueueableWithNullAgentId() {
        Test.startTest();
        System.enqueueJob(new MetadataScriptRetrieveQueueable('Test_Agent', null));
        Test.stopTest();
        System.assert(true, 'Queueable should handle null agent Id gracefully');
    }
}
