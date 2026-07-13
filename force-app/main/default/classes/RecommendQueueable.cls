public with sharing class RecommendQueueable implements Queueable, Database.AllowsCallouts {

    private final Id testRunId;
    private final String additionalInstructions;
    private final String modelApiName;
    private final Integer maxRecommendations;
    private final Boolean forceRegenerate;

    public RecommendQueueable(Id testRunId) {
        this(testRunId, null, null, null, false);
    }

    public RecommendQueueable(Id testRunId, String additionalInstructions) {
        this(testRunId, additionalInstructions, null, null, false);
    }

    public RecommendQueueable(Id testRunId, String additionalInstructions, String modelApiName) {
        this(testRunId, additionalInstructions, modelApiName, null, false);
    }

    public RecommendQueueable(Id testRunId, String additionalInstructions, String modelApiName, Integer maxRecommendations) {
        this(testRunId, additionalInstructions, modelApiName, maxRecommendations, false);
    }

    public RecommendQueueable(Id testRunId, String additionalInstructions, String modelApiName, Integer maxRecommendations, Boolean forceRegenerate) {
        this.testRunId = testRunId;
        this.additionalInstructions = additionalInstructions;
        this.modelApiName = modelApiName;
        this.maxRecommendations = maxRecommendations;
        this.forceRegenerate = forceRegenerate == true;
    }

    public void execute(QueueableContext ctx) {
        List<AFTC_Recommendation__c> existingRecs = [
            SELECT Id, Status__c FROM AFTC_Recommendation__c
            WHERE Finding__r.TestRun__c = :testRunId
            WITH USER_MODE
        ];
        if (!existingRecs.isEmpty() && !forceRegenerate) {
            System.debug(LoggingLevel.INFO, 'RecommendQueueable: Skipping - ' + existingRecs.size() + ' recommendations already exist for testRun ' + testRunId);
            AFTC_Progress__e evt = new AFTC_Progress__e();
            evt.RunId__c = String.valueOf(testRunId);
            evt.EventType__c = 'RecommendationsReady';
            evt.CompletedCases__c = existingRecs.size();
            evt.Message__c = existingRecs.size() + ' script fix recommendations (existing)';
            EventBus.publish(evt);
            return;
        }
        if (forceRegenerate && !existingRecs.isEmpty()) {
            List<AFTC_Recommendation__c> toDelete = new List<AFTC_Recommendation__c>();
            for (AFTC_Recommendation__c r : existingRecs) {
                if (r.Status__c == 'Rejected') {
                    toDelete.add(r);
                }
            }
            if (!toDelete.isEmpty()) {
                Database.delete(toDelete, AccessLevel.USER_MODE);
            }
        }

        Id sessionId = null;
        List<AFTC_Test_Run__c> runs = [
            SELECT AutopilotRun__c FROM AFTC_Test_Run__c
            WHERE Id = :testRunId WITH USER_MODE LIMIT 1
        ];
        if (!runs.isEmpty() && runs[0].AutopilotRun__c != null) {
            sessionId = runs[0].AutopilotRun__c;
        }

        // Defer all logging until after callouts complete (avoids "pending uncommitted changes" error)
        RecommendationStepLogger.startDeferredLogging();
        if (sessionId != null) {
            RecommendationStepLogger.log(sessionId, testRunId, 'Generating recommendation',
                'Starting multi-step pipeline (summarize → recommend → validate)');
        }

        List<AFTC_Recommendation__c> recs =
            ScriptRecommendationService.generateRecommendations(testRunId, additionalInstructions, modelApiName, maxRecommendations);

        RecommendationStepLogger.flushDeferredLogs();

        AFTC_Progress__e evt = new AFTC_Progress__e();
        evt.RunId__c = String.valueOf(testRunId);
        evt.EventType__c = 'RecommendationsReady';
        evt.CompletedCases__c = recs.size();
        evt.Message__c = recs.size() + ' script fix recommendations generated';
        EventBus.publish(evt);
    }
}
