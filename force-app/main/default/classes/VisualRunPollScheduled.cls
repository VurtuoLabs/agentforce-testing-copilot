/**
 * Schedulable that runs after POLL_INTERVAL_SECONDS; enqueues VisualRunPollQueueable.
 * Used to break queueable chain depth (Salesforce limits chained queueables to ~5).
 * Scheduling a one-time job runs in a fresh transaction, so the next poll is not chained.
 */
public with sharing class VisualRunPollScheduled implements Schedulable {

    private final Id testRunId;
    private final String externalRunId;
    private final Integer pollCount;

    public VisualRunPollScheduled(Id testRunId, String externalRunId, Integer pollCount) {
        this.testRunId = testRunId;
        this.externalRunId = externalRunId;
        this.pollCount = pollCount;
    }

    /**
     * Schedules a poll to run in POLL_INTERVAL_SECONDS.
     */
    public static void schedulePoll(Id testRunId, String externalRunId, Integer nextPollCount) {
        Integer delaySec = VisualRunPollQueueable.POLL_INTERVAL_SECONDS;
        Datetime runAt = Datetime.now().addSeconds(delaySec);
        String cronExp = '' + runAt.second() + ' ' + runAt.minute() + ' ' + runAt.hour() + ' ' + runAt.day() + ' ' + runAt.month() + ' ? ' + runAt.year();
        String jobName = 'VisualRunPoll_' + testRunId + '_' + nextPollCount + '_' + System.currentTimeMillis();
        System.schedule(jobName, cronExp, new VisualRunPollScheduled(testRunId, externalRunId, nextPollCount));
    }

    public void execute(SchedulableContext sc) {
        System.enqueueJob(new VisualRunPollQueueable(testRunId, externalRunId, pollCount));
    }
}
