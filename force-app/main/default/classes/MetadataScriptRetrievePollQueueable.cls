/**
 * Queueable that polls Metadata API retrieve status.
 * Scheduled Apex cannot make callouts; this runs the actual poll when enqueued by MetadataScriptRetrievePollScheduled.
 */
public with sharing class MetadataScriptRetrievePollQueueable implements Queueable, Database.AllowsCallouts {

    private static final Integer MAX_DEFERRED_POLLS = 10;

    private final String asyncId;
    private final Id agentId;
    private final String bundleName;
    private final Integer pollCount;

    public MetadataScriptRetrievePollQueueable(String asyncId, Id agentId, String bundleName, Integer pollCount) {
        this.asyncId = asyncId;
        this.agentId = agentId;
        this.bundleName = bundleName;
        this.pollCount = pollCount;
    }

    public void execute(QueueableContext context) {
        MetadataScriptRetrieverService.PollResult pr = MetadataScriptRetrieverService.pollOnceAndExtract(asyncId);
        if (!pr.done) {
            if (pollCount + 1 < MAX_DEFERRED_POLLS) {
                MetadataScriptRetrievePollScheduled.schedulePoll(asyncId, agentId, bundleName, pollCount + 1);
            } else {
                System.debug(LoggingLevel.WARN, 'Metadata retrieve timed out for ' + bundleName + ' after ' + MAX_DEFERRED_POLLS + ' deferred polls');
            }
            return;
        }
        if (String.isNotBlank(pr.errorMessage)) {
            System.debug(LoggingLevel.WARN, 'Metadata retrieve failed for ' + bundleName + ': ' + pr.errorMessage);
            return;
        }
        if (String.isBlank(pr.script)) {
            return;
        }
        String scriptContent = AgentScriptFormatter.format(pr.script);
        MetadataScriptRetrieveQueueable.updateAgentWithScript(agentId, scriptContent);
        AgentParserService.createScriptSnapshot(agentId, scriptContent, 'Metadata_API_Sync');
    }
}
