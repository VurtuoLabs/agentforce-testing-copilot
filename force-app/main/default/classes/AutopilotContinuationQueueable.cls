/**
 * Continues the autopilot loop when the LWC is disconnected (e.g. page refresh).
 * Handles TestRunComplete, AnalysisComplete, RecommendationsReady, DeployComplete.
 */
public with sharing class AutopilotContinuationQueueable implements Queueable, Database.AllowsCallouts {

    private static final Integer MAX_VALIDATION_RETRIES = 2;

    private final String eventType;
    private final String runIdPayload;
    private final Integer completedCases;

    public AutopilotContinuationQueueable(String eventType, String runIdPayload, Integer completedCases) {
        this.eventType = eventType;
        this.runIdPayload = runIdPayload;
        this.completedCases = completedCases != null ? completedCases : 0;
    }

    public void execute(QueueableContext ctx) {
        if (eventType == 'TestRunComplete') {
            handleTestRunComplete();
        } else if (eventType == 'AnalysisComplete') {
            handleAnalysisComplete();
        } else if (eventType == 'RecommendationsReady') {
            handleRecommendationsReady();
        } else if (eventType == 'DeployComplete') {
            handleDeployComplete();
        }
    }

    private void handleTestRunComplete() {
        Id testRunId = parseId(runIdPayload);
        if (testRunId == null) return;

        List<AFTC_Test_Run__c> runs = [
            SELECT Id, AutopilotRun__c, IterationNumber__c, PassRate__c, TotalCases__c, PassedCount__c
            FROM AFTC_Test_Run__c
            WHERE Id = :testRunId AND AutopilotRun__c != null
            WITH USER_MODE LIMIT 1
        ];
        if (runs.isEmpty()) return;

        AFTC_Test_Run__c run = runs[0];
        Id sessionId = run.AutopilotRun__c;
        Integer iterNum = run.IterationNumber__c != null ? run.IterationNumber__c.intValue() : 1;
        Decimal passRate = run.PassRate__c != null ? run.PassRate__c : 0;
        Integer total = run.TotalCases__c != null ? run.TotalCases__c.intValue() : 0;
        Integer passed = run.PassedCount__c != null ? run.PassedCount__c.intValue() : 0;
        Integer failed = total - passed;

        List<AFTC_Autopilot_Run__c> sessions = [
            SELECT Id, Status__c, MaxIterations__c, StopRequested__c, TestSuite__c, Agent__c,
                ExecutionMode__c, JudgeProvider__c, ApplyMode__c
            FROM AFTC_Autopilot_Run__c WHERE Id = :sessionId WITH USER_MODE LIMIT 1
        ];
        if (sessions.isEmpty()) return;
        AFTC_Autopilot_Run__c session = sessions[0];
        if (session.Status__c != 'Running') return;

        List<AFTC_Autopilot_Iteration__c> existingIters = [
            SELECT Id FROM AFTC_Autopilot_Iteration__c
            WHERE TestRun__c = :testRunId WITH USER_MODE LIMIT 1
        ];
        if (existingIters.isEmpty()) {
            AutopilotPersistenceService.createIteration(sessionId, iterNum, testRunId, passRate, total, passed, failed);
        }
        AutopilotPersistenceService.appendLog(sessionId, 'Test run completed', 'Pass rate: ' + passRate + '%');

        if (passRate >= 100) {
            AutopilotPersistenceService.completeSession(sessionId, 'Completed', passRate, iterNum, false, null);
            AutopilotPersistenceService.appendLog(sessionId, 'Success', '100% pass rate achieved');
            return;
        }
        if (session.StopRequested__c) {
            AutopilotPersistenceService.completeSession(sessionId, 'Stopped', passRate, iterNum, true, null);
            AutopilotPersistenceService.appendLog(sessionId, 'Stopped', 'User requested stop');
            return;
        }
        Integer maxIter = session.MaxIterations__c != null ? session.MaxIterations__c.intValue() : 10;
        if (iterNum >= maxIter) {
            AutopilotPersistenceService.completeSession(sessionId, 'Stopped', passRate, iterNum, false, null);
            AutopilotPersistenceService.appendLog(sessionId, 'Stopped', 'Max iterations reached');
            return;
        }

        if (isAnalysisQueueableAlreadyQueued()) {
            System.debug(LoggingLevel.INFO, 'AutopilotContinuationQueueable: Skipping - AnalysisQueueable already queued/running');
            return;
        }
        AutopilotPersistenceService.appendLog(sessionId, 'Analyzing', 'Triggering failure analysis');
        System.enqueueJob(new AnalysisQueueable(testRunId, session.JudgeProvider__c));
    }

    private void handleAnalysisComplete() {
        Id testRunId = parseId(runIdPayload);
        if (testRunId == null) return;

        List<AFTC_Test_Run__c> runs = [
            SELECT Id, AutopilotRun__c FROM AFTC_Test_Run__c
            WHERE Id = :testRunId AND AutopilotRun__c != null WITH USER_MODE LIMIT 1
        ];
        if (runs.isEmpty()) return;

        Id sessionId = runs[0].AutopilotRun__c;
        List<AFTC_Autopilot_Run__c> sessions = [
            SELECT Id, Status__c, FinalPassRate__c, TotalIterations__c, JudgeProvider__c
            FROM AFTC_Autopilot_Run__c WHERE Id = :sessionId WITH USER_MODE LIMIT 1
        ];
        if (sessions.isEmpty() || sessions[0].Status__c != 'Running') return;

        if (completedCases == 0) {
            List<AFTC_Autopilot_Iteration__c> lastIters = [
                SELECT PassRate__c, IterationNumber__c FROM AFTC_Autopilot_Iteration__c
                WHERE AutopilotRun__c = :sessionId WITH USER_MODE ORDER BY IterationNumber__c DESC LIMIT 1
            ];
            Decimal lastRate = lastIters.isEmpty() ? 0 : (lastIters[0].PassRate__c != null ? lastIters[0].PassRate__c : 0);
            Integer iters = lastIters.isEmpty() ? 1 : (lastIters[0].IterationNumber__c != null ? lastIters[0].IterationNumber__c.intValue() : 1);
            AutopilotPersistenceService.completeSession(sessionId, 'Stopped', lastRate, iters, false, null);
            AutopilotPersistenceService.appendLog(sessionId, 'Stopped', 'No failures found');
            return;
        }

        AutopilotPersistenceService.appendLog(sessionId, 'Generating recommendation', 'Triggering recommendation');
        System.enqueueJob(new RecommendQueueable(testRunId, null, sessions[0].JudgeProvider__c, 1));
    }

    private void handleRecommendationsReady() {
        Id testRunId = parseId(runIdPayload);
        if (testRunId == null) return;

        List<AFTC_Test_Run__c> runs = [
            SELECT Id, AutopilotRun__c FROM AFTC_Test_Run__c
            WHERE Id = :testRunId AND AutopilotRun__c != null WITH USER_MODE LIMIT 1
        ];
        if (runs.isEmpty()) return;

        Id sessionId = runs[0].AutopilotRun__c;
        List<AFTC_Autopilot_Run__c> sessions = [
            SELECT Id, Status__c, Agent__c, ApplyMode__c, TestSuite__c, ExecutionMode__c,
                JudgeProvider__c, MaxIterations__c, TotalIterations__c, FinalPassRate__c, StopRequested__c
            FROM AFTC_Autopilot_Run__c WHERE Id = :sessionId WITH USER_MODE LIMIT 1
        ];
        if (sessions.isEmpty() || sessions[0].Status__c != 'Running') return;

        if (completedCases == 0) {
            List<AFTC_Autopilot_Iteration__c> lastIters = [
                SELECT PassRate__c, IterationNumber__c FROM AFTC_Autopilot_Iteration__c
                WHERE AutopilotRun__c = :sessionId WITH USER_MODE ORDER BY IterationNumber__c DESC LIMIT 1
            ];
            Decimal lastRate = lastIters.isEmpty() ? 0 : (lastIters[0].PassRate__c != null ? lastIters[0].PassRate__c : 0);
            Integer iters = lastIters.isEmpty() ? 1 : (lastIters[0].IterationNumber__c != null ? lastIters[0].IterationNumber__c.intValue() : 1);
            AutopilotPersistenceService.completeSession(sessionId, 'Stopped', lastRate, iters, false, null);
            AutopilotPersistenceService.appendLog(sessionId, 'Stopped', 'No recommendations generated');
            return;
        }

        AFTC_Autopilot_Run__c session = sessions[0];
        Id agentId = session.Agent__c;
        String applyMode = String.isNotBlank(session.ApplyMode__c) ? session.ApplyMode__c : 'ReplaceSection';

        List<AFTC_Recommendation__c> recs = [
            SELECT Id FROM AFTC_Recommendation__c
            WHERE Agent__c = :agentId AND Status__c = 'Pending'
            WITH USER_MODE ORDER BY CreatedDate ASC LIMIT 1
        ];
        if (recs.isEmpty()) {
            AutopilotPersistenceService.appendLog(sessionId, 'Stopped', 'No pending recommendations found');
            return;
        }

        // ALL callouts must happen before any DML.
        // Flow: merge script → validate (compile) → publish (create version + deploy) → activate → DML
        try {
            AFTC_Agent__c agent = [SELECT ApiName__c FROM AFTC_Agent__c WHERE Id = :agentId WITH USER_MODE LIMIT 1];
            String mergedScript = AgentScriptDeployService.getMergedScript(recs[0].Id, applyMode);

            EinsteinAuthoringApiService svc = EinsteinAuthoringApiService.authenticateAsNamedUser();

            // Validate: compile the merged script
            EinsteinAuthoringApiService.CompileResult cr = svc.compileAgentScript(mergedScript);
            if (cr.status != 'success' || cr.compiledArtifact == null) {
                String compileErrors = cr.errors != null ? JSON.serialize(cr.errors) : cr.rawBody;

                // DML after all callouts — reject rec and reset finding to Open for retry
                AFTC_Recommendation__c rejectedRec = [
                    SELECT Id, Finding__c FROM AFTC_Recommendation__c WHERE Id = :recs[0].Id LIMIT 1
                ];
                rejectedRec.Status__c = 'Rejected';
                Database.update(rejectedRec, AccessLevel.USER_MODE);
                if (rejectedRec.Finding__c != null) {
                    Database.update(new AFTC_Finding__c(Id = rejectedRec.Finding__c, Status__c = 'Open'), AccessLevel.USER_MODE);
                }

                Integer totalRejections = [
                    SELECT COUNT() FROM AFTC_Recommendation__c
                    WHERE Agent__c = :agentId AND Status__c = 'Rejected'
                    AND Finding__r.TestRun__c = :testRunId WITH USER_MODE
                ];

                if (totalRejections <= MAX_VALIDATION_RETRIES) {
                    String retryContext = 'IMPORTANT: The previous recommendation produced invalid Agent Script '
                        + 'that failed compilation with these errors:\n' + compileErrors
                        + '\n\nGenerate a syntactically valid script that compiles without errors.';
                    AutopilotPersistenceService.appendLog(sessionId, 'Validation failed',
                        'Compile errors — retrying (' + totalRejections + '/' + MAX_VALIDATION_RETRIES + '): '
                        + compileErrors.left(500));
                    System.enqueueJob(new RecommendQueueable(testRunId, retryContext, session.JudgeProvider__c, 1, true));
                } else {
                    AutopilotPersistenceService.appendLog(sessionId, 'Validation failed',
                        'Max retries reached. Last errors: ' + compileErrors.left(500));
                    AutopilotPersistenceService.completeSession(sessionId, 'Error', 0, 0, false,
                        'Script validation failed after ' + MAX_VALIDATION_RETRIES + ' retries');
                }
                return;
            }

            // Publish: create version + deploy authoring bundle
            EinsteinAuthoringApiService.PublishResult pub = svc.publishAgentVersion(agent.ApiName__c, mergedScript);
            if (!pub.success) {
                AutopilotPersistenceService.appendLog(sessionId, 'Publish failed', pub.errorMessage);
                Database.update(new AFTC_Recommendation__c(Id = recs[0].Id, Status__c = 'Rejected'), AccessLevel.USER_MODE);
                return;
            }

            // Activate the new version
            BotVersion newVer = [SELECT Id FROM BotVersion WHERE Id = :pub.agentResult.botVersionId LIMIT 1];
            EinsteinAuthoringApiService.ActivationResult act = svc.activateVersion(newVer.Id);
            if (!act.success) {
                AutopilotPersistenceService.appendLog(sessionId, 'Activation failed', act.rawBody);
                return;
            }

            // All callouts done — now DML
            Database.update(new AFTC_Recommendation__c(Id = recs[0].Id, Status__c = 'Applied'), AccessLevel.USER_MODE);
            AutopilotPersistenceService.appendLog(sessionId, 'Published',
                'Version ' + pub.versionName + ' validated, published, and activated');

            // Kick off next test iteration directly
            if (!session.StopRequested__c) {
                List<AFTC_Autopilot_Iteration__c> iterList = [
                    SELECT IterationNumber__c FROM AFTC_Autopilot_Iteration__c
                    WHERE AutopilotRun__c = :sessionId WITH USER_MODE ORDER BY IterationNumber__c DESC LIMIT 1
                ];
                Integer nextIter = iterList.isEmpty() ? 2 : (iterList[0].IterationNumber__c != null ? iterList[0].IterationNumber__c.intValue() : 1) + 1;
                Id runId = AftcController.startAutoPilotTestRunWithSession(
                    session.TestSuite__c, session.Agent__c,
                    String.isNotBlank(session.ExecutionMode__c) ? session.ExecutionMode__c : 'Auto',
                    session.JudgeProvider__c, sessionId, nextIter
                );
                AutopilotPersistenceService.appendLog(sessionId, 'Next iteration', 'Started iteration ' + nextIter);
            }
        } catch (Exception e) {
            AutopilotPersistenceService.completeSession(sessionId, 'Error', 0, 0, false, e.getMessage());
            AutopilotPersistenceService.appendLog(sessionId, 'Error', e.getMessage());
        }
    }

    /**
     * Handles DeployComplete events from the legacy Metadata API deploy path
     * (used by the recommendation tab's Apply/Fix buttons, NOT by autopilot).
     */
    private void handleDeployComplete() {
        Id agentId = parseId(runIdPayload);
        if (agentId == null) return;

        List<AFTC_Autopilot_Run__c> sessions = [
            SELECT Id, Status__c, TestSuite__c, Agent__c, ExecutionMode__c, JudgeProvider__c,
                MaxIterations__c, TotalIterations__c, FinalPassRate__c, StopRequested__c
            FROM AFTC_Autopilot_Run__c
            WHERE Agent__c = :agentId AND Status__c = 'Running'
            WITH USER_MODE LIMIT 1
            FOR UPDATE
        ];
        if (sessions.isEmpty()) return;

        AFTC_Autopilot_Run__c session = sessions[0];
        if (session.StopRequested__c) {
            List<AFTC_Autopilot_Iteration__c> lastIters = [
                SELECT PassRate__c, IterationNumber__c FROM AFTC_Autopilot_Iteration__c
                WHERE AutopilotRun__c = :session.Id WITH USER_MODE ORDER BY IterationNumber__c DESC LIMIT 1
            ];
            Decimal lastRate = lastIters.isEmpty() ? 0 : (lastIters[0].PassRate__c != null ? lastIters[0].PassRate__c : 0);
            Integer iters = lastIters.isEmpty() ? 1 : (lastIters[0].IterationNumber__c != null ? lastIters[0].IterationNumber__c.intValue() : 1);
            AutopilotPersistenceService.completeSession(session.Id, 'Stopped', lastRate, iters, true, null);
            return;
        }

        List<AFTC_Autopilot_Iteration__c> iters = [
            SELECT IterationNumber__c FROM AFTC_Autopilot_Iteration__c
            WHERE AutopilotRun__c = :session.Id WITH USER_MODE ORDER BY IterationNumber__c DESC LIMIT 1
        ];
        Integer nextIter = iters.isEmpty() ? 2 : (iters[0].IterationNumber__c != null ? iters[0].IterationNumber__c.intValue() : 1) + 1;

        List<AFTC_Test_Run__c> existingNextRun = [
            SELECT Id FROM AFTC_Test_Run__c
            WHERE AutopilotRun__c = :session.Id AND IterationNumber__c = :nextIter
            WITH USER_MODE LIMIT 1
        ];
        if (!existingNextRun.isEmpty()) {
            return;
        }

        try {
            AgentVersionActivationService.activateLatestVersion(agentId);
            AutopilotPersistenceService.appendLog(session.Id, 'Activated', 'Agent version activated');

            Id runId = AftcController.startAutoPilotTestRunWithSession(
                session.TestSuite__c, session.Agent__c,
                String.isNotBlank(session.ExecutionMode__c) ? session.ExecutionMode__c : 'Auto',
                session.JudgeProvider__c,
                session.Id,
                nextIter
            );
            AutopilotPersistenceService.appendLog(session.Id, 'Next iteration', 'Started iteration ' + nextIter);
        } catch (Exception e) {
            AutopilotPersistenceService.completeSession(session.Id, 'Error', 0, 0, false, e.getMessage());
            AutopilotPersistenceService.appendLog(session.Id, 'Error', e.getMessage());
        }
    }

    private static Boolean isAnalysisQueueableAlreadyQueued() {
        List<AsyncApexJob> jobs = [
            SELECT Id FROM AsyncApexJob
            WHERE ApexClass.Name = 'AnalysisQueueable'
            AND Status IN ('Queued', 'Preparing', 'Processing')
            LIMIT 1
        ];
        return !jobs.isEmpty();
    }

    private static Id parseId(String s) {
        if (String.isBlank(s)) return null;
        try {
            return (Id) s;
        } catch (Exception e) {
            return null;
        }
    }
}
