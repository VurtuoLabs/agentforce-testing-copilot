/**
 * Queueable that polls Metadata API deploy status.
 * When deploy completes successfully, enqueues DeploySnapshotQueueable.
 * When Phase 1 (BotVersion) succeeds, starts Phase 2 (AiAuthoringBundle) and schedules poll for it.
 * On UNKNOWN_EXCEPTION, retries deploy with next bundle name (e.g. HelloWorld_v1).
 */
public with sharing class AgentScriptDeployPollQueueable implements Queueable, Database.AllowsCallouts {

    private static final String UNKNOWN_EXCEPTION = 'UNKNOWN_EXCEPTION';
    private static final String PUBLISHED_BUNDLE_ERROR = 'bundle version is published';
    private static final String ACTIVE_BOT_VERSION_ERROR = 'edit an active bot version';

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

    public AgentScriptDeployPollQueueable(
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

    public void execute(QueueableContext context) {
        AgentScriptMetadataDeployer.DeployPollResult pr = AgentScriptMetadataDeployer.pollDeployStatusOnce(asyncDeployId);

        if (!pr.done) {
            if (pollCount + 1 < AgentScriptDeployPollScheduled.MAX_DEFERRED_POLLS) {
                AgentScriptDeployPollScheduled.schedulePoll(
                    asyncDeployId, recommendationIds, agentId, currentFormatted, formattedUpdated,
                    shouldRevalidate, approvedByUserId, pollCount + 1, bundleIndex,
                    phase2BundleName, phase2AgentScriptContent, phase2AgentApiName
                );
            } else {
                System.debug(LoggingLevel.WARN, 'Metadata deploy timed out for ' + asyncDeployId + ' after max deferred polls');
            }
            return;
        }

        if (!pr.success) {
            Boolean isRetryable = pr.errorMessage != null &&
                (pr.errorMessage.contains(UNKNOWN_EXCEPTION)
                || pr.errorMessage.containsIgnoreCase(PUBLISHED_BUNDLE_ERROR)
                || pr.errorMessage.containsIgnoreCase(ACTIVE_BOT_VERSION_ERROR));
            if (isRetryable) {
                Integer nextIndex = bundleIndex + 1;
                System.debug(LoggingLevel.WARN, 'Metadata deploy retryable error for ' + asyncDeployId + ', retrying with bundle index ' + nextIndex + ': ' + pr.errorMessage);
                AgentScriptDeployService.retryDeployWithBundleIndex(
                    agentId, formattedUpdated, recommendationIds, currentFormatted, shouldRevalidate, approvedByUserId, nextIndex
                );
                return;
            }
            System.debug(LoggingLevel.ERROR, 'Metadata deploy failed for ' + asyncDeployId + ': ' + pr.errorMessage);
            for (Id recId : recommendationIds) {
                AgentScriptDeployService.handleDeployFailure(recId, asyncDeployId, pr.errorMessage);
            }
            return;
        }

        // Phase 1 (BotVersion) succeeded; start Phase 2 (AiAuthoringBundle) deploy
        if (String.isNotBlank(phase2BundleName) && String.isNotBlank(phase2AgentScriptContent) && String.isNotBlank(phase2AgentApiName)) {
            AgentScriptMetadataDeployer.DeployStartResult phase2Result = AgentScriptMetadataDeployer.deployAgentScript(
                phase2BundleName, phase2AgentScriptContent, phase2AgentApiName
            );
            if (phase2Result != null && String.isNotBlank(phase2Result.asyncDeployId)) {
                AgentScriptDeployPollScheduled.schedulePoll(
                    phase2Result.asyncDeployId, recommendationIds, agentId, currentFormatted, formattedUpdated,
                    shouldRevalidate, approvedByUserId, 0, bundleIndex,
                    null, null, null
                );
                return;
            }
            System.debug(LoggingLevel.ERROR, 'Phase 2 deploy failed to start for ' + phase2BundleName);
            for (Id recId : recommendationIds) {
                AgentScriptDeployService.handleDeployFailure(recId, asyncDeployId, 'Phase 2 (AiAuthoringBundle) deploy failed to start');
            }
            return;
        }

        System.enqueueJob(new DeploySnapshotQueueable(
            recommendationIds,
            asyncDeployId,
            agentId,
            currentFormatted,
            formattedUpdated,
            shouldRevalidate,
            approvedByUserId
        ));
    }

}
