/**
 * Persists autopilot session data to AFTC_Autopilot_Run__c, AFTC_Autopilot_Iteration__c, and AFTC_Autopilot_Log__c.
 */
public with sharing class AutopilotPersistenceService {

    public static final String STATUS_RUNNING = 'Running';
    public static final String STATUS_COMPLETED = 'Completed';
    public static final String STATUS_STOPPED = 'Stopped';
    public static final String STATUS_ERROR = 'Error';

    /**
     * Creates a new autopilot session and returns its Id.
     */
    public static Id createSession(
        Id agentId,
        Id suiteId,
        String executionMode,
        String judgeProvider,
        String applyMode,
        Integer maxIterations
    ) {
        AFTC_Autopilot_Run__c session = new AFTC_Autopilot_Run__c();
        session.Agent__c = agentId;
        session.TestSuite__c = suiteId;
        session.ExecutionMode__c = String.isNotBlank(executionMode) ? executionMode : 'Auto';
        session.JudgeProvider__c = String.isNotBlank(judgeProvider) ? judgeProvider : null;
        session.ApplyMode__c = String.isNotBlank(applyMode) ? applyMode : 'ReplaceSection';
        session.MaxIterations__c = maxIterations != null ? maxIterations : 10;
        session.StartedAt__c = Datetime.now();
        session.Status__c = STATUS_RUNNING;
        session.StopRequested__c = false;
        Database.insert(session, AccessLevel.USER_MODE);
        return session.Id;
    }

    /**
     * Appends a log entry to the session.
     */
    public static void appendLog(Id sessionId, String phase, String message) {
        if (sessionId == null) return;
        Integer seq = getNextSequence(sessionId);
        AFTC_Autopilot_Log__c logEntry = new AFTC_Autopilot_Log__c();
        logEntry.AutopilotRun__c = sessionId;
        logEntry.Phase__c = String.isNotBlank(phase) ? phase.left(100) : null;
        logEntry.Message__c = String.isNotBlank(message) ? message : '';
        logEntry.Timestamp__c = Datetime.now();
        logEntry.Sequence__c = seq;
        Database.insert(logEntry, AccessLevel.USER_MODE);
    }

    private static Integer getNextSequence(Id sessionId) {
        List<AggregateResult> results = [
            SELECT MAX(Sequence__c) maxSeq FROM AFTC_Autopilot_Log__c
            WHERE AutopilotRun__c = :sessionId WITH USER_MODE
        ];
        Integer maxSeq = results.isEmpty() || results[0].get('maxSeq') == null
            ? 0 : ((Decimal) results[0].get('maxSeq')).intValue();
        return maxSeq + 1;
    }

    /**
     * Creates an iteration record when a test run completes.
     */
    public static Id createIteration(
        Id sessionId,
        Integer iterationNumber,
        Id testRunId,
        Decimal passRate,
        Integer total,
        Integer passed,
        Integer failed
    ) {
        if (sessionId == null) return null;
        AFTC_Autopilot_Iteration__c iter = new AFTC_Autopilot_Iteration__c();
        iter.AutopilotRun__c = sessionId;
        iter.IterationNumber__c = iterationNumber;
        iter.Phase__c = 'Tests';
        iter.PassRate__c = passRate != null ? passRate : 0;
        iter.Total__c = total != null ? total : 0;
        iter.Passed__c = passed != null ? passed : 0;
        iter.Failed__c = failed != null ? failed : 0;
        iter.Timestamp__c = Datetime.now();
        iter.TestRun__c = testRunId;
        Database.insert(iter, AccessLevel.USER_MODE);
        return iter.Id;
    }

    /**
     * Links the applied recommendation and script change to the iteration.
     * Called from DeploySnapshotQueueable (use systemMode=true for automated context).
     */
    public static void linkIterationToRecommendation(
        Id testRunId,
        Id recommendationId,
        Id scriptChangeId
    ) {
        linkIterationToRecommendation(testRunId, recommendationId, scriptChangeId, false);
    }

    public static void linkIterationToRecommendation(
        Id testRunId,
        Id recommendationId,
        Id scriptChangeId,
        Boolean systemMode
    ) {
        if (testRunId == null || recommendationId == null) return;
        List<AFTC_Autopilot_Iteration__c> iters = [
            SELECT Id FROM AFTC_Autopilot_Iteration__c
            WHERE TestRun__c = :testRunId
            WITH SYSTEM_MODE LIMIT 1
        ];
        if (iters.isEmpty()) return;
        AFTC_Autopilot_Iteration__c iter = iters[0];
        iter.Recommendation__c = recommendationId;
        iter.ScriptChange__c = scriptChangeId;
        Database.update(iter, systemMode ? AccessLevel.SYSTEM_MODE : AccessLevel.USER_MODE);
    }

    /**
     * Sets AutopilotRun__c on recommendations when applied during an autopilot session.
     * Called from DeploySnapshotQueueable.
     */
    public static void setAutopilotRunOnRecommendations(List<AFTC_Recommendation__c> recs, Id autopilotRunId) {
        if (recs == null || recs.isEmpty() || autopilotRunId == null) return;
        for (AFTC_Recommendation__c rec : recs) {
            rec.AutopilotRun__c = autopilotRunId;
        }
    }

    /**
     * Updates the session with final status, pass rate, and duration.
     */
    public static void completeSession(
        Id sessionId,
        String status,
        Decimal finalPassRate,
        Integer totalIterations,
        Boolean stopRequested,
        String errorMessage
    ) {
        if (sessionId == null) return;
        List<AFTC_Autopilot_Run__c> sessions = [
            SELECT Id, StartedAt__c FROM AFTC_Autopilot_Run__c
            WHERE Id = :sessionId WITH USER_MODE LIMIT 1
        ];
        if (sessions.isEmpty()) return;
        AFTC_Autopilot_Run__c session = sessions[0];
        session.Status__c = String.isNotBlank(status) ? status : STATUS_STOPPED;
        session.CompletedAt__c = Datetime.now();
        session.FinalPassRate__c = finalPassRate;
        session.TotalIterations__c = totalIterations;
        session.StopRequested__c = stopRequested != null && stopRequested;
        session.ErrorMessage__c = errorMessage;
        if (session.StartedAt__c != null) {
            session.DurationSeconds__c = (Integer) ((session.CompletedAt__c.getTime() - session.StartedAt__c.getTime()) / 1000);
        }
        Database.update(session, AccessLevel.USER_MODE);
    }

    /**
     * Marks session as stop requested.
     */
    public static void setStopRequested(Id sessionId) {
        if (sessionId == null) return;
        AFTC_Autopilot_Run__c session = new AFTC_Autopilot_Run__c(Id = sessionId, StopRequested__c = true);
        Database.update(session, AccessLevel.USER_MODE);
    }
}
