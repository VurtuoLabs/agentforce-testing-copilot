public with sharing class DeploySnapshotQueueable implements Queueable {

    private final List<Id> recommendationIds;
    private final String deployJobId;
    private final Id agentId;
    private final String currentFormatted;
    private final String formattedUpdated;
    private final Boolean shouldRevalidate;
    private final Id approvedByUserId;

    public DeploySnapshotQueueable(
        List<Id> recommendationIds,
        String deployJobId,
        Id agentId,
        String currentFormatted,
        String formattedUpdated,
        Boolean shouldRevalidate,
        Id approvedByUserId
    ) {
        this.recommendationIds = recommendationIds;
        this.deployJobId = deployJobId;
        this.agentId = agentId;
        this.currentFormatted = currentFormatted;
        this.formattedUpdated = formattedUpdated;
        this.shouldRevalidate = shouldRevalidate;
        this.approvedByUserId = approvedByUserId;
    }

    public void execute(QueueableContext ctx) {
        // SYSTEM_MODE: runs from DeployCallback (automated context) which lacks FLS on these objects
        List<AFTC_Recommendation__c> recs = [
            SELECT Id, Agent__c, Finding__c, Finding__r.TestRun__c
            FROM AFTC_Recommendation__c
            WHERE Id IN :recommendationIds
            WITH SYSTEM_MODE
        ];

        AgentParserService.createScriptSnapshot(agentId, currentFormatted, 'Pre_Change');
        AgentParserService.createScriptSnapshot(agentId, formattedUpdated, 'Post_Change');

        Id testRunIdForIteration = null;
        Id autopilotRunId = null;
        for (AFTC_Recommendation__c r : recs) {
            if (r.Finding__r != null && r.Finding__r.TestRun__c != null) {
                List<AFTC_Test_Run__c> trs = [SELECT Id, AutopilotRun__c FROM AFTC_Test_Run__c WHERE Id = :r.Finding__r.TestRun__c WITH SYSTEM_MODE LIMIT 1];
                if (!trs.isEmpty() && trs[0].AutopilotRun__c != null) {
                    testRunIdForIteration = trs[0].Id;
                    autopilotRunId = trs[0].AutopilotRun__c;
                    break;
                }
            }
        }

        List<AFTC_Recommendation__c> toUpdate = new List<AFTC_Recommendation__c>();
        List<AFTC_Finding__c> findingsToFix = new List<AFTC_Finding__c>();
        Id firstChangeId = null;
        Id firstRecId = null;

        for (AFTC_Recommendation__c rec : recs) {
            rec.Status__c = 'Applied';
            rec.AppliedAt__c = Datetime.now();
            rec.ApprovedBy__c = approvedByUserId;
            if (autopilotRunId != null) {
                rec.AutopilotRun__c = autopilotRunId;
            }
            toUpdate.add(rec);

            if (rec.Finding__c != null) {
                findingsToFix.add(new AFTC_Finding__c(Id = rec.Finding__c, Status__c = 'Fixed'));
            }

            AFTC_Script_Change__c change = AgentScriptDeployService.createChangeRecordWithDeployId(rec, deployJobId, true);
            if (firstChangeId == null) {
                firstChangeId = change.Id;
                firstRecId = rec.Id;
            }
        }

        Database.update(toUpdate, AccessLevel.SYSTEM_MODE);

        if (testRunIdForIteration != null && firstRecId != null && firstChangeId != null) {
            AutopilotPersistenceService.linkIterationToRecommendation(testRunIdForIteration, firstRecId, firstChangeId, true);
        }
        if (!findingsToFix.isEmpty()) {
            Database.update(findingsToFix, AccessLevel.SYSTEM_MODE);
        }

        if (shouldRevalidate && firstChangeId != null) {
            RevalidationService.revalidate(firstChangeId);
        }

        AFTC_Progress__e evt = new AFTC_Progress__e();
        evt.RunId__c = String.valueOf(agentId);
        evt.EventType__c = 'DeployComplete';
        evt.Message__c = 'Script deployed successfully. ' + recs.size() + ' recommendation(s) applied.';
        EventBus.publish(evt);
    }
}
