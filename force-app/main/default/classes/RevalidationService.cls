public with sharing class RevalidationService {

    public static Id revalidate(Id scriptChangeId) {
        AFTC_Script_Change__c change = [
            SELECT Id, Agent__c, Recommendation__c,
                   Recommendation__r.Finding__c, Recommendation__r.Finding__r.TestRun__c
            FROM AFTC_Script_Change__c
            WHERE Id = :scriptChangeId WITH USER_MODE LIMIT 1
        ];

        Id originalRunId = change.Recommendation__r.Finding__r.TestRun__c;

        List<AFTC_Test_Result__c> failedResults = [
            SELECT TestCase__c, TestCase__r.TestSuite__c
            FROM AFTC_Test_Result__c
            WHERE TestRun__c = :originalRunId AND Status__c = 'Fail'
            WITH USER_MODE
        ];

        if (failedResults.isEmpty()) return null;

        AFTC_Test_Run__c revalRun = new AFTC_Test_Run__c();
        revalRun.Agent__c = change.Agent__c;
        revalRun.TestSuite__c = failedResults[0].TestCase__r.TestSuite__c;
        revalRun.RunType__c = 'Revalidation';
        revalRun.Status__c = 'Queued';
        revalRun.TotalCases__c = failedResults.size();
        revalRun.PreviousRunId__c = originalRunId;
        revalRun.ExecutionMode__c = 'Auto';
        revalRun.StartedAt__c = Datetime.now();
        Database.insert(revalRun, AccessLevel.USER_MODE);

        change.RevalidationRun__c = revalRun.Id;
        Database.update(change, AccessLevel.USER_MODE);

        Database.executeBatch(new TestExecBatch(revalRun.Id, 'Auto'), 5);

        return revalRun.Id;
    }

    public static void computeImprovementDelta(Id scriptChangeId) {
        AFTC_Script_Change__c change = [
            SELECT Id, RevalidationRun__c,
                   Recommendation__r.Finding__r.TestRun__c
            FROM AFTC_Script_Change__c
            WHERE Id = :scriptChangeId WITH USER_MODE LIMIT 1
        ];

        if (change.RevalidationRun__c == null) return;

        AFTC_Test_Run__c originalRun = [
            SELECT PassRate__c FROM AFTC_Test_Run__c
            WHERE Id = :change.Recommendation__r.Finding__r.TestRun__c
            WITH USER_MODE LIMIT 1
        ];

        AFTC_Test_Run__c revalRun = [
            SELECT PassRate__c FROM AFTC_Test_Run__c
            WHERE Id = :change.RevalidationRun__c
            WITH USER_MODE LIMIT 1
        ];

        Decimal originalRate = originalRun.PassRate__c != null ? originalRun.PassRate__c : 0;
        Decimal revalRate = revalRun.PassRate__c != null ? revalRun.PassRate__c : 0;
        Decimal delta = revalRate - originalRate;

        change.ImprovementDelta__c = delta;
        change.DeployStatus__c = delta >= 0 ? 'Deployed' : 'Deployed';
        Database.update(change, AccessLevel.USER_MODE);

        AFTC_Progress__e evt = new AFTC_Progress__e();
        evt.RunId__c = String.valueOf(change.RevalidationRun__c);
        evt.EventType__c = 'RevalidationComplete';
        evt.Message__c = 'Revalidation complete. Improvement: '
            + (delta >= 0 ? '+' : '') + delta.setScale(1) + '%';
        EventBus.publish(evt);
    }
}
