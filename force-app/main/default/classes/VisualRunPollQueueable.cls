public with sharing class VisualRunPollQueueable implements Queueable, Database.AllowsCallouts {

    private static final Integer MAX_POLLS = 30;
    public static final Integer POLL_INTERVAL_SECONDS = 10;

    private final Id testRunId;
    private final String externalRunId;
    private final Integer pollCount;

    public VisualRunPollQueueable(Id testRunId, String externalRunId) {
        this(testRunId, externalRunId, 0);
    }

    public VisualRunPollQueueable(Id testRunId, String externalRunId, Integer pollCount) {
        this.testRunId = testRunId;
        this.externalRunId = externalRunId;
        this.pollCount = pollCount;
    }

    public void execute(QueueableContext ctx) {
        try {
            // Skip if push already completed the run (idempotent)
            AFTC_Test_Run__c run = [SELECT Id, Status__c FROM AFTC_Test_Run__c WHERE Id = :testRunId WITH USER_MODE LIMIT 1];
            if (run.Status__c == 'Completed' || run.Status__c == 'Failed') {
                return;
            }

            Map<String, Object> response = VisualTestService.fetchVisualRunStatus(externalRunId);
            String status = (String) response.get('status');

            if (status == 'running') {
                if (pollCount >= MAX_POLLS) {
                    markFailed('Visual test timed out after ' + MAX_POLLS + ' poll attempts');
                    return;
                }
                waitAndRequeue();
                return;
            }

            if (status == 'failed') {
                String error = (String) response.get('error');
                List<Object> rawResults = (List<Object>) response.get('results');
                if (rawResults != null && !rawResults.isEmpty()) {
                    List<VisualTestService.VisualTestResult> results = VisualTestService.parseResults(rawResults);
                    VisualTestService.processVisualResults(String.valueOf(testRunId), results);
                } else {
                    markFailed('Visual test failed: ' + (error != null ? error : 'Unknown error'));
                }
                return;
            }

            // status == 'completed'
            List<Object> rawResults = (List<Object>) response.get('results');
            if (rawResults == null || rawResults.isEmpty()) {
                markFailed('Visual test completed but returned no results');
                return;
            }
            List<VisualTestService.VisualTestResult> results = VisualTestService.parseResults(rawResults);
            VisualTestService.processVisualResults(String.valueOf(testRunId), results);

        } catch (Exception ex) {
            markFailed('Poll error: ' + ex.getMessage());
        }
    }

    private void waitAndRequeue() {
        // Use Schedulable to break queueable chain (Salesforce limits chained queueables to ~5)
        VisualRunPollScheduled.schedulePoll(testRunId, externalRunId, pollCount + 1);
    }

    private void markFailed(String reason) {
        AFTC_Test_Run__c run = new AFTC_Test_Run__c(Id = testRunId);
        run.Status__c = 'Failed';
        run.CompletedAt__c = Datetime.now();
        Database.update(run, AccessLevel.USER_MODE);

        AFTC_Progress__e evt = new AFTC_Progress__e();
        evt.RunId__c = String.valueOf(testRunId);
        evt.EventType__c = 'TestRunComplete';
        evt.Message__c = reason;
        EventBus.publish(evt);
    }
}
