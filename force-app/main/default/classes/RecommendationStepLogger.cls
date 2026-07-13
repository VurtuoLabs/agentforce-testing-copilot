/**
 * Logs recommendation pipeline steps to test team UI via platform events and autopilot log.
 * Use when sessionId is available (autopilot flow).
 *
 * Supports deferred logging: when startDeferredLogging() is active, log() buffers entries
 * instead of publishing. Call flushDeferredLogs() after all callouts complete to persist.
 * This avoids "Can't perform callout because of pending uncommitted changes" errors.
 */
public with sharing class RecommendationStepLogger {

    private static final String EVENT_TYPE = 'RecommendationStep';
    private static final String DELIM = '||';

    private static Boolean isDeferred = false;
    private static List<LogEntry> deferredLogs;

    private class LogEntry {
        Id sessionId;
        Id testRunId;
        String phase;
        String message;
    }

    /**
     * Start deferred logging. All subsequent log() calls will buffer instead of publishing.
     * Call flushDeferredLogs() after all callouts complete.
     */
    public static void startDeferredLogging() {
        isDeferred = true;
        deferredLogs = new List<LogEntry>();
    }

    /**
     * Flush all buffered log entries (publish events + append to autopilot log).
     * Call only after all callouts in the pipeline have completed.
     */
    public static void flushDeferredLogs() {
        if (!isDeferred || deferredLogs == null) {
            isDeferred = false;
            deferredLogs = null;
            return;
        }
        for (LogEntry e : deferredLogs) {
            persistLog(e.sessionId, e.testRunId, e.phase, e.message);
        }
        deferredLogs = null;
        isDeferred = false;
    }

    /**
     * Publishes a platform event for real-time UI update and appends to autopilot log when sessionId is set.
     * When deferred logging is active, buffers the entry instead of publishing.
     * @param sessionId Autopilot run id (optional - when null, only platform event is published)
     * @param testRunId Test run id for event RunId__c
     * @param phase Log phase label (e.g. "Summarizing test results")
     * @param message Log message (e.g. "Processing batch 1 of 5")
     */
    public static void log(Id sessionId, Id testRunId, String phase, String message) {
        if (testRunId == null) return;

        if (isDeferred && deferredLogs != null) {
            LogEntry e = new LogEntry();
            e.sessionId = sessionId;
            e.testRunId = testRunId;
            e.phase = phase;
            e.message = message;
            deferredLogs.add(e);
            return;
        }

        persistLog(sessionId, testRunId, phase, message);
    }

    private static void persistLog(Id sessionId, Id testRunId, String phase, String message) {
        String msg = String.isNotBlank(phase) && String.isNotBlank(message)
            ? phase + DELIM + message
            : (String.isNotBlank(message) ? message : (String.isNotBlank(phase) ? phase : ''));

        AFTC_Progress__e evt = new AFTC_Progress__e();
        evt.RunId__c = String.valueOf(testRunId);
        evt.EventType__c = EVENT_TYPE;
        evt.Message__c = msg;
        EventBus.publish(evt);

        if (sessionId != null) {
            AutopilotPersistenceService.appendLog(sessionId, phase, message);
        }
    }
}
