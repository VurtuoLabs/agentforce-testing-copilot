@RestResource(urlMapping='/aftc/visual-test/results/*')
global with sharing class VisualTestResultsAPI {

    @HttpPost
    global static void receiveResults() {
        RestRequest req = RestContext.request;
        RestResponse res = RestContext.response;

        try {
            String body = req.requestBody.toString();
            Map<String, Object> payload = (Map<String, Object>) JSON.deserializeUntyped(body);

            String testRunId = (String) payload.get('testRunId');
            String status = (String) payload.get('status');

            if (String.isBlank(testRunId)) {
                res.statusCode = 400;
                res.responseBody = Blob.valueOf('{"error":"testRunId is required"}');
                return;
            }

            // Handle progress updates
            if ('progress'.equalsIgnoreCase(status)) {
                handleProgressUpdate(testRunId, payload);
                res.statusCode = 200;
                res.responseBody = Blob.valueOf('{"success":true,"type":"progress"}');
                return;
            }

            // Handle final results
            List<Object> rawResults = (List<Object>) payload.get('results');
            if (rawResults == null || rawResults.isEmpty()) {
                res.statusCode = 400;
                res.responseBody = Blob.valueOf('{"error":"results array is required"}');
                return;
            }

            // Idempotent: skip if already processed (SYSTEM_MODE for integration user context)
            List<AFTC_Test_Run__c> runs = [SELECT Id, Status__c FROM AFTC_Test_Run__c WHERE Id = :testRunId WITH SYSTEM_MODE LIMIT 1];
            if (!runs.isEmpty() && (runs[0].Status__c == 'Completed' || runs[0].Status__c == 'Failed')) {
                res.statusCode = 200;
                res.responseBody = Blob.valueOf('{"success":true,"processed":0,"alreadyCompleted":true}');
                return;
            }

            List<VisualTestService.VisualTestResult> results = new List<VisualTestService.VisualTestResult>();
            for (Object rawResult : rawResults) {
                Map<String, Object> rm = (Map<String, Object>) rawResult;
                VisualTestService.VisualTestResult vr = new VisualTestService.VisualTestResult();
                vr.testCaseId = (String) rm.get('testCaseId');
                vr.responseText = (String) rm.get('responseText');
                vr.passed = rm.get('passed') == true;
                vr.failureReason = (String) rm.get('failureReason');
                vr.latencyMs = rm.get('latencyMs') != null ? Decimal.valueOf(String.valueOf(rm.get('latencyMs'))) : null;
                vr.screenshotBase64 = (String) rm.get('screenshotBase64');
                vr.visualStatus = (String) rm.get('visualStatus');

                List<Object> rawTurns = (List<Object>) rm.get('turnResults');
                if (rawTurns != null && !rawTurns.isEmpty()) {
                    vr.turnResults = new List<VisualTestService.VisualTurnResult>();
                    for (Object rawTurn : rawTurns) {
                        Map<String, Object> tm = (Map<String, Object>) rawTurn;
                        VisualTestService.VisualTurnResult vtr = new VisualTestService.VisualTurnResult();
                        vtr.turnNumber = tm.get('turnNumber') != null ? Integer.valueOf(String.valueOf(tm.get('turnNumber'))) : 0;
                        vtr.utterance = (String) tm.get('utterance');
                        vtr.responseText = (String) tm.get('responseText');
                        vtr.passed = tm.get('passed') == true;
                        vtr.failureReason = (String) tm.get('failureReason');
                        vtr.latencyMs = tm.get('latencyMs') != null ? Decimal.valueOf(String.valueOf(tm.get('latencyMs'))) : null;
                        vtr.screenshotBase64 = (String) tm.get('screenshotBase64');
                        vr.turnResults.add(vtr);
                    }
                }

                results.add(vr);
            }

            Integer batchIndex = payload.get('batchIndex') != null ? Integer.valueOf(String.valueOf(payload.get('batchIndex'))) : null;
            Integer totalBatches = payload.get('totalBatches') != null ? Integer.valueOf(String.valueOf(payload.get('totalBatches'))) : null;
            Boolean isLastBatch = (batchIndex == null || totalBatches == null || batchIndex >= totalBatches - 1);

            VisualTestService.processVisualResults(testRunId, results, isLastBatch);

            res.statusCode = 200;
            res.responseBody = Blob.valueOf('{"success":true,"processed":' + results.size() + '}');
        } catch (Exception e) {
            res.statusCode = 500;
            res.responseBody = Blob.valueOf('{"error":"' + e.getMessage().replace('"', '\\"') + '"}');
        }
    }

    private static void handleProgressUpdate(String testRunId, Map<String, Object> payload) {
        Integer completedCases = payload.get('completedCases') != null
            ? Integer.valueOf(String.valueOf(payload.get('completedCases'))) : 0;
        Integer passedCases = payload.get('passedCases') != null
            ? Integer.valueOf(String.valueOf(payload.get('passedCases'))) : 0;
        String message = (String) payload.get('message');

        AFTC_Progress__e evt = new AFTC_Progress__e();
        evt.RunId__c = testRunId;
        evt.EventType__c = 'TestProgress';
        evt.CompletedCases__c = completedCases;
        evt.PassedCases__c = passedCases;
        evt.Message__c = String.isNotBlank(message) ? message : completedCases + ' cases completed';
        EventBus.publish(evt);
    }
}
