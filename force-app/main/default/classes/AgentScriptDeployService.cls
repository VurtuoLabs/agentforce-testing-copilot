public with sharing class AgentScriptDeployService {

    public static final String APPLY_MODE_REPLACE_SECTION = 'ReplaceSection';
    public static final String APPLY_MODE_DEPLOY_FULL_SCRIPT = 'DeployFullScript';

    public static Id applyRecommendation(Id recommendationId) {
        return applyRecommendation(recommendationId, APPLY_MODE_REPLACE_SECTION);
    }

    public static Id applyRecommendation(Id recommendationId, String applyMode) {
        return applyRecommendation(recommendationId, applyMode, false, false);
    }

    public static Id applyRecommendation(Id recommendationId, String applyMode, Boolean shouldRevalidate) {
        return applyRecommendation(recommendationId, applyMode, shouldRevalidate, false);
    }

    public static Id applyRecommendation(Id recommendationId, String applyMode, Boolean shouldRevalidate, Boolean ensureCommit) {
        if (String.isBlank(applyMode)) {
            applyMode = APPLY_MODE_REPLACE_SECTION;
        }

        AFTC_Recommendation__c rec = [
            SELECT Id, Agent__c, CurrentScript__c, RecommendedScript__c, FullRecommendedScript__c, Finding__c, Status__c, LastModifiedDate
            FROM AFTC_Recommendation__c
            WHERE Id = :recommendationId
            FOR UPDATE
        ];
        if (rec.Status__c == 'Applied') {
            return rec.Id;
        }
        if (rec.Status__c == 'Applying') {
            if (!isApplyingStale(rec.Id, rec.LastModifiedDate)) {
                return rec.Id;
            }
            // Do not DML here - callout must happen before any DML in this transaction
        }

        String currentScript = getLatestScript(rec.Agent__c);

        if (String.isBlank(currentScript)) {
            throw new AftcDeployException('No script snapshot found for this agent. Run a test or import the agent script first.');
        }

        String formattedUpdated;

        String currentFormatted = AgentScriptFormatter.format(normalizeHtmlEntities(currentScript));

        if (APPLY_MODE_DEPLOY_FULL_SCRIPT.equals(applyMode)) {
            if (String.isBlank(rec.FullRecommendedScript__c)) {
                throw new AftcDeployException(
                    'Deploy Full Script mode requires a full recommended script. ' +
                    'Regenerate recommendations to get the full script, or use Replace Section mode.'
                );
            }
            formattedUpdated = AgentScriptFormatter.format(normalizeHtmlEntities(rec.FullRecommendedScript__c));
        } else {
            if (String.isBlank(rec.CurrentScript__c) || String.isBlank(rec.RecommendedScript__c)) {
                throw new AftcDeployException('Recommendation has empty script content');
            }

            currentScript = normalizeHtmlEntities(currentScript);
            rec.CurrentScript__c = normalizeHtmlEntities(rec.CurrentScript__c);
            rec.RecommendedScript__c = normalizeHtmlEntities(rec.RecommendedScript__c);

            String currentSectionFormatted = AgentScriptFormatter.format(rec.CurrentScript__c);
            String recommendedFormatted = AgentScriptFormatter.format(rec.RecommendedScript__c);

            String updatedScript = tryReplace(currentFormatted, currentScript, currentSectionFormatted, rec.CurrentScript__c, rec.RecommendedScript__c, recommendedFormatted);

            if (updatedScript == null && rec.Finding__c != null) {
                String findingSection = getFindingScriptSection(rec.Finding__c);
                if (String.isNotBlank(findingSection) && findingSection.length() >= 20) {
                    findingSection = normalizeHtmlEntities(findingSection);
                    String findingFormatted = AgentScriptFormatter.format(findingSection);
                    updatedScript = tryReplace(currentFormatted, currentScript, findingFormatted, findingSection, rec.RecommendedScript__c, recommendedFormatted);
                }
            }

            if (updatedScript == null) {
                logReplaceFailureDiagnostics(currentFormatted, currentSectionFormatted, rec.CurrentScript__c);
                throw new AftcDeployException(
                    'Current script section not found - script may have changed since recommendation was generated. ' +
                    'Try Deploy Full Script mode instead, or ensure the recommendation\'s current section exactly matches the agent script.'
                );
            }

            formattedUpdated = AgentScriptFormatter.format(updatedScript);
        }

        // Deploy via Metadata API (AiAuthoringBundle). AgentScriptDeployPollScheduled polls for completion
        // and enqueues DeploySnapshotQueueable when deploy succeeds.
        // IMPORTANT: Callout must happen before any DML - Salesforce does not allow callouts after uncommitted DML.
        deployUpdatedScript(rec.Agent__c, formattedUpdated, new List<Id>{ rec.Id }, currentFormatted, formattedUpdated, shouldRevalidate, UserInfo.getUserId(), ensureCommit);

        // Update only Status__c to avoid FLS errors on other fields (CurrentScript__c, RecommendedScript__c, etc.)
        Database.update(new AFTC_Recommendation__c(Id = rec.Id, Status__c = 'Applying'), AccessLevel.USER_MODE);
        return rec.Id;
    }

    /**
     * Applies multiple recommendations in one deploy by merging all replacements into the current script.
     * All recommendations must be for the same agent. Only Replace Section mode is supported for bulk.
     */
    public static List<Id> applyRecommendations(List<Id> recommendationIds, String applyMode, Boolean shouldRevalidate) {
        if (recommendationIds == null || recommendationIds.isEmpty()) {
            throw new AftcDeployException('No recommendations selected');
        }
        if (String.isBlank(applyMode)) {
            applyMode = APPLY_MODE_REPLACE_SECTION;
        }

        List<AFTC_Recommendation__c> recs = [
            SELECT Id, Agent__c, CurrentScript__c, RecommendedScript__c, FullRecommendedScript__c, Finding__c
            FROM AFTC_Recommendation__c
            WHERE Id IN :recommendationIds WITH USER_MODE
            ORDER BY CreatedDate ASC
        ];
        if (recs.isEmpty()) {
            throw new AftcDeployException('No valid recommendations found');
        }
        Id agentId = recs[0].Agent__c;
        for (AFTC_Recommendation__c r : recs) {
            if (r.Agent__c != agentId) {
                throw new AftcDeployException('Bulk apply requires all recommendations to be for the same agent.');
            }
        }

        if (APPLY_MODE_DEPLOY_FULL_SCRIPT.equals(applyMode)) {
            if (recs.size() > 1) {
                throw new AftcDeployException('Deploy Full Script with multiple recommendations is not supported. Use Replace Section for bulk, or apply one at a time with Deploy Full Script.');
            }
            AFTC_Recommendation__c rec = recs[0];
            if (String.isBlank(rec.FullRecommendedScript__c)) {
                throw new AftcDeployException(
                    'Deploy Full Script mode requires a full recommended script. ' +
                    'Regenerate recommendations to get the full script, or use Replace Section mode.'
                );
            }
            String currentScript = getLatestScript(agentId);
            if (String.isBlank(currentScript)) {
                throw new AftcDeployException('No script snapshot found for this agent. Run a test or import the agent script first.');
            }
            String currentFormatted = AgentScriptFormatter.format(normalizeHtmlEntities(currentScript));
            String formattedUpdated = AgentScriptFormatter.format(normalizeHtmlEntities(rec.FullRecommendedScript__c));
            deployUpdatedScript(agentId, formattedUpdated, new List<Id>{ rec.Id }, currentFormatted, formattedUpdated, shouldRevalidate, UserInfo.getUserId());
            return new List<Id>{ rec.Id };
        }

        String currentScript = getLatestScript(agentId);
        if (String.isBlank(currentScript)) {
            throw new AftcDeployException('No script snapshot found for this agent. Run a test or import the agent script first.');
        }

        String currentFormatted = AgentScriptFormatter.format(normalizeHtmlEntities(currentScript));
        String workingScript = currentScript;
        String workingFormatted = currentFormatted;

        for (AFTC_Recommendation__c rec : recs) {
            if (String.isBlank(rec.CurrentScript__c) || String.isBlank(rec.RecommendedScript__c)) {
                continue;
            }
            rec.CurrentScript__c = normalizeHtmlEntities(rec.CurrentScript__c);
            rec.RecommendedScript__c = normalizeHtmlEntities(rec.RecommendedScript__c);
            String currentSectionFormatted = AgentScriptFormatter.format(rec.CurrentScript__c);
            String recommendedFormatted = AgentScriptFormatter.format(rec.RecommendedScript__c);

            String updatedScript = tryReplace(workingFormatted, workingScript, currentSectionFormatted, rec.CurrentScript__c, rec.RecommendedScript__c, recommendedFormatted);
            if (updatedScript == null && rec.Finding__c != null) {
                String findingSection = getFindingScriptSection(rec.Finding__c);
                if (String.isNotBlank(findingSection) && findingSection.length() >= 20) {
                    findingSection = normalizeHtmlEntities(findingSection);
                    String findingFormatted = AgentScriptFormatter.format(findingSection);
                    updatedScript = tryReplace(workingFormatted, workingScript, findingFormatted, findingSection, rec.RecommendedScript__c, recommendedFormatted);
                }
            }
            if (updatedScript != null) {
                workingScript = updatedScript;
                workingFormatted = AgentScriptFormatter.format(workingScript);
            }
        }

        String formattedUpdated = AgentScriptFormatter.format(workingScript);
        List<Id> recIds = new List<Id>();
        for (AFTC_Recommendation__c r : recs) {
            recIds.add(r.Id);
        }
        deployUpdatedScript(agentId, formattedUpdated, recIds, currentFormatted, formattedUpdated, shouldRevalidate, UserInfo.getUserId());
        return recIds;
    }

    public static Id deployUpdatedScript(
        Id agentId,
        String updatedScript,
        Id recommendationId,
        String currentFormatted,
        String formattedUpdated,
        Boolean shouldRevalidate,
        Id approvedByUserId
    ) {
        return deployUpdatedScript(agentId, updatedScript, new List<Id>{ recommendationId }, currentFormatted, formattedUpdated, shouldRevalidate, approvedByUserId, false);
    }

    public static Id deployUpdatedScript(
        Id agentId,
        String updatedScript,
        List<Id> recommendationIds,
        String currentFormatted,
        String formattedUpdated,
        Boolean shouldRevalidate,
        Id approvedByUserId
    ) {
        return deployUpdatedScript(agentId, updatedScript, recommendationIds, currentFormatted, formattedUpdated, shouldRevalidate, approvedByUserId, false);
    }

    public static Id deployUpdatedScript(
        Id agentId,
        String updatedScript,
        List<Id> recommendationIds,
        String currentFormatted,
        String formattedUpdated,
        Boolean shouldRevalidate,
        Id approvedByUserId,
        Boolean ensureCommit
    ) {
        AFTC_Agent__c agent = [
            SELECT ApiName__c FROM AFTC_Agent__c
            WHERE Id = :agentId WITH USER_MODE LIMIT 1
        ];

        if (Test.isRunningTest()) {
            return null;
        }

        return deployWithBundleIndex(agentId, agent.ApiName__c, updatedScript, recommendationIds, currentFormatted, formattedUpdated, shouldRevalidate, approvedByUserId, 0, ensureCommit);
    }

    /**
     * Retries deploy with the next bundle name (e.g. HelloWorld_v1) when UNKNOWN_EXCEPTION occurs.
     * Called from AgentScriptDeployPollQueueable when deploy fails with UNKNOWN_EXCEPTION.
     */
    public static void retryDeployWithBundleIndex(
        Id agentId,
        String formattedUpdated,
        List<Id> recommendationIds,
        String currentFormatted,
        Boolean shouldRevalidate,
        Id approvedByUserId,
        Integer nextBundleIndex
    ) {
        try {
            AFTC_Agent__c agent = [
                SELECT ApiName__c FROM AFTC_Agent__c
                WHERE Id = :agentId WITH USER_MODE LIMIT 1
            ];
            deployWithBundleIndex(agentId, agent.ApiName__c, formattedUpdated, recommendationIds, currentFormatted, formattedUpdated, shouldRevalidate, approvedByUserId, nextBundleIndex);
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Retry deploy failed: ' + e.getMessage());
            for (Id recId : recommendationIds) {
                handleDeployFailure(recId, '', 'Retry deploy failed: ' + e.getMessage());
            }
        }
    }

    private static Id deployWithBundleIndex(
        Id agentId,
        String agentApiName,
        String updatedScript,
        List<Id> recommendationIds,
        String currentFormatted,
        String formattedUpdated,
        Boolean shouldRevalidate,
        Id approvedByUserId,
        Integer bundleIndex
    ) {
        return deployWithBundleIndex(agentId, agentApiName, updatedScript, recommendationIds, currentFormatted, formattedUpdated, shouldRevalidate, approvedByUserId, bundleIndex, false);
    }

    private static Id deployWithBundleIndex(
        Id agentId,
        String agentApiName,
        String updatedScript,
        List<Id> recommendationIds,
        String currentFormatted,
        String formattedUpdated,
        Boolean shouldRevalidate,
        Id approvedByUserId,
        Integer bundleIndex,
        Boolean ensureCommit
    ) {
        String bundleName = MetadataScriptRetrieverService.getTargetBundleNameForDeploy(agentApiName, bundleIndex);
        if (String.isBlank(bundleName)) {
            if (bundleIndex > 0) {
                for (Id recId : recommendationIds) {
                    handleDeployFailure(recId, '', 'Deploy failed for all bundle names. Try HelloWorld or HelloWorld_v1.');
                }
                return null;
            }
            throw new AftcDeployException('Could not resolve target bundle for agent ' + agentApiName + '. Ensure the Bot and BotVersion exist.');
        }

        AgentScriptMetadataDeployer.DeployStartResult deployResult = AgentScriptMetadataDeployer.deployAgentScript(bundleName, updatedScript, agentApiName, ensureCommit);
        if (deployResult == null || String.isBlank(deployResult.asyncDeployId)) {
            throw new AftcDeployException('Metadata API deploy failed to start for ' + bundleName);
        }

        AgentScriptDeployPollScheduled.schedulePoll(
            deployResult.asyncDeployId, recommendationIds, agentId, currentFormatted, formattedUpdated,
            shouldRevalidate, approvedByUserId, 0, bundleIndex,
            deployResult.isPhase1BotVersionOnly ? deployResult.phase2BundleName : null,
            deployResult.isPhase1BotVersionOnly ? deployResult.phase2AgentScriptContent : null,
            deployResult.isPhase1BotVersionOnly ? deployResult.phase2AgentApiName : null
        );

        try {
            return Id.valueOf(deployResult.asyncDeployId);
        } catch (Exception e) {
            return null;
        }
    }

    /**
     * Public for DeploySnapshotQueueable. Performs non-setup DML only.
     * @param useSystemMode when true, bypasses FLS (for callback/automated context)
     */
    public static AFTC_Script_Change__c createChangeRecord(
        AFTC_Recommendation__c rec, Id deployJobId
    ) {
        return createChangeRecordWithDeployId(rec, String.valueOf(deployJobId), false);
    }

    public static AFTC_Script_Change__c createChangeRecord(
        AFTC_Recommendation__c rec, Id deployJobId, Boolean useSystemMode
    ) {
        return createChangeRecordWithDeployId(rec, String.valueOf(deployJobId), useSystemMode);
    }

    public static AFTC_Script_Change__c createChangeRecordWithDeployId(
        AFTC_Recommendation__c rec, String deployJobId, Boolean useSystemMode
    ) {
        AccessLevel access = useSystemMode ? AccessLevel.SYSTEM_MODE : AccessLevel.USER_MODE;
        List<AFTC_Script_Snapshot__c> snapshots = useSystemMode
            ? [SELECT Id, SnapshotType__c FROM AFTC_Script_Snapshot__c WHERE Agent__c = :rec.Agent__c WITH SYSTEM_MODE ORDER BY CreatedDate DESC LIMIT 2]
            : [SELECT Id, SnapshotType__c FROM AFTC_Script_Snapshot__c WHERE Agent__c = :rec.Agent__c WITH USER_MODE ORDER BY CreatedDate DESC LIMIT 2];

        AFTC_Script_Change__c change = new AFTC_Script_Change__c();
        change.Recommendation__c = rec.Id;
        change.Agent__c = rec.Agent__c;
        change.DeploymentId__c = deployJobId;
        change.DeployStatus__c = 'Deploying';

        if (snapshots.size() >= 2) {
            for (AFTC_Script_Snapshot__c s : snapshots) {
                if (s.SnapshotType__c == 'Post_Change') {
                    change.AfterSnapshot__c = s.Id;
                } else if (s.SnapshotType__c == 'Pre_Change') {
                    change.BeforeSnapshot__c = s.Id;
                }
            }
        }

        Database.insert(change, access);
        return change;
    }

    /**
     * Called when Metadata API deploy fails. Creates a change record with status Failed for audit trail.
     */
    public static void handleDeployFailure(Id recommendationId, String deployJobId, String errorMessage) {
        try {
            AFTC_Recommendation__c rec = [
                SELECT Id, Agent__c, Status__c FROM AFTC_Recommendation__c
                WHERE Id = :recommendationId WITH SYSTEM_MODE LIMIT 1
            ];
            if (rec.Status__c == 'Applying') {
                rec.Status__c = 'Pending';
                Database.update(rec, AccessLevel.SYSTEM_MODE);
            }
            AFTC_Script_Change__c change = new AFTC_Script_Change__c();
            change.Recommendation__c = rec.Id;
            change.Agent__c = rec.Agent__c;
            change.DeploymentId__c = deployJobId;
            change.DeployStatus__c = 'Failed';
            if (String.isNotBlank(errorMessage)) {
                change.DeployErrorMessage__c = errorMessage.left(32768);
            }
            Database.insert(change, AccessLevel.SYSTEM_MODE);
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'handleDeployFailure: ' + e.getMessage());
        }
    }

    private static Boolean isApplyingStale(Id recommendationId, Datetime lastModified) {
        List<AFTC_Script_Change__c> failed = [
            SELECT Id FROM AFTC_Script_Change__c
            WHERE Recommendation__c = :recommendationId AND DeployStatus__c = 'Failed'
            WITH USER_MODE LIMIT 1
        ];
        if (!failed.isEmpty()) {
            return true;
        }
        if (lastModified != null && lastModified.addMinutes(10) < Datetime.now()) {
            return true;
        }
        return false;
    }

    /**
     * Decodes common HTML entities so snapshot (e.g. &#124;) and LLM output (|) match.
     * Agent scripts use | for YAML; snapshots may store &#124; when passed through HTML context.
     */
    private static String normalizeHtmlEntities(String s) {
        if (String.isBlank(s)) return s;
        return s.replace('&#124;', '|')
                .replace('&amp;', '&')
                .replace('&lt;', '<')
                .replace('&gt;', '>')
                .replace('&quot;', '"');
    }

    private static String getLatestScript(Id agentId) {
        List<AFTC_Script_Snapshot__c> snapshots = [
            SELECT ScriptContent__c FROM AFTC_Script_Snapshot__c
            WHERE Agent__c = :agentId WITH USER_MODE
            ORDER BY CreatedDate DESC LIMIT 1
        ];
        return snapshots.isEmpty() ? '' : snapshots[0].ScriptContent__c;
    }

    /**
     * Tries formatted replace first, then raw replace. Returns updated script or null if both fail.
     */
    private static String tryReplace(
        String currentFormatted, String currentScript,
        String currentSectionFormatted, String currentSectionRaw,
        String recommendedRaw, String recommendedFormatted
    ) {
        String updated = currentFormatted.replace(currentSectionFormatted, recommendedFormatted);
        if (!updated.equals(currentFormatted)) {
            return updated;
        }
        String rawUpdated = currentScript.replace(currentSectionRaw, recommendedRaw);
        if (!rawUpdated.equals(currentScript)) {
            return AgentScriptFormatter.format(rawUpdated);
        }
        return null;
    }

    /**
     * Logs diagnostic info when replace fails to help debug string mismatches.
     * Check debug log for: contains check, lengths, and snippet comparison.
     */
    private static void logReplaceFailureDiagnostics(
        String fullFormatted, String sectionFormatted, String sectionRaw
    ) {
        if (sectionFormatted == null) sectionFormatted = '';
        Boolean contained = String.isNotBlank(sectionFormatted) && fullFormatted != null && fullFormatted.contains(sectionFormatted);
        System.debug(LoggingLevel.WARN, 'AFTC Deploy replace failed. fullFormatted.length=' +
            (fullFormatted != null ? fullFormatted.length() : 0) +
            ', sectionFormatted.length=' + sectionFormatted.length() +
            ', sectionRaw.length=' + (sectionRaw != null ? sectionRaw.length() : 0) +
            ', sectionFormatted contained in fullFormatted=' + contained);
        Integer snippetLen = Math.min(120, sectionFormatted.length());
        if (snippetLen > 0) {
            System.debug(LoggingLevel.WARN, 'sectionFormatted first ' + snippetLen + ' chars: [' + sectionFormatted.substring(0, snippetLen) + ']');
        }
        if (fullFormatted != null && !contained && sectionFormatted.length() > 0) {
            Integer newlineIdx = sectionFormatted.indexOf('\n');
            Integer firstLineEnd = newlineIdx >= 0 ? Math.min(newlineIdx, 80) : Math.min(sectionFormatted.length(), 80);
            String firstLine = sectionFormatted.substring(0, firstLineEnd);
            Integer idx = fullFormatted.indexOf(firstLine);
            System.debug(LoggingLevel.WARN, 'First line of section in fullFormatted index=' + idx);
        }
    }

    private static String getFindingScriptSection(Id findingId) {
        List<AFTC_Finding__c> findings = [
            SELECT ScriptSection__c FROM AFTC_Finding__c
            WHERE Id = :findingId WITH USER_MODE LIMIT 1
        ];
        return findings.isEmpty() ? '' : (findings[0].ScriptSection__c != null ? findings[0].ScriptSection__c : '');
    }

    /**
     * Returns the merged script after applying a recommendation, without deploying.
     * Used by the autopilot loop to feed into EinsteinAuthoringApiService for validate→publish.
     */
    public static String getMergedScript(Id recommendationId, String applyMode) {
        if (String.isBlank(applyMode)) {
            applyMode = APPLY_MODE_REPLACE_SECTION;
        }

        AFTC_Recommendation__c rec = [
            SELECT Id, Agent__c, CurrentScript__c, RecommendedScript__c, FullRecommendedScript__c, Finding__c
            FROM AFTC_Recommendation__c
            WHERE Id = :recommendationId WITH USER_MODE LIMIT 1
        ];

        String currentScript = getLatestScript(rec.Agent__c);
        if (String.isBlank(currentScript)) {
            throw new AftcDeployException('No script snapshot found for this agent.');
        }

        String currentFormatted = AgentScriptFormatter.format(normalizeHtmlEntities(currentScript));

        if (APPLY_MODE_DEPLOY_FULL_SCRIPT.equals(applyMode)) {
            if (String.isBlank(rec.FullRecommendedScript__c)) {
                throw new AftcDeployException('Deploy Full Script mode requires a full recommended script.');
            }
            return AgentScriptFormatter.format(normalizeHtmlEntities(rec.FullRecommendedScript__c));
        }

        if (String.isBlank(rec.CurrentScript__c) || String.isBlank(rec.RecommendedScript__c)) {
            throw new AftcDeployException('Recommendation has empty script content');
        }

        currentScript = normalizeHtmlEntities(currentScript);
        rec.CurrentScript__c = normalizeHtmlEntities(rec.CurrentScript__c);
        rec.RecommendedScript__c = normalizeHtmlEntities(rec.RecommendedScript__c);

        String currentSectionFormatted = AgentScriptFormatter.format(rec.CurrentScript__c);
        String recommendedFormatted = AgentScriptFormatter.format(rec.RecommendedScript__c);

        String updatedScript = tryReplace(currentFormatted, currentScript, currentSectionFormatted, rec.CurrentScript__c, rec.RecommendedScript__c, recommendedFormatted);

        if (updatedScript == null && rec.Finding__c != null) {
            String findingSection = getFindingScriptSection(rec.Finding__c);
            if (String.isNotBlank(findingSection) && findingSection.length() >= 20) {
                findingSection = normalizeHtmlEntities(findingSection);
                String findingFormatted = AgentScriptFormatter.format(findingSection);
                updatedScript = tryReplace(currentFormatted, currentScript, findingFormatted, findingSection, rec.RecommendedScript__c, recommendedFormatted);
            }
        }

        if (updatedScript == null) {
            throw new AftcDeployException('Current script section not found - script may have changed since recommendation was generated.');
        }

        return AgentScriptFormatter.format(updatedScript);
    }

    public class AftcDeployException extends Exception {}
}
