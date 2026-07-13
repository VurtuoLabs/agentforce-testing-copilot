public with sharing class LLMJudgeQueueable implements Queueable, Database.AllowsCallouts {

    private final Id testRunId;
    private final List<String> analyzerModels;
    private final String judgeModel;

    public LLMJudgeQueueable(Id testRunId, List<String> analyzerModels, String judgeModel) {
        this.testRunId = testRunId;
        this.analyzerModels = analyzerModels != null ? analyzerModels : new List<String>();
        this.judgeModel = String.isNotBlank(judgeModel) ? judgeModel : 'sfdc_ai__DefaultGPT4Omni';
    }

    public void execute(QueueableContext ctx) {
        LLMJudgeService.JudgeResult result = LLMJudgeService.runAnalysis(
            testRunId, analyzerModels, judgeModel
        );

        AFTC_Progress__e evt = new AFTC_Progress__e();
        evt.RunId__c = String.valueOf(testRunId);
        evt.EventType__c = 'LLMJudgeComplete';
        evt.CompletedCases__c = result.findings != null ? result.findings.size() : 0;
        evt.Message__c = result.message != null ? result.message : 'LLM Judge analysis complete';
        EventBus.publish(evt);
    }
}
