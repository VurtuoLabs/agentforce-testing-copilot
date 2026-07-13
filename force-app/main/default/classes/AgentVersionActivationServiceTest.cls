@IsTest
private class AgentVersionActivationServiceTest {

    @TestSetup
    static void setup() {
        AFTC_Agent__c agent = new AFTC_Agent__c();
        agent.Name = 'Test Agent';
        agent.ApiName__c = 'TestBot';
        agent.MetadataJSON__c = '{}';
        agent.TopicCount__c = 0;
        agent.ActionCount__c = 0;
        insert agent;
    }

    @IsTest
    static void testActivateLatestVersionInTestContext() {
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        Test.startTest();
        Boolean result = AgentVersionActivationService.activateLatestVersion(agent.Id);
        Test.stopTest();
        System.assertEquals(true, result, 'In test context should return true without making callout');
    }

    @IsTest
    static void testActivateLatestVersionByApiNameInTestContext() {
        Test.startTest();
        Boolean result = AgentVersionActivationService.activateLatestVersionByApiName('TestBot');
        Test.stopTest();
        System.assertEquals(true, result, 'In test context should return true');
    }

    @IsTest
    static void testActivateLatestVersionByApiNameBlankThrows() {
        Boolean threw = false;
        try {
            AgentVersionActivationService.activateLatestVersionByApiName('');
        } catch (AgentVersionActivationService.AgentVersionActivationException e) {
            threw = true;
            System.assert(e.getMessage().contains('Agent API name is required'));
        }
        System.assert(threw, 'Should throw when agentApiName is blank');
    }
}
