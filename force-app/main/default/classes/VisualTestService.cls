public with sharing class VisualTestService {

    private static final String NAMED_CREDENTIAL = 'callout:AFTC_Visual_Test_Service';

    public static String triggerVisualRun(Id testRunId, String channelUrl, List<AFTC_Test_Case__c> testCases) {
        return triggerVisualRun(testRunId, channelUrl, testCases, null, null, null);
    }

    public static String triggerVisualRun(Id testRunId, String channelUrl, List<AFTC_Test_Case__c> testCases,
            Integer batchIndex, Integer totalBatches, Id suiteId) {
        Map<String, Object> payload = buildPayload(testRunId, channelUrl, testCases, batchIndex, totalBatches, suiteId);

        HttpRequest req = new HttpRequest();
        req.setEndpoint(NAMED_CREDENTIAL + '/api/visual-run');
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/json');
        req.setTimeout(120000);
        req.setBody(JSON.serialize(payload));

        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() != 200 && res.getStatusCode() != 202) {
            throw new VisualTestException('Failed to trigger visual run: ' + res.getStatusCode() + ' ' + res.getBody());
        }

        Map<String, Object> responseBody = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
        String externalRunId = (String) responseBody.get('runId');

        String baseUrl = getVisualTestServiceBaseUrl();
        String resultsUrl = String.isNotBlank(baseUrl)
            ? baseUrl + '/api/visual-run/' + externalRunId + '/results'
            : null;

        if (String.isNotBlank(resultsUrl)) {
            Boolean isFirstBatch = batchIndex == null || batchIndex == 0;
            AFTC_Test_Run__c run = new AFTC_Test_Run__c(Id = testRunId);

            if (isFirstBatch) {
                run.VisualRunExternalId__c = externalRunId;
                run.VisualResultsUrl__c = resultsUrl;
                run.Status__c = 'Running';
            } else {
                List<AFTC_Test_Run__c> existing = [
                    SELECT VisualResultsUrl__c FROM AFTC_Test_Run__c
                    WHERE Id = :testRunId
                    WITH USER_MODE
                    LIMIT 1
                ];
                String existingUrls = existing.isEmpty() ? '' : (String.isNotBlank(existing[0].VisualResultsUrl__c) ? existing[0].VisualResultsUrl__c : '');
                run.VisualResultsUrl__c = String.isNotBlank(existingUrls)
                    ? existingUrls + '\n' + resultsUrl
                    : resultsUrl;
            }
            Database.update(run, AccessLevel.USER_MODE);
        }

        return externalRunId;
    }

    private static String getVisualTestServiceBaseUrl() {
        List<AFTC_Config__mdt> configs = [
            SELECT Value__c FROM AFTC_Config__mdt
            WHERE Category__c = 'VisualTestService' AND IsActive__c = true
            LIMIT 1
        ];
        return configs.isEmpty() || String.isBlank(configs[0].Value__c) ? null : configs[0].Value__c.trim();
    }

    private static Map<String, Object> buildPayload(Id testRunId, String channelUrl, List<AFTC_Test_Case__c> testCases,
            Integer batchIndex, Integer totalBatches, Id suiteId) {
        Map<String, Object> payload = new Map<String, Object>();
        payload.put('testRunId', String.valueOf(testRunId));
        payload.put('channelUrl', channelUrl);
        payload.put('callbackUrl', URL.getOrgDomainUrl().toExternalForm() + '/services/apexrest/aftc/visual-test/results');
        if (batchIndex != null) payload.put('batchIndex', batchIndex);
        if (totalBatches != null) payload.put('totalBatches', totalBatches);
        if (suiteId != null) payload.put('suiteId', String.valueOf(suiteId));

        List<Map<String, Object>> cases = new List<Map<String, Object>>();
        for (AFTC_Test_Case__c tc : testCases) {
            Map<String, Object> caseMap = new Map<String, Object>();
            caseMap.put('id', String.valueOf(tc.Id));
            caseMap.put('externalId', tc.ExternalId__c);
            caseMap.put('utterance', tc.InputUtterance__c);
            caseMap.put('expectedOutcome', tc.ExpectedOutcome__c);
            caseMap.put('expectedTopic', tc.ExpectedTopic__c);
            caseMap.put('expectedActions', tc.ExpectedActions__c);
            caseMap.put('category', tc.Category__c);
            caseMap.put('subcategory', tc.Subcategory__c);
            caseMap.put('severity', tc.Severity__c);
            caseMap.put('testMode', tc.TestMode__c);
            caseMap.put('isMultiTurn', tc.IsMultiTurn__c);
            caseMap.put('turnCount', tc.TurnCount__c);

            if (tc.IsMultiTurn__c == true) {
                List<Map<String, Object>> steps = new List<Map<String, Object>>();
                for (AFTC_Test_Step__c step : [
                    SELECT Id, TurnNumber__c, InputUtterance__c, ExpectedOutcome__c, ValidationRule__c
                    FROM AFTC_Test_Step__c
                    WHERE TestCase__c = :tc.Id
                    WITH USER_MODE
                    ORDER BY TurnNumber__c ASC
                ]) {
                    Map<String, Object> stepMap = new Map<String, Object>();
                    stepMap.put('id', String.valueOf(step.Id));
                    stepMap.put('turnNumber', step.TurnNumber__c);
                    stepMap.put('utterance', step.InputUtterance__c);
                    stepMap.put('expectedOutcome', step.ExpectedOutcome__c);
                    stepMap.put('validationRule', step.ValidationRule__c);
                    steps.add(stepMap);
                }
                caseMap.put('steps', steps);
            }

            cases.add(caseMap);
        }
        payload.put('testCases', cases);
        return payload;
    }

    public static void processVisualResults(String testRunIdStr, List<VisualTestResult> results) {
        processVisualResults(testRunIdStr, results, true);
    }

    public static void processVisualResults(String testRunIdStr, List<VisualTestResult> results, Boolean isLastBatch) {
        Id testRunId = Id.valueOf(testRunIdStr);
        List<AFTC_Test_Result__c> testResults = new List<AFTC_Test_Result__c>();
        Map<Integer, List<VisualTurnResult>> turnResultsByIndex = new Map<Integer, List<VisualTurnResult>>();

        for (Integer i = 0; i < results.size(); i++) {
            VisualTestResult vr = results[i];
            AFTC_Test_Result__c tr = new AFTC_Test_Result__c();
            tr.TestRun__c = testRunId;
            tr.TestCase__c = Id.valueOf(vr.testCaseId);
            tr.AgentResponse__c = truncate(vr.responseText, 131072);
            tr.Status__c = vr.passed ? 'Pass' : 'Fail';
            tr.FailureReason__c = truncate(vr.failureReason, 32768);
            tr.LatencyMs__c = vr.latencyMs;
            tr.VisualStatus__c = vr.visualStatus;
            tr.IsMultiTurn__c = vr.turnResults != null && !vr.turnResults.isEmpty();
            if (tr.IsMultiTurn__c) {
                tr.TurnsTotal__c = vr.turnResults.size();
                Integer turnsPassed = 0;
                for (VisualTurnResult vtr : vr.turnResults) {
                    if (vtr.passed) turnsPassed++;
                }
                tr.TurnsPassed__c = turnsPassed;
            }
            testResults.add(tr);

            if (vr.turnResults != null && !vr.turnResults.isEmpty()) {
                turnResultsByIndex.put(i, vr.turnResults);
            }
        }

        if (!testResults.isEmpty()) {
            Database.insert(testResults, AccessLevel.SYSTEM_MODE);
        }

        // Upload screenshots and link to results
        for (Integer i = 0; i < results.size(); i++) {
            VisualTestResult vr = results[i];
            if (String.isNotBlank(vr.screenshotBase64)) {
                Id contentDocId = uploadScreenshot(
                    'visual_test_' + testResults[i].Id + '.png',
                    vr.screenshotBase64,
                    testResults[i].Id
                );
                testResults[i].ScreenshotFileId__c = String.valueOf(contentDocId);
            }
        }

        if (!testResults.isEmpty()) {
            Database.update(testResults, AccessLevel.SYSTEM_MODE);
        }

        // Process turn results
        List<AFTC_Turn_Result__c> allTurnResults = new List<AFTC_Turn_Result__c>();
        for (Integer resultIdx : turnResultsByIndex.keySet()) {
            Id parentResultId = testResults[resultIdx].Id;
            for (VisualTurnResult vtr : turnResultsByIndex.get(resultIdx)) {
                AFTC_Turn_Result__c turnResult = new AFTC_Turn_Result__c();
                turnResult.TestResult__c = parentResultId;
                turnResult.TurnNumber__c = vtr.turnNumber;
                turnResult.InputSent__c = vtr.utterance;
                turnResult.AgentResponse__c = truncate(vtr.responseText, 131072);
                turnResult.Status__c = vtr.passed ? 'Pass' : 'Fail';
                turnResult.FailureReason__c = vtr.failureReason;
                turnResult.LatencyMs__c = vtr.latencyMs;
                allTurnResults.add(turnResult);
            }
        }
        if (!allTurnResults.isEmpty()) {
            Database.insert(allTurnResults, AccessLevel.SYSTEM_MODE);
        }

        // Upload turn screenshots
        Integer turnIdx = 0;
        for (Integer resultIdx : turnResultsByIndex.keySet()) {
            List<VisualTurnResult> vtrs = turnResultsByIndex.get(resultIdx);
            for (Integer j = 0; j < vtrs.size(); j++) {
                if (String.isNotBlank(vtrs[j].screenshotBase64) && turnIdx < allTurnResults.size()) {
                    Id contentDocId = uploadScreenshot(
                        'visual_turn_' + allTurnResults[turnIdx].Id + '.png',
                        vtrs[j].screenshotBase64,
                        allTurnResults[turnIdx].Id
                    );
                    allTurnResults[turnIdx].ScreenshotFileId__c = String.valueOf(contentDocId);
                }
                turnIdx++;
            }
        }
        if (!allTurnResults.isEmpty()) {
            Database.update(allTurnResults, AccessLevel.SYSTEM_MODE);
        }

        // Update test run: always accumulate counts from this batch
        Integer batchPassed = 0;
        Integer batchFailed = 0;
        for (AFTC_Test_Result__c tr : testResults) {
            if (tr.Status__c == 'Pass') batchPassed++;
            else batchFailed++;
        }
        List<AFTC_Test_Run__c> existing = [SELECT PassedCount__c, FailedCount__c, TotalCases__c FROM AFTC_Test_Run__c WHERE Id = :testRunId WITH SYSTEM_MODE LIMIT 1];
        Integer prevPassed = existing.isEmpty() ? 0 : (Integer)(existing[0].PassedCount__c != null ? existing[0].PassedCount__c : 0);
        Integer prevFailed = existing.isEmpty() ? 0 : (Integer)(existing[0].FailedCount__c != null ? existing[0].FailedCount__c : 0);
        Integer prevTotal = existing.isEmpty() ? 0 : (Integer)(existing[0].TotalCases__c != null ? existing[0].TotalCases__c : 0);
        Integer totalPassed = prevPassed + batchPassed;
        Integer totalFailed = prevFailed + batchFailed;
        Integer totalCases = prevTotal + testResults.size();

        AFTC_Test_Run__c run = new AFTC_Test_Run__c(Id = testRunId);
        run.PassedCount__c = totalPassed;
        run.FailedCount__c = totalFailed;
        run.TotalCases__c = totalCases;
        if (isLastBatch == true) {
            run.Status__c = 'Completed';
            run.CompletedAt__c = Datetime.now();
            Database.update(run, AccessLevel.SYSTEM_MODE);

            AFTC_Progress__e evt = new AFTC_Progress__e();
            evt.RunId__c = testRunIdStr;
            evt.EventType__c = 'TestRunComplete';
            evt.CompletedCases__c = totalCases;
            evt.PassedCases__c = totalPassed;
            evt.Message__c = 'Visual test run completed: ' + totalPassed + ' passed, ' + totalFailed + ' failed';
            EventBus.publish(evt);

            List<AFTC_Test_Result__c> allResults = [SELECT Id FROM AFTC_Test_Result__c WHERE TestRun__c = :testRunId WITH USER_MODE];
            List<Id> resultIds = new List<Id>();
            for (AFTC_Test_Result__c tr : allResults) {
                resultIds.add(tr.Id);
            }
            if (!resultIds.isEmpty()) {
                System.enqueueJob(new VisualTestLLMEvalQueueable(testRunId, resultIds));
            }
        } else {
            Database.update(run, AccessLevel.SYSTEM_MODE);
            AFTC_Progress__e evt = new AFTC_Progress__e();
            evt.RunId__c = testRunIdStr;
            evt.EventType__c = 'TestProgress';
            evt.CompletedCases__c = totalCases;
            evt.PassedCases__c = totalPassed;
            evt.Message__c = 'Visual batch: ' + totalCases + ' completed';
            EventBus.publish(evt);
        }
    }

    private static Id uploadScreenshot(String fileName, String base64Data, Id linkedEntityId) {
        ContentVersion cv = new ContentVersion();
        cv.Title = fileName;
        cv.PathOnClient = fileName;
        cv.VersionData = EncodingUtil.base64Decode(base64Data);
        cv.Origin = 'H';
        Database.insert(cv, AccessLevel.SYSTEM_MODE);

        Id contentDocId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id LIMIT 1].ContentDocumentId;

        ContentDocumentLink cdl = new ContentDocumentLink();
        cdl.ContentDocumentId = contentDocId;
        cdl.LinkedEntityId = linkedEntityId;
        cdl.ShareType = 'V';
        cdl.Visibility = 'AllUsers';
        Database.insert(cdl, AccessLevel.SYSTEM_MODE);

        return contentDocId;
    }

    private static String truncate(String value, Integer maxLength) {
        if (value == null) return null;
        return value.length() > maxLength ? value.substring(0, maxLength) : value;
    }

    public class VisualTestResult {
        public String testCaseId;
        public String responseText;
        public Boolean passed;
        public String failureReason;
        public Decimal latencyMs;
        public String screenshotBase64;
        public String visualStatus;
        public List<VisualTurnResult> turnResults;
    }

    public class VisualTurnResult {
        public Integer turnNumber;
        public String utterance;
        public String responseText;
        public Boolean passed;
        public String failureReason;
        public Decimal latencyMs;
        public String screenshotBase64;
    }

    public static Map<String, Object> fetchVisualRunStatus(String externalRunId) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(NAMED_CREDENTIAL + '/api/visual-run/' + externalRunId + '/results');
        req.setMethod('GET');
        req.setTimeout(30000);

        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() == 404) {
            throw new VisualTestException('Visual run not found: ' + externalRunId);
        }
        return (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
    }

    public static List<VisualTestResult> parseResults(List<Object> rawResults) {
        List<VisualTestResult> parsed = new List<VisualTestResult>();
        for (Object obj : rawResults) {
            Map<String, Object> m = (Map<String, Object>) obj;
            VisualTestResult vr = new VisualTestResult();
            vr.testCaseId = (String) m.get('testCaseId');
            vr.responseText = (String) m.get('responseText');
            vr.passed = (Boolean) m.get('passed');
            vr.failureReason = (String) m.get('failureReason');
            vr.latencyMs = m.get('latencyMs') != null ? (Decimal) m.get('latencyMs') : null;
            vr.screenshotBase64 = (String) m.get('screenshotBase64');
            vr.visualStatus = (String) m.get('visualStatus');
            if (m.get('turnResults') != null) {
                vr.turnResults = new List<VisualTurnResult>();
                for (Object trObj : (List<Object>) m.get('turnResults')) {
                    Map<String, Object> tm = (Map<String, Object>) trObj;
                    VisualTurnResult vtr = new VisualTurnResult();
                    vtr.turnNumber = tm.get('turnNumber') != null ? ((Decimal) tm.get('turnNumber')).intValue() : null;
                    vtr.utterance = (String) tm.get('utterance');
                    vtr.responseText = (String) tm.get('responseText');
                    vtr.passed = (Boolean) tm.get('passed');
                    vtr.failureReason = (String) tm.get('failureReason');
                    vtr.latencyMs = tm.get('latencyMs') != null ? (Decimal) tm.get('latencyMs') : null;
                    vtr.screenshotBase64 = (String) tm.get('screenshotBase64');
                    vr.turnResults.add(vtr);
                }
            }
            parsed.add(vr);
        }
        return parsed;
    }

    public class VisualTestException extends Exception {}
}
