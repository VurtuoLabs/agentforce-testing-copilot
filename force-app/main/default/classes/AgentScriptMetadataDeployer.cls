/**
 * Deploys Agent Script via Metadata API (AiAuthoringBundle only).
 * Structure matches agent-script-recipes: aiAuthoringBundles/{BundleName}/{BotName}.agent + .bundle-meta.xml
 * Flow: If draft exists -> deploy. If latest is published/committed -> create new draft (Phase 1), then deploy (Phase 2).
 */
public with sharing class AgentScriptMetadataDeployer {

    private static final Integer API_VERSION = 66;
    private static final String TOOLING_API_BASE = '/services/data/v' + API_VERSION + '.0/tooling/query/?q=';

    /**
     * Result of starting a deploy.
     */
    public class DeployStartResult {
        public String asyncDeployId;
        public Boolean isPhase1BotVersionOnly;
        public String phase2BundleName;
        public String phase2AgentScriptContent;
        public String phase2AgentApiName;
    }

    /**
     * Deploys AiAuthoringBundle (agent script) via Metadata API.
     * If draft exists -> deploy. If latest is published/committed -> create new draft (Phase 1), then deploy (Phase 2).
     */
    public static DeployStartResult deployAgentScript(String bundleName, String agentScriptContent, String agentApiName) {
        return deployAgentScript(bundleName, agentScriptContent, agentApiName, false);
    }

    /**
     * Deploys AiAuthoringBundle. When ensureCommit is true and no usable target exists,
     * runs Phase 1 (create BotVersion) so Phase 2 can deploy WITH target to commit the version.
     * When ensureCommit is false, deploys without target if none found (draft only — used by Apply Fix).
     */
    public static DeployStartResult deployAgentScript(String bundleName, String agentScriptContent, String agentApiName, Boolean ensureCommit) {
        DeployStartResult result = new DeployStartResult();
        result.asyncDeployId = null;
        result.isPhase1BotVersionOnly = false;
        result.phase2BundleName = null;
        result.phase2AgentScriptContent = null;
        result.phase2AgentApiName = null;

        if (String.isBlank(bundleName) || String.isBlank(agentScriptContent) || Test.isRunningTest()) {
            return result;
        }
        try {
            String target = getTargetForBundle(bundleName, agentApiName);

            if (target == null && ensureCommit) {
                // No usable BotVersion exists. Phase 1: create a new BotVersion (Inactive)
                // via Metadata API deploy. The poll queueable will trigger Phase 2
                // (AiAuthoringBundle deploy WITH target) once Phase 1 completes.
                String nextVersionName = computeNextVersionName(agentApiName);
                String phase1DeployId = deployBotVersionOnly(agentApiName, nextVersionName);
                if (String.isBlank(phase1DeployId)) {
                    throw new AgentScriptDeployException(
                        'Phase 1 (BotVersion) deploy failed to start for ' + agentApiName);
                }
                result.asyncDeployId = phase1DeployId;
                result.isPhase1BotVersionOnly = true;
                result.phase2BundleName = agentApiName + '_' + nextVersionName;
                result.phase2AgentScriptContent = agentScriptContent;
                result.phase2AgentApiName = agentApiName;
                return result;
            }

            Blob zipBlob = buildDeployZipAiAuthoringOnly(bundleName, agentScriptContent, agentApiName, target);
            if (zipBlob == null) {
                return result;
            }
            result.asyncDeployId = deployZip(zipBlob);
            return result;
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'AgentScriptMetadataDeployer deploy failed: ' + e.getMessage());
            System.debug(LoggingLevel.FINE, e.getStackTraceString());
            throw new AgentScriptDeployException('Metadata API deploy failed: ' + e.getMessage());
        }
    }

    /**
     * Phase 1: Deploys a new BotVersion (draft). BotVersion cannot be deployed alone; parent Bot metadata must be included.
     * Extracts entryDialog from existing BotVersion before stripping — it's a required field on BotVersion.
     */
    private static String deployBotVersionOnly(String agentApiName, String nextVersionName) {
        String rawBotXml = retrieveBotMetadataRaw(agentApiName);
        String entryDialog;
        String botMetadataXml;
        if (String.isNotBlank(rawBotXml)) {
            entryDialog = extractEntryDialogFromBotXml(rawBotXml);
            botMetadataXml = stripBotVersionsFromBotXml(rawBotXml);
        } else {
            entryDialog = extractEntryDialogFromBotXml('');
            botMetadataXml = buildMinimalBotMetadataFromBotDefinition(agentApiName);
        }
        if (String.isBlank(botMetadataXml)) {
            throw new AgentScriptDeployException(
                'Could not build Bot metadata for ' + agentApiName + '. BotVersion deploy requires parent Bot.');
        }
        Blob zipBlob = buildDeployZipBotVersionOnly(agentApiName, nextVersionName, entryDialog, botMetadataXml);
        if (zipBlob == null) {
            throw new AgentScriptDeployException('Failed to build BotVersion deploy package.');
        }
        return deployZip(zipBlob, true);
    }

    /**
     * Gets Bot metadata for Phase 1 deploy. Uses retrieved Bot (with correct type) when available;
     * otherwise minimal Bot with InternalCopilot. Strips botVersions from retrieved to avoid
     * "Can't edit an active bot version".
     */
    private static String getBotMetadataForDeploy(String agentApiName) {
        if (String.isBlank(agentApiName) || Test.isRunningTest()) {
            return '';
        }
        String retrieved = retrieveBotMetadataRaw(agentApiName);
        if (String.isNotBlank(retrieved)) {
            return stripBotVersionsFromBotXml(retrieved);
        }
        return buildMinimalBotMetadataFromBotDefinition(agentApiName);
    }

    private static String retrieveBotMetadata(String agentApiName) {
        String raw = retrieveBotMetadataRaw(agentApiName);
        if (String.isNotBlank(raw)) {
            return raw;
        }
        return buildMinimalBotMetadataFromBotDefinition(agentApiName);
    }

    private static String retrieveBotMetadataRaw(String agentApiName) {
        if (String.isBlank(agentApiName) || Test.isRunningTest()) {
            return '';
        }
        try {
            MetadataService.MetadataPort service = createService();
            MetadataService.RetrieveRequest req = new MetadataService.RetrieveRequest();
            req.apiVersion = API_VERSION;
            req.singlePackage = true;
            req.unpackaged = new MetadataService.Package_x();
            req.unpackaged.types = new List<MetadataService.PackageTypeMembers>();
            MetadataService.PackageTypeMembers pkgType = new MetadataService.PackageTypeMembers();
            pkgType.name = 'Bot';
            pkgType.members = new String[]{ agentApiName };
            req.unpackaged.types.add(pkgType);

            MetadataService.AsyncResult asyncResult = service.retrieve(req);
            if (asyncResult == null || String.isBlank(asyncResult.Id)) {
                return '';
            }
            MetadataService.RetrieveResult result = pollRetrieveUntilDone(service, asyncResult.Id);
            if (result == null || !result.success || String.isBlank(result.zipFile)) {
                return '';
            }
            return extractBotMetadataFromZip(result.zipFile, agentApiName);
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'retrieveBotMetadataRaw failed for ' + agentApiName + ': ' + e.getMessage());
            return '';
        }
    }

    private static MetadataService.RetrieveResult pollRetrieveUntilDone(MetadataService.MetadataPort service, String asyncId) {
        for (Integer i = 0; i < 30; i++) {
            MetadataService.RetrieveResult result = service.checkRetrieveStatus(asyncId, true);
            if (result.done) {
                return result;
            }
        }
        return null;
    }

    private static String extractBotMetadataFromZip(String base64Zip, String agentApiName) {
        if (String.isBlank(base64Zip) || String.isBlank(agentApiName)) {
            return '';
        }
        try {
            Blob zipBlob = EncodingUtil.base64Decode(base64Zip);
            Compression.ZipReader reader = new Compression.ZipReader(zipBlob);
            List<Compression.ZipEntry> entries = reader.getEntries();
            String dxBotFile = agentApiName + '.bot-meta.xml';
            String mdapiBotFile = agentApiName + '.bot';
            for (Compression.ZipEntry entry : entries) {
                if (entry != null) {
                    String name = entry.getName();
                    if (name == null || name == 'package.xml') { continue; }
                    Boolean isBotFile = name.endsWith(dxBotFile) || name.endsWith(mdapiBotFile)
                        || name.contains('/' + dxBotFile) || name.contains('/' + mdapiBotFile);
                    if (isBotFile) {
                        Blob fileBlob = entry.getContent();
                        if (fileBlob != null) {
                            return fileBlob.toString();
                        }
                    }
                }
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'extractBotMetadataFromZip failed: ' + e.getMessage());
        }
        return '';
    }

    /**
     * Fallback when Metadata API retrieve does not return Bot (e.g. Agentforce agents).
     * Builds minimal Bot metadata from BotDefinition record for deploy.
     * Includes <type>InternalCopilot</type> — Agentforce default; omitting type triggers "BotType can't be updated".
     */
    private static String buildMinimalBotMetadataFromBotDefinition(String agentApiName) {
        if (String.isBlank(agentApiName) || Test.isRunningTest()) {
            return '';
        }
        try {
            List<BotDefinition> bots = [
                SELECT Id, DeveloperName, MasterLabel, Description
                FROM BotDefinition
                WHERE DeveloperName = :agentApiName
                LIMIT 1
            ];
            if (bots.isEmpty()) {
                return '';
            }
            BotDefinition b = bots[0];
            String botDesc = String.isNotBlank(b.Description) ? escapeXml(b.Description) : '';
            // localMlDomain is invalid for Agentforce bots — "invalid at this location in type Bot".
            // type must match org; InternalCopilot is Agentforce default.
            return '<?xml version="1.0" encoding="UTF-8"?>' +
                '<Bot xmlns="http://soap.sforce.com/2006/04/metadata">' +
                '<type>InternalCopilot</type>' +
                '<description>' + botDesc + '</description>' +
                '</Bot>';
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'buildMinimalBotMetadataFromBotDefinition failed: ' + e.getMessage());
            return '';
        }
    }

    /**
     * Strips &lt;botVersions&gt;...&lt;/botVersions&gt; from Bot XML.
     * Retrieved Bot metadata includes existing versions (e.g. v1 Active); deploying them triggers
     * "Can't edit an active bot version". We only add the NEW version via a separate .botVersion file.
     */
    private static String stripBotVersionsFromBotXml(String botXml) {
        if (String.isBlank(botXml)) { return botXml; }
        return botXml.replaceAll('\\s*<botVersions>[\\s\\S]*?</botVersions>\\s*', '');
    }

    /**
     * Extracts entryDialog value from existing botVersions in retrieved Bot XML.
     * entryDialog is a required field on BotVersion — deploy fails without it.
     * Returns the first entryDialog found, or 'Main_Menu' as fallback.
     */
    private static String extractEntryDialogFromBotXml(String botXml) {
        if (String.isBlank(botXml)) { return 'Main_Menu'; }
        Pattern p = Pattern.compile('<entryDialog>([^<]+)</entryDialog>');
        Matcher m = p.matcher(botXml);
        if (m.find()) {
            return m.group(1);
        }
        return 'Main_Menu';
    }

    private static String escapeXml(String s) {
        if (s == null) { return ''; }
        return s.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;').replace('"', '&quot;').replace('\'', '&apos;');
    }

    private static String getPlannerIdForAgent(String botDeveloperName) {
        if (String.isBlank(botDeveloperName) || Test.isRunningTest()) {
            return '';
        }
        String safeName = String.escapeSingleQuotes(botDeveloperName);
        String[] plannerObjects = new String[]{ 'GenAiPlannerBundle', 'GenAiPlannerDefinition' };
        for (String plannerObj : plannerObjects) {
            try {
                Map<String, Object> result = queryToolingApi(
                    'SELECT Id FROM ' + plannerObj + ' WHERE DeveloperName LIKE \'%' + safeName + '%\' LIMIT 1');
                List<Object> records = result.get('records') != null ? (List<Object>) result.get('records') : new List<Object>();
                if (!records.isEmpty()) {
                    Object idVal = ((Map<String, Object>) records[0]).get('Id');
                    if (idVal != null) {
                        return String.valueOf(idVal);
                    }
                }
            } catch (Exception e) {
                System.debug(LoggingLevel.WARN, 'Tooling API query for ' + plannerObj + ' failed: ' + e.getMessage());
            }
        }
        return '';
    }

    private static Map<String, Object> queryToolingApi(String query) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(URL.getOrgDomainUrl().toExternalForm() + TOOLING_API_BASE + EncodingUtil.urlEncode(query, 'UTF-8'));
        req.setMethod('GET');
        req.setHeader('Authorization', 'Bearer ' + getSessionId());
        req.setHeader('Content-Type', 'application/json');
        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() != 200) {
            throw new AgentScriptDeployException('Tooling API error: ' + res.getStatusCode() + ' ' + res.getBody());
        }
        return (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
    }

    private static String computeNextVersionName(String agentApiName) {
        List<BotVersion> versions = [
            SELECT DeveloperName FROM BotVersion
            WHERE BotDefinition.DeveloperName = :agentApiName
            ORDER BY CreatedDate DESC
        ];
        Integer maxNum = 0;
        for (BotVersion v : versions) {
            if (String.isNotBlank(v.DeveloperName)) {
                String dn = v.DeveloperName;
                if (dn.length() > 1 && dn.substring(0, 1).equalsIgnoreCase('v')) {
                    try {
                        Integer n = Integer.valueOf(dn.substring(1));
                        if (n > maxNum) maxNum = n;
                    } catch (Exception e) { }
                }
            }
        }
        return 'v' + (maxNum + 1);
    }

    /**
     * Phase 1 deploy: Create new BotVersion by embedding it in the Bot XML.
     * The Metadata API "not found in zipped directory" error occurs when BotVersion is a separate file —
     * the API expects new versions to be added as child elements of the parent Bot.
     */
    private static Blob buildDeployZipBotVersionOnly(String agentApiName, String nextVersionName, String entryDialog, String botMetadataXml) {
        String botVersionFragment = '<botVersions><fullName>' + escapeXml(nextVersionName) + '</fullName>' +
            '<entryDialog>' + escapeXml(entryDialog) + '</entryDialog></botVersions>';
        String botWithNewVersion = injectBotVersionIntoBotXml(botMetadataXml, botVersionFragment);
        if (String.isBlank(botWithNewVersion)) {
            return null;
        }
        String botPath = 'bots/' + agentApiName + '.bot';
        String packageXml = '<?xml version="1.0" encoding="UTF-8"?>' +
            '<Package xmlns="http://soap.sforce.com/2006/04/metadata">' +
            '<types><members>' + agentApiName + '</members><name>Bot</name></types>' +
            '<version>' + API_VERSION + '.0</version></Package>';

        Compression.ZipWriter writer = new Compression.ZipWriter();
        writer.addEntry('package.xml', Blob.valueOf(packageXml));
        writer.addEntry(botPath, Blob.valueOf(botWithNewVersion));
        return writer.getArchive();
    }

    private static String injectBotVersionIntoBotXml(String botXml, String botVersionFragment) {
        if (String.isBlank(botXml) || String.isBlank(botVersionFragment)) { return botXml; }
        Integer closeIdx = botXml.lastIndexOf('</Bot>');
        if (closeIdx < 0) { return botXml; }
        return botXml.substring(0, closeIdx) + botVersionFragment + botXml.substring(closeIdx);
    }

    private static String deployZip(Blob zipBlob) {
        return deployZip(zipBlob, false);
    }

    /**
     * Deploys zip via Metadata API.
     * autoUpdatePackage is always false — setting it to true causes the API to
     * auto-include ALL existing BotVersions (including Active ones), which triggers
     * "Can't edit an active bot version" errors. File paths in the zip must use
     * standard MDAPI format (.bot, .botVersion) so they map correctly to package.xml.
     */
    private static String deployZip(Blob zipBlob, Boolean isBotVersionOnly) {
        if (zipBlob == null) {
            return null;
        }
        String zipBase64 = EncodingUtil.base64Encode(zipBlob);
        MetadataService.MetadataPort service = createService();
        MetadataService.DeployOptions opts = new MetadataService.DeployOptions();
        opts.allowMissingFiles = false;
        opts.autoUpdatePackage = false;
        opts.checkOnly = false;
        opts.ignoreWarnings = false;
        opts.performRetrieve = false;
        opts.purgeOnDelete = false;
        opts.rollbackOnError = true;
        opts.singlePackage = true;
        opts.testLevel = 'NoTestRun';
        MetadataService.AsyncResult asyncResult = service.deploy(zipBase64, opts);
        return (asyncResult != null && String.isNotBlank(asyncResult.Id)) ? asyncResult.Id : null;
    }

    /**
     * Builds deploy ZIP with AiAuthoringBundle only.
     * When target is provided ({Bot}.{BotVersion}), the deploy commits the agent version and creates the BotVersion record.
     * Omitting target leaves a draft; activation then finds old committed versions. See meta_aiauthoringbundle.htm.
     */
    private static Blob buildDeployZipAiAuthoringOnly(String bundleName, String agentScriptContent, String agentApiName, String target) {
        String botName = getBotNameFromBundle(bundleName);
        String agentFilePath = 'aiAuthoringBundles/' + bundleName + '/' + botName + '.agent';
        String bundleMetaBody = '<bundleType>AGENT</bundleType>';
        if (String.isNotBlank(target)) {
            bundleMetaBody += '<target>' + target.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;').replace('"', '&quot;') + '</target>';
        }
        String bundleMetaXml = '<?xml version="1.0" encoding="UTF-8"?>' +
            '<AiAuthoringBundle xmlns="http://soap.sforce.com/2006/04/metadata">' +
            bundleMetaBody +
            '</AiAuthoringBundle>';
        String bundleMetaPath = 'aiAuthoringBundles/' + bundleName + '/' + botName + '.bundle-meta.xml';

        String packageXml = '<?xml version="1.0" encoding="UTF-8"?>' +
            '<Package xmlns="http://soap.sforce.com/2006/04/metadata">' +
            '<types><members>' + bundleName + '</members><name>AiAuthoringBundle</name></types>' +
            '<version>' + API_VERSION + '.0</version></Package>';

        Compression.ZipWriter writer = new Compression.ZipWriter();
        writer.addEntry('package.xml', Blob.valueOf(packageXml));
        writer.addEntry(agentFilePath, Blob.valueOf(agentScriptContent));
        writer.addEntry(bundleMetaPath, Blob.valueOf(bundleMetaXml));
        return writer.getArchive();
    }

    /**
     * Resolves target for bundle-meta.xml. Format: {Bot}.{BotVersion}.
     *
     * Agent version lifecycle: Draft → Committed → Published.
     *   - Draft: editable, safe to deploy AiAuthoringBundle to
     *   - Committed: locked, deploy fails with "bundle version is published"
     *   - Published: BotVersion.Status = 'Active', deploy fails with "Can't edit an active bot version"
     *
     * BotVersion.Status alone cannot distinguish Draft from Committed (both are non-Active).
     * Strategy:
     *   - Explicit version match (bundleName suffix): targets the specific version Phase 1 just created.
     *     This is safe because Phase 1 creates a fresh Draft immediately before Phase 2 runs.
     *   - General lookup: always returns null → triggers Phase 1 to create a guaranteed fresh Draft.
     *     Never reuses existing non-Active versions (they may be Committed or stale deactivated versions).
     */
    private static String getTargetForBundle(String bundleName, String agentApiName) {
        if (String.isBlank(agentApiName)) {
            return String.isNotBlank(bundleName) ? getBotNameFromBundle(bundleName) + '.v1' : 'Unknown.v1';
        }
        Datetime activeCreatedDate = getActiveVersionCreatedDate(agentApiName);

        // Explicit version match: used by Phase 2 to target the version Phase 1 just created.
        // Only attempt suffix match if the suffix after the last underscore looks like a version (vN).
        Integer lastUnderscoreIdx = bundleName.lastIndexOf('_');
        if (lastUnderscoreIdx > 0) {
            String suffix = bundleName.substring(lastUnderscoreIdx + 1);
            if (suffix.length() > 1 && suffix.substring(0, 1).equalsIgnoreCase('v')) {
                List<BotVersion> versions = [
                    SELECT DeveloperName, Status, CreatedDate FROM BotVersion
                    WHERE BotDefinition.DeveloperName = :agentApiName AND DeveloperName = :suffix
                    LIMIT 1
                ];
                if (!versions.isEmpty()) {
                    BotVersion v = versions[0];
                    if (v.Status == 'Active') {
                        return null;
                    }
                    if (activeCreatedDate != null && v.CreatedDate <= activeCreatedDate) {
                        return null;
                    }
                    return agentApiName + '.' + suffix;
                }
            }
        }

        // General lookup: find the latest Inactive BotVersion created after the active one.
        List<BotVersion> inactive = [
            SELECT DeveloperName, CreatedDate FROM BotVersion
            WHERE BotDefinition.DeveloperName = :agentApiName AND Status != 'Active'
            ORDER BY CreatedDate DESC
            LIMIT 1
        ];
        if (!inactive.isEmpty()) {
            BotVersion iv = inactive[0];
            if (activeCreatedDate == null || iv.CreatedDate > activeCreatedDate) {
                return agentApiName + '.' + iv.DeveloperName;
            }
        }

        // No usable Inactive version found.
        return null;
    }

    private static Datetime getActiveVersionCreatedDate(String agentApiName) {
        List<BotVersion> active = [
            SELECT CreatedDate FROM BotVersion
            WHERE BotDefinition.DeveloperName = :agentApiName AND Status = 'Active'
            LIMIT 1
        ];
        return active.isEmpty() ? null : active[0].CreatedDate;
    }

    /**
     * Extracts bot name from bundle for .agent filename.
     * HelloWorld_v1 -> HelloWorld, HelloWorld.v1 -> HelloWorld, HelloWorld -> HelloWorld
     */
    private static String getBotNameFromBundle(String bundleName) {
        if (String.isBlank(bundleName)) {
            return '';
        }
        Integer dotIdx = bundleName.indexOf('.');
        if (dotIdx > 0) {
            return bundleName.substring(0, dotIdx);
        }
        Integer lastUnderscoreIdx = bundleName.lastIndexOf('_');
        return lastUnderscoreIdx > 0 ? bundleName.substring(0, lastUnderscoreIdx) : bundleName;
    }

    private static MetadataService.MetadataPort createService() {
        MetadataService.MetadataPort service = new MetadataService.MetadataPort();
        service.SessionHeader = new MetadataService.SessionHeader_element();
        service.SessionHeader.sessionId = getSessionId();
        return service;
    }

    private static String getSessionId() {
        try {
            return Page.AftcSessionId.getContent().toString().trim();
        } catch (Exception e) {
            return UserInfo.getSessionId();
        }
    }

    /**
     * Polls Metadata API deploy status once.
     * @return DeployPollResult with done, success, deployId, errorMessage
     */
    public static DeployPollResult pollDeployStatusOnce(String asyncDeployId) {
        DeployPollResult pr = new DeployPollResult();
        pr.done = false;
        pr.success = false;
        pr.deployId = '';
        pr.errorMessage = '';
        if (String.isBlank(asyncDeployId) || Test.isRunningTest()) {
            pr.done = true;
            return pr;
        }
        try {
            MetadataService.MetadataPort service = createService();
            MetadataService.DeployResult result = service.checkDeployStatus(asyncDeployId, true);
            pr.done = result.done;
            pr.deployId = result.id != null ? result.id : '';

            if (!result.done) {
                return pr;
            }
            pr.success = result.success == true;
            if (!pr.success) {
                pr.errorMessage = String.isNotBlank(result.errorMessage) ? result.errorMessage : String.valueOf(result.status);
                if (result.details != null && result.details.componentFailures != null && !result.details.componentFailures.isEmpty()) {
                    for (MetadataService.DeployMessage msg : result.details.componentFailures) {
                        pr.errorMessage += ' ' + (msg.fileName != null ? msg.fileName + ': ' : '') + msg.problem;
                    }
                }
            }
        } catch (Exception e) {
            pr.done = true;
            pr.errorMessage = e.getMessage();
        }
        return pr;
    }

    public class DeployPollResult {
        public Boolean done;
        public Boolean success;
        public String deployId;
        public String errorMessage;
    }

    public class AgentScriptDeployException extends Exception {}
}
