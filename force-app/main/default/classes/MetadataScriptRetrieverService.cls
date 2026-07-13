/**
 * Retrieves Agent Script content via Metadata API when Tooling API fails.
 * Uses certinia/apex-mdapi for SOAP Metadata API calls.
 * Fallback for script-based agents where AiAuthoringBundle is not exposed in Tooling API.
 *
 * AiAuthoringBundle Metadata API retrieve can take minutes to complete (see forcedotcom/cli#3405).
 * Use startRetrieveForDeferredPoll for async flow: start retrieve, schedule poll job 1 min later.
 */
public with sharing class MetadataScriptRetrieverService {

    private static final Integer API_VERSION = 66;
    private static final Integer MAX_POLL_ATTEMPTS = 30;
    private static final Integer MAX_DEFERRED_POLLS = 10;

    /**
     * Retrieves agent script content via Metadata API retrieve for AiAuthoringBundle.
     * Synchronous flow - polls immediately. May timeout for AiAuthoringBundle (retrieve can take minutes).
     * Prefer startRetrieveForDeferredPoll + MetadataScriptRetrievePollScheduled for production.
     */
    public static String retrieveScriptViaMetadataApi(String botDeveloperName) {
        if (String.isBlank(botDeveloperName)) {
            return '';
        }
        if (Test.isRunningTest()) {
            return '';
        }
        List<String> bundleNamesToTry = buildBundleNamesToTry(botDeveloperName);
        for (String bundleName : bundleNamesToTry) {
            String script = tryRetrieveForBundle(bundleName);
            if (String.isNotBlank(script)) {
                return script;
            }
        }
        return '';
    }

    /**
     * Starts Metadata API retrieve and schedules deferred poll in 1 minute.
     * AiAuthoringBundle retrieve can take minutes; immediate polling times out.
     * @param botDeveloperName Bot developer name
     * @param agentId AFTC_Agent__c Id to update when script is retrieved
     * @return true if a retrieve was started and poll job scheduled
     */
    public static Boolean startRetrieveAndScheduleDeferredPoll(String botDeveloperName, Id agentId) {
        if (String.isBlank(botDeveloperName) || agentId == null || Test.isRunningTest()) {
            return false;
        }
        List<String> bundleNamesToTry = buildBundleNamesToTry(botDeveloperName);
        for (String bundleName : bundleNamesToTry) {
            String asyncId = startRetrieveForDeferredPoll(bundleName);
            if (String.isNotBlank(asyncId)) {
                MetadataScriptRetrievePollScheduled.schedulePoll(asyncId, agentId, bundleName, 0);
                return true;
            }
        }
        return false;
    }

    /**
     * Starts a Metadata API retrieve and returns async ID for deferred polling.
     * @param bundleName AiAuthoringBundle full name (e.g. HelloWorld_v1)
     * @return AsyncResult.Id if started, null otherwise
     */
    public static String startRetrieveForDeferredPoll(String bundleName) {
        if (String.isBlank(bundleName) || Test.isRunningTest()) {
            return null;
        }
        try {
            MetadataService.MetadataPort service = createService();
            MetadataService.AsyncResult asyncResult = startRetrieve(service, bundleName);
            return (asyncResult != null && String.isNotBlank(asyncResult.Id)) ? asyncResult.Id : null;
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'MetadataScriptRetrieverService startRetrieve failed for ' + bundleName + ': ' + e.getMessage());
            return null;
        }
    }

    /**
     * Polls Metadata API once and extracts script if done.
     * Used by MetadataScriptRetrievePollScheduled.
     * @param asyncId Async process ID from startRetrieve
     * @return PollResult with done, script (if success), errorMessage (if done and failed)
     */
    public static PollResult pollOnceAndExtract(String asyncId) {
        PollResult pr = new PollResult();
        pr.done = false;
        pr.script = '';
        pr.errorMessage = '';
        if (String.isBlank(asyncId) || Test.isRunningTest()) {
            pr.done = true;
            return pr;
        }
        try {
            MetadataService.MetadataPort service = createService();
            MetadataService.RetrieveResult result = service.checkRetrieveStatus(asyncId, true);
            pr.done = result.done;
            if (!result.done) {
                return pr;
            }
            if (result.success && String.isNotBlank(result.zipFile)) {
                pr.script = extractAgentScriptFromZip(result.zipFile);
                return pr;
            }
            pr.errorMessage = buildErrorMessage(result);
            if (result.messages != null && !result.messages.isEmpty()) {
                for (MetadataService.RetrieveMessage msg : result.messages) {
                    pr.errorMessage += ' ' + (msg.fileName != null ? msg.fileName + ': ' : '') + msg.problem;
                }
            }
        } catch (Exception e) {
            pr.done = true;
            pr.errorMessage = e.getMessage();
        }
        return pr;
    }

    private static String buildErrorMessage(MetadataService.RetrieveResult result) {
        return 'status=' + result.status + ' success=' + result.success
            + (String.isNotBlank(result.errorMessage) ? ' error=' + result.errorMessage : '');
    }

    public class PollResult {
        public Boolean done;
        public String script;
        public String errorMessage;
    }

    /**
     * Returns the target bundle name for Metadata API deploy.
     * Prefers bot-only (e.g. HelloWorld) for UI-created agents; versioned (HelloWorld_v1) is fallback.
     * AiAuthoringBundle API Name allows only underscores and alphanumeric characters (no periods).
     */
    public static String getTargetBundleNameForDeploy(String botDeveloperName) {
        return getTargetBundleNameForDeploy(botDeveloperName, 0);
    }

    /**
     * Returns the bundle name at the given index for deploy retry.
     * Index 0 = bot-only (HelloWorld), 1+ = versioned (HelloWorld_v1).
     */
    public static String getTargetBundleNameForDeploy(String botDeveloperName, Integer index) {
        if (String.isBlank(botDeveloperName) || index == null || index < 0) {
            return '';
        }
        List<String> names = buildBundleNamesToTry(botDeveloperName);
        return (index < names.size()) ? names[index] : '';
    }

    /**
     * Builds bundle names to try for Metadata API retrieve.
     * UI-created agents may use just {Bot}; DX agents use {Bot}_{BotVersion}.
     * Try bot-only first, then versioned. Uses underscore (not period) per API Name rules.
     */
    private static List<String> buildBundleNamesToTry(String botDeveloperName) {
        List<String> names = new List<String>();
        names.add(botDeveloperName);
        List<BotVersion> versions = [
            SELECT DeveloperName FROM BotVersion
            WHERE BotDefinition.DeveloperName = :botDeveloperName
            ORDER BY CreatedDate DESC
        ];
        for (BotVersion v : versions) {
            if (String.isNotBlank(v.DeveloperName)) {
                // AiAuthoringBundle API Name allows only underscores and alphanumeric (no periods)
                String versioned = botDeveloperName + '_' + v.DeveloperName;
                if (!names.contains(versioned)) {
                    names.add(versioned);
                }
            }
        }
        return names;
    }

    private static String tryRetrieveForBundle(String bundleName) {
        try {
            MetadataService.MetadataPort service = createService();
            MetadataService.AsyncResult asyncResult = startRetrieve(service, bundleName);
            if (asyncResult == null || String.isBlank(asyncResult.Id)) {
                return '';
            }
            MetadataService.RetrieveResult result = pollUntilDone(service, asyncResult.Id);
            if (result == null) {
                System.debug(LoggingLevel.WARN, 'Metadata retrieve timed out for ' + bundleName + ' after ' + MAX_POLL_ATTEMPTS + ' polls');
                return '';
            }
            if (!result.success || String.isBlank(result.zipFile)) {
                logRetrieveFailure(bundleName, result);
                return '';
            }
            return extractAgentScriptFromZip(result.zipFile);
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'MetadataScriptRetrieverService failed for ' + bundleName + ': ' + e.getMessage());
            System.debug(LoggingLevel.FINE, e.getStackTraceString());
            return '';
        }
    }

    private static void logRetrieveFailure(String bundleName, MetadataService.RetrieveResult result) {
        if (result != null) {
            System.debug(LoggingLevel.WARN, 'Metadata retrieve failed for ' + bundleName
                + ' status=' + result.status
                + ' success=' + result.success
                + (String.isNotBlank(result.errorMessage) ? ' error=' + result.errorMessage : ''));
            if (result.messages != null && !result.messages.isEmpty()) {
                for (MetadataService.RetrieveMessage msg : result.messages) {
                    System.debug(LoggingLevel.WARN, '  message: ' + (msg.fileName != null ? msg.fileName + ' ' : '') + msg.problem);
                }
            }
        }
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

    private static MetadataService.AsyncResult startRetrieve(MetadataService.MetadataPort service, String bundleName) {
        MetadataService.RetrieveRequest req = new MetadataService.RetrieveRequest();
        req.apiVersion = API_VERSION;
        req.singlePackage = true;
        req.unpackaged = new MetadataService.Package_x();
        req.unpackaged.types = new List<MetadataService.PackageTypeMembers>();

        MetadataService.PackageTypeMembers pkgType = new MetadataService.PackageTypeMembers();
        pkgType.name = 'AiAuthoringBundle';
        pkgType.members = new String[]{ bundleName };
        req.unpackaged.types.add(pkgType);

        return service.retrieve(req);
    }

    private static MetadataService.RetrieveResult pollUntilDone(MetadataService.MetadataPort service, String asyncId) {
        for (Integer i = 0; i < MAX_POLL_ATTEMPTS; i++) {
            MetadataService.RetrieveResult result = service.checkRetrieveStatus(asyncId, true);
            if (result.done) {
                return result;
            }
            // No sleep in Apex; poll immediately. Retrieve for single bundle typically completes in 1-2 attempts.
        }
        return null;
    }

    private static String extractAgentScriptFromZip(String base64Zip) {
        if (String.isBlank(base64Zip)) {
            return '';
        }
        try {
            Blob zipBlob = EncodingUtil.base64Decode(base64Zip);
            return extractAgentScriptFromZipBlob(zipBlob);
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'ZIP decode failed: ' + e.getMessage());
            return '';
        }
    }

    private static String extractAgentScriptFromZipBlob(Blob zipBlob) {
        try {
            Compression.ZipReader reader = new Compression.ZipReader(zipBlob);
            List<Compression.ZipEntry> entries = reader.getEntries();
            String fallbackScript = '';
            for (Compression.ZipEntry entry : entries) {
                if (entry != null) {
                    String name = entry.getName();
                    if (name == null) {
                        continue;
                    }
                    System.debug(LoggingLevel.FINEST, 'Zip entry: ' + name);
                    // Prefer .agent or .agentScript (Agentforce script files)
                    if (name.endsWith('.agent') || name.endsWith('.agentScript')) {
                        Blob fileBlob = entry.getContent();
                        if (fileBlob != null) {
                            return fileBlob.toString();
                        }
                    }
                    // Fallback: file under aiAuthoringBundles/ that is not package.xml or .bundle-meta.xml (exclude dirs)
                    if (fallbackScript == '' && name.startsWith('aiAuthoringBundles/')
                            && !name.endsWith('/')
                            && !name.endsWith('package.xml')
                            && !name.endsWith('.bundle-meta.xml')) {
                        Blob fileBlob = entry.getContent();
                        if (fileBlob != null) {
                            String content = fileBlob.toString();
                            if (String.isNotBlank(content) && content.trim().length() > 10) {
                                fallbackScript = content;
                            }
                        }
                    }
                }
            }
            return fallbackScript;
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Compression.ZipReader failed: ' + e.getMessage());
        }
        return '';
    }
}
