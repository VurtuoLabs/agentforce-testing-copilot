/**
 * Schedulable that runs 1 minute after retrieve start; enqueues a Queueable to poll.
 * Scheduled Apex cannot make callouts; the Queueable performs the actual Metadata API poll.
 */
public with sharing class MetadataScriptRetrievePollScheduled implements Schedulable {

    private static final Integer MAX_DEFERRED_POLLS = 10;

    private final String asyncId;
    private final Id agentId;
    private final String bundleName;
    private final Integer pollCount;

    public MetadataScriptRetrievePollScheduled(String asyncId, Id agentId, String bundleName, Integer pollCount) {
        this.asyncId = asyncId;
        this.agentId = agentId;
        this.bundleName = bundleName;
        this.pollCount = pollCount;
    }

    /**
     * Schedules a poll job to run in 1 minute.
     */
    public static void schedulePoll(String asyncId, Id agentId, String bundleName, Integer pollCount) {
        if (String.isBlank(asyncId) || agentId == null || pollCount >= MAX_DEFERRED_POLLS) {
            return;
        }
        Datetime runAt = Datetime.now().addMinutes(1);
        String cronExp = runAt.second() + ' ' + runAt.minute() + ' ' + runAt.hour() + ' ' + runAt.day() + ' ' + runAt.month() + ' ? ' + runAt.year();
        String jobName = 'AFTC_MetadataPoll_' + agentId + '_' + pollCount + '_' + System.currentTimeMillis();
        System.schedule(jobName, cronExp, new MetadataScriptRetrievePollScheduled(asyncId, agentId, bundleName, pollCount));
    }

    public void execute(SchedulableContext sc) {
        System.enqueueJob(new MetadataScriptRetrievePollQueueable(asyncId, agentId, bundleName, pollCount));
    }
}
