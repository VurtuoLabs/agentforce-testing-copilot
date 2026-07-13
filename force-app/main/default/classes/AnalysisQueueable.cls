public with sharing class AnalysisQueueable implements Queueable, Database.AllowsCallouts {

    private final Id testRunId;
    private final String customPrompt;
    private final String findingType;
    private final String modelApiName;

    public AnalysisQueueable(Id testRunId) {
        this(testRunId, null, null, null);
    }

    public AnalysisQueueable(Id testRunId, String modelApiName) {
        this(testRunId, null, null, modelApiName);
    }

    public AnalysisQueueable(Id testRunId, String customPrompt, String findingType, String modelApiName) {
        this.testRunId = testRunId;
        this.customPrompt = customPrompt;
        this.findingType = findingType;
        this.modelApiName = modelApiName;
    }

    public void execute(QueueableContext ctx) {
        List<AFTC_Finding__c> existingFindings = [
            SELECT Id FROM AFTC_Finding__c WHERE TestRun__c = :testRunId WITH USER_MODE LIMIT 1
        ];
        if (!existingFindings.isEmpty()) {
            return;
        }
        List<AFTC_Finding__c> findings;
        if (String.isNotBlank(customPrompt) && String.isNotBlank(findingType)) {
            findings = FailureAnalysisService.analyzeSingleClusterWithCustomPrompt(testRunId, findingType, customPrompt, modelApiName);
        } else {
            findings = FailureAnalysisService.analyzeTestRun(testRunId, modelApiName);
        }

        AFTC_Progress__e evt = new AFTC_Progress__e();
        evt.RunId__c = String.valueOf(testRunId);
        evt.EventType__c = 'AnalysisComplete';
        evt.CompletedCases__c = findings.size();
        evt.Message__c = 'Analysis complete: ' + findings.size() + ' findings identified';
        EventBus.publish(evt);
    }
}
