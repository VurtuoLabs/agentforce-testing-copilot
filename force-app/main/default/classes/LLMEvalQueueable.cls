public with sharing class LLMEvalQueueable implements Queueable, Database.AllowsCallouts {

    private final List<Id> testResultIds;
    private final Integer currentIndex;

    public LLMEvalQueueable(List<Id> testResultIds) {
        this(testResultIds, 0);
    }

    public LLMEvalQueueable(List<Id> testResultIds, Integer startIndex) {
        this.testResultIds = testResultIds;
        this.currentIndex = startIndex;
    }

    public void execute(QueueableContext ctx) {
        if (currentIndex >= testResultIds.size()) return;

        Id resultId = testResultIds[currentIndex];
        MultiLLMEvalService.evaluateResult(resultId);

        AFTC_Progress__e evt = new AFTC_Progress__e();
        evt.EventType__c = 'LLMEvaluation';
        evt.CompletedCases__c = currentIndex + 1;
        evt.Message__c = 'Evaluated ' + (currentIndex + 1) + '/' + testResultIds.size() + ' results';
        EventBus.publish(evt);

        if (currentIndex + 1 < testResultIds.size()) {
            System.enqueueJob(new LLMEvalQueueable(testResultIds, currentIndex + 1));
        }
    }
}
