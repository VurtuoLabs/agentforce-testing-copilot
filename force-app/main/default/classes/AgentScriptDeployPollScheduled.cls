/**
 * Schedulable that runs 1 minute after deploy start; enqueues a Queueable to poll.
 * Metadata API deploy is async; this schedules the poll when AiAuthoringBundle deploy completes.
 * When Phase 1 (BotVersion) succeeds, the Queueable starts Phase 2 (AiAuthoringBundle) and schedules a new poll.
 */
public with sharing class AgentScriptDeployPollScheduled implements Schedulable {

    public static final Integer MAX_DEFERRED_POLLS = 15;

    private final String asyncDeployId;
    private final List<Id> recommendationIds;
    private final Id agentId;
    private final String currentFormatted;
    private final String formattedUpdated;
    private final Boolean shouldRevalidate;
    private final Id approvedByUserId;
    private final Integer pollCount;
    private final Integer bundleIndex;
    private final String phase2BundleName;
    private final String phase2AgentScriptContent;
    private final String phase2AgentApiName;

    public AgentScriptDeployPollScheduled(
        String asyncDeployId,
        List<Id> recommendationIds,
        Id agentId,
        String currentFormatted,
        String formattedUpdated,
        Boolean shouldRevalidate,
        Id approvedByUserId,
        Integer pollCount,
        Integer bundleIndex,
        String phase2BundleName,
        String phase2AgentScriptContent,
        String phase2AgentApiName
    ) {
        this.asyncDeployId = asyncDeployId;
        this.recommendationIds = recommendationIds;
        this.agentId = agentId;
        this.currentFormatted = currentFormatted;
        this.formattedUpdated = formattedUpdated;
        this.shouldRevalidate = shouldRevalidate;
        this.approvedByUserId = approvedByUserId;
        this.pollCount = pollCount;
        this.bundleIndex = bundleIndex != null ? bundleIndex : 0;
        this.phase2BundleName = phase2BundleName;
        this.phase2AgentScriptContent = phase2AgentScriptContent;
        this.phase2AgentApiName = phase2AgentApiName;
    }

    /**
     * Schedules a poll job to run in 1 minute.
     * @param bundleIndex Which bundle was used (0=HelloWorld, 1=HelloWorld_v1) for UNKNOWN_EXCEPTION retry.
     * @param phase2BundleName When Phase 1 (BotVersion) deploy, bundle for Phase 2 (e.g. HelloWorld_v2).
     * @param phase2AgentScriptContent Script content for Phase 2 deploy.
     * @param phase2AgentApiName Agent API name for Phase 2 deploy.
     */
    public static void schedulePoll(
        String asyncDeployId,
        List<Id> recommendationIds,
        Id agentId,
        String currentFormatted,
        String formattedUpdated,
        Boolean shouldRevalidate,
        Id approvedByUserId,
        Integer pollCount,
        Integer bundleIndex,
        String phase2BundleName,
        String phase2AgentScriptContent,
        String phase2AgentApiName
    ) {
        if (String.isBlank(asyncDeployId) || recommendationIds == null || recommendationIds.isEmpty() || agentId == null || pollCount >= MAX_DEFERRED_POLLS) {
            return;
        }
        Integer idx = bundleIndex != null ? bundleIndex : 0;
        Datetime runAt = Datetime.now().addMinutes(1);
        String cronExp = runAt.second() + ' ' + runAt.minute() + ' ' + runAt.hour() + ' ' + runAt.day() + ' ' + runAt.month() + ' ? ' + runAt.year();
        String jobName = 'AFTC_DeployPoll_' + agentId + '_' + pollCount + '_' + System.currentTimeMillis();
        System.schedule(jobName, cronExp, new AgentScriptDeployPollScheduled(
            asyncDeployId, recommendationIds, agentId, currentFormatted, formattedUpdated, shouldRevalidate, approvedByUserId, pollCount, idx,
            phase2BundleName, phase2AgentScriptContent, phase2AgentApiName
        ));
    }

    public void execute(SchedulableContext sc) {
        System.enqueueJob(new AgentScriptDeployPollQueueable(
            asyncDeployId, recommendationIds, agentId, currentFormatted, formattedUpdated, shouldRevalidate, approvedByUserId, pollCount, bundleIndex,
            phase2BundleName, phase2AgentScriptContent, phase2AgentApiName
        ));
    }
}
