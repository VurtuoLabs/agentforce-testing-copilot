/**
 * Handler for AFTC_Progress__e platform events. Enqueues AutopilotContinuationQueueable
 * when events relate to an autopilot run, so the loop continues when the LWC is disconnected.
 */
public with sharing class AFTC_ProgressTriggerHandler {

    public static void handleAfterInsert(List<AFTC_Progress__e> events) {
        for (AFTC_Progress__e evt : events) {
            if (String.isBlank(evt.EventType__c)) continue;
            Integer completed = evt.CompletedCases__c != null ? evt.CompletedCases__c.intValue() : 0;
            if (evt.EventType__c == 'TestRunComplete' && String.isNotBlank(evt.RunId__c)) {
                enqueueIfAutopilotRun(evt.RunId__c, 'TestRunComplete', completed);
            } else if (evt.EventType__c == 'AnalysisComplete' && String.isNotBlank(evt.RunId__c)) {
                enqueueIfAutopilotRun(evt.RunId__c, 'AnalysisComplete', completed);
            } else if (evt.EventType__c == 'RecommendationsReady' && String.isNotBlank(evt.RunId__c)) {
                enqueueIfAutopilotRun(evt.RunId__c, 'RecommendationsReady', completed);
            } else if (evt.EventType__c == 'DeployComplete' && String.isNotBlank(evt.RunId__c)) {
                enqueueIfDeployForAutopilot(evt.RunId__c);
            }
        }
    }

    private static void enqueueIfAutopilotRun(String runIdStr, String eventType, Integer completedCases) {
        Id runId;
        try {
            runId = (Id) runIdStr;
        } catch (Exception e) {
            return;
        }
        List<AFTC_Test_Run__c> runs = [
            SELECT Id FROM AFTC_Test_Run__c
            WHERE Id = :runId AND AutopilotRun__c != null
            WITH USER_MODE LIMIT 1
        ];
        if (!runs.isEmpty()) {
            System.enqueueJob(new AutopilotContinuationQueueable(eventType, runIdStr, completedCases));
        }
    }

    private static void enqueueIfDeployForAutopilot(String agentIdStr) {
        Id agentId;
        try {
            agentId = (Id) agentIdStr;
        } catch (Exception e) {
            return;
        }
        List<AFTC_Autopilot_Run__c> sessions = [
            SELECT Id FROM AFTC_Autopilot_Run__c
            WHERE Agent__c = :agentId AND Status__c = 'Running'
            WITH USER_MODE LIMIT 1
        ];
        if (!sessions.isEmpty()) {
            System.enqueueJob(new AutopilotContinuationQueueable('DeployComplete', agentIdStr, 0));
        }
    }
}
