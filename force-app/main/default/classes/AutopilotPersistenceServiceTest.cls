@IsTest
private class AutopilotPersistenceServiceTest {

    @TestSetup
    static void setup() {
        AFTC_Agent__c agent = new AFTC_Agent__c(Name = 'TestAgent', ApiName__c = 'TestAgent');
        insert agent;
        AFTC_Test_Suite__c suite = new AFTC_Test_Suite__c(Name = 'TestSuite', Agent__c = agent.Id);
        insert suite;
    }

    @IsTest
    static void testCreateSessionAndAppendLog() {
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        AFTC_Test_Suite__c suite = [SELECT Id FROM AFTC_Test_Suite__c LIMIT 1];

        Test.startTest();
        Id sessionId = AutopilotPersistenceService.createSession(
            agent.Id, suite.Id, 'Auto', 'model', 'ReplaceSection', 10
        );
        AutopilotPersistenceService.appendLog(sessionId, 'Phase1', 'Message1');
        AutopilotPersistenceService.appendLog(sessionId, 'Phase2', 'Message2');
        Test.stopTest();

        System.assertNotEquals(null, sessionId);
        AFTC_Autopilot_Run__c session = [SELECT Id, Status__c, MaxIterations__c FROM AFTC_Autopilot_Run__c WHERE Id = :sessionId];
        System.assertEquals('Running', session.Status__c);
        System.assertEquals(10, session.MaxIterations__c);

        List<AFTC_Autopilot_Log__c> logs = [SELECT Id, Phase__c, Message__c FROM AFTC_Autopilot_Log__c WHERE AutopilotRun__c = :sessionId ORDER BY Sequence__c];
        System.assertEquals(2, logs.size());
        System.assertEquals('Phase1', logs[0].Phase__c);
        System.assertEquals('Message1', logs[0].Message__c);
    }

    @IsTest
    static void testCreateIterationAndCompleteSession() {
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        AFTC_Test_Suite__c suite = [SELECT Id FROM AFTC_Test_Suite__c LIMIT 1];

        Id sessionId = AutopilotPersistenceService.createSession(agent.Id, suite.Id, 'Auto', null, 'ReplaceSection', 5);

        AFTC_Test_Run__c run = new AFTC_Test_Run__c(
            TestSuite__c = suite.Id, Agent__c = agent.Id, RunType__c = 'AutoPilot',
            Status__c = 'Completed', AutopilotRun__c = sessionId, IterationNumber__c = 1
        );
        insert run;

        Test.startTest();
        Id iterId = AutopilotPersistenceService.createIteration(sessionId, 1, run.Id, 80, 10, 8, 2);
        AutopilotPersistenceService.completeSession(sessionId, 'Completed', 80, 1, false, null);
        Test.stopTest();

        System.assertNotEquals(null, iterId);
        AFTC_Autopilot_Iteration__c iter = [SELECT Id, PassRate__c, Total__c, Passed__c, Failed__c FROM AFTC_Autopilot_Iteration__c WHERE Id = :iterId];
        System.assertEquals(80, iter.PassRate__c);
        System.assertEquals(10, iter.Total__c);
        System.assertEquals(8, iter.Passed__c);
        System.assertEquals(2, iter.Failed__c);

        AFTC_Autopilot_Run__c session = [SELECT Id, Status__c, FinalPassRate__c, TotalIterations__c, CompletedAt__c FROM AFTC_Autopilot_Run__c WHERE Id = :sessionId];
        System.assertEquals('Completed', session.Status__c);
        System.assertEquals(80, session.FinalPassRate__c);
        System.assertEquals(1, session.TotalIterations__c);
        System.assertNotEquals(null, session.CompletedAt__c);
    }

    @IsTest
    static void testSetStopRequested() {
        AFTC_Agent__c agent = [SELECT Id FROM AFTC_Agent__c LIMIT 1];
        AFTC_Test_Suite__c suite = [SELECT Id FROM AFTC_Test_Suite__c LIMIT 1];
        Id sessionId = AutopilotPersistenceService.createSession(agent.Id, suite.Id, 'Auto', null, 'ReplaceSection', 10);

        Test.startTest();
        AutopilotPersistenceService.setStopRequested(sessionId);
        Test.stopTest();

        AFTC_Autopilot_Run__c session = [SELECT Id, StopRequested__c FROM AFTC_Autopilot_Run__c WHERE Id = :sessionId];
        System.assertEquals(true, session.StopRequested__c);
    }
}
