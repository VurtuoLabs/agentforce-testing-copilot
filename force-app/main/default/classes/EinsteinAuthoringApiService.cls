/**
 * Service class for Einstein AI Agent Authoring API v1.1.
 * Supports two auth flows:
 *   1. Named User JWT (default) — same as SF CLI. Uses /agentforce/bootstrap/nameduser.
 *   2. ECA client_credentials — requires AgentApiEnhancedAuthoring permission set.
 *
 * Base URL: https://api.salesforce.com/einstein/ai-agent/v1.1/
 * Endpoint fallback: api.salesforce.com → test.api.salesforce.com → dev.api.salesforce.com
 */
public with sharing class EinsteinAuthoringApiService {

    private static final String DEFAULT_API_VERSION = 'v1.1';
    private static final String APP_CONTEXT = 'EinsteinGPT';
    private static final String FEATURE_ID = 'AgentAuthoring';
    private static final Integer DEFAULT_TIMEOUT_MS = 120000;
    private static final List<String> API_ENDPOINT_FALLBACKS = new List<String>{
        'https://api.salesforce.com',
        'https://test.api.salesforce.com',
        'https://dev.api.salesforce.com'
    };

    private final String accessToken;
    private final String apiBaseUrl;
    private final String apiPath;
    private final String orgId;
    private final String coreInstanceUrl;

    public EinsteinAuthoringApiService(String accessToken, String apiBaseUrl, String orgId, String coreInstanceUrl) {
        this(accessToken, apiBaseUrl, orgId, coreInstanceUrl, DEFAULT_API_VERSION);
    }

    public EinsteinAuthoringApiService(String accessToken, String apiBaseUrl, String orgId, String coreInstanceUrl, String apiVersion) {
        this.accessToken = accessToken;
        this.apiBaseUrl = apiBaseUrl.removeEnd('/');
        this.apiPath = '/einstein/ai-agent/' + (String.isNotBlank(apiVersion) ? apiVersion : DEFAULT_API_VERSION);
        this.orgId = orgId;
        this.coreInstanceUrl = coreInstanceUrl.endsWith('/') ? coreInstanceUrl : coreInstanceUrl + '/';
    }

    /**
     * Primary auth: Named User JWT via /agentforce/bootstrap/nameduser.
     * Uses the current user's session — same mechanism as the SF CLI.
     * No ECA or client_credentials needed.
     */
    public static EinsteinAuthoringApiService authenticateAsNamedUser() {
        return authenticateAsNamedUser(DEFAULT_API_VERSION);
    }

    public static EinsteinAuthoringApiService authenticateAsNamedUser(String apiVersion) {
        String orgUrl = URL.getOrgDomainUrl().toExternalForm();
        String sessionId = UserInfo.getSessionId();

        HttpRequest req = new HttpRequest();
        req.setEndpoint(orgUrl + '/agentforce/bootstrap/nameduser');
        req.setMethod('GET');
        req.setHeader('Content-Type', 'application/json');
        req.setHeader('Cookie', 'sid=' + sessionId);
        req.setTimeout(30000);

        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() != 200) {
            throw new AuthoringApiException('Named User JWT bootstrap failed (' + res.getStatusCode() + '): ' + res.getBody());
        }

        Map<String, Object> data = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
        String token = (String) data.get('access_token');
        String orgId = UserInfo.getOrganizationId();

        return new EinsteinAuthoringApiService(token, 'https://api.salesforce.com', orgId, orgUrl, apiVersion);
    }

    /**
     * Alternate auth: ECA client_credentials flow.
     * Requires AgentApiEnhancedAuthoring permission set on the org.
     */
    public static EinsteinAuthoringApiService authenticate(AuthConfig config) {
        Map<String, Object> tokenResponse = getEcaToken(config);
        String token = (String) tokenResponse.get('access_token');

        String instanceUrl = (String) tokenResponse.get('api_instance_url');
        if (String.isBlank(instanceUrl)) {
            instanceUrl = (String) tokenResponse.get('instance_url');
        }
        if (String.isNotBlank(config.apiBaseUrl)) {
            instanceUrl = config.apiBaseUrl;
        }
        if (String.isBlank(instanceUrl)) {
            instanceUrl = 'https://api.salesforce.com';
        }

        String version = String.isNotBlank(config.apiVersion) ? config.apiVersion : DEFAULT_API_VERSION;
        return new EinsteinAuthoringApiService(token, instanceUrl, config.orgId, config.orgDomain, version);
    }

    // ── OAuth (ECA) ──────────────────────────────────────────────────────────

    public static Map<String, Object> getEcaToken(AuthConfig config) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(config.orgDomain + '/services/oauth2/token');
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
        req.setTimeout(30000);
        req.setBody(
            'grant_type=client_credentials' +
            '&client_id=' + EncodingUtil.urlEncode(config.consumerKey, 'UTF-8') +
            '&client_secret=' + EncodingUtil.urlEncode(config.consumerSecret, 'UTF-8')
        );

        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() != 200) {
            throw new AuthoringApiException('OAuth token request failed (' + res.getStatusCode() + '): ' + res.getBody());
        }
        return (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
    }

    // ── 1. Compile AgentScript ───────────────────────────────────────────────

    public CompileResult compileAgentScript(String agentScriptContent) {
        return compileAgentScript(agentScriptContent, '1.0.1');
    }

    public CompileResult compileAgentScript(String agentScriptContent, String afScriptVersion) {
        Map<String, Object> body = new Map<String, Object>{
            'assets' => new List<Object>{
                new Map<String, Object>{
                    'type' => 'AFScript',
                    'name' => 'AFScript',
                    'content' => agentScriptContent
                }
            },
            'afScriptVersion' => afScriptVersion
        };

        HttpResponse res = doPost(apiPath + '/authoring/scripts', body);
        CompileResult result = new CompileResult();
        result.statusCode = res.getStatusCode();
        result.rawBody = res.getBody();
        if (res.getStatusCode() == 200 || res.getStatusCode() == 201) {
            Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
            result.status = (String) parsed.get('status');
            result.compiledArtifact = parsed.get('compiledArtifact');
            result.dslVersion = (String) parsed.get('dslVersion');
            result.errors = parsed.get('errors');
            result.syntacticMap = parsed.get('syntacticMap');
        }
        return result;
    }

    // ── 2. Create New Agent ──────────────────────────────────────────────────

    public AgentResult createAgent(Object agentDefinition) {
        Map<String, Object> body = new Map<String, Object>{
            'agentDefinition' => agentDefinition,
            'instanceConfig' => new Map<String, Object>{
                'endpoint' => coreInstanceUrl.removeEnd('/')
            }
        };
        HttpResponse res = doPost(apiPath + '/authoring/agents', body);
        return parseAgentResult(res);
    }

    // ── 3. Create New Version ────────────────────────────────────────────────

    public AgentResult createAgentVersion(String botId, Object agentDefinition, String agentVersion) {
        Map<String, Object> body = new Map<String, Object>{
            'agentDefinition' => agentDefinition,
            'agentVersion' => agentVersion,
            'instanceConfig' => new Map<String, Object>{
                'endpoint' => coreInstanceUrl.removeEnd('/')
            }
        };
        HttpResponse res = doPost(apiPath + '/authoring/agents/' + botId + '/versions', body);
        return parseAgentResult(res);
    }

    // ── 4. Start Preview Session ─────────────────────────────────────────────

    public PreviewSessionResult startPreviewSession(PreviewSessionRequest request) {
        Map<String, Object> body = new Map<String, Object>();
        body.put('agentDefinition', request.agentDefinition);
        body.put('enableSimulationMode', request.enableSimulationMode);
        body.put('instanceConfig', new Map<String, Object>{
            'endpoint' => coreInstanceUrl.removeEnd('/')
        });

        if (String.isNotBlank(request.externalSessionKey)) {
            body.put('externalSessionKey', request.externalSessionKey);
        }
        if (String.isNotBlank(request.agentVersion)) {
            body.put('agentVersion', request.agentVersion);
        }
        if (request.variables != null && !request.variables.isEmpty()) {
            body.put('variables', request.variables);
        }
        body.put('bypassUser', request.bypassUser);
        if (request.authoringBundleId != null || request.authoringBundleVersionId != null) {
            Map<String, Object> authoring = new Map<String, Object>();
            if (request.authoringBundleId != null) authoring.put('bundleId', request.authoringBundleId);
            if (request.authoringBundleVersionId != null) authoring.put('bundleVersionId', request.authoringBundleVersionId);
            body.put('authoring', authoring);
        }

        HttpResponse res = doPost(apiPath + '/preview/sessions', body);
        PreviewSessionResult result = new PreviewSessionResult();
        result.statusCode = res.getStatusCode();
        result.rawBody = res.getBody();
        if (res.getStatusCode() == 200 || res.getStatusCode() == 201) {
            Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
            result.sessionId = (String) parsed.get('sessionId');
            result.links = parsed.get('_links');
            result.messages = (List<Object>) parsed.get('messages');
        }
        return result;
    }

    // ── 5. Send Message to Preview Session ───────────────────────────────────

    public MessageResult sendMessage(String sessionId, String text, Integer sequenceId) {
        return sendMessage(sessionId, text, sequenceId, null);
    }

    public MessageResult sendMessage(String sessionId, String text, Integer sequenceId, List<Map<String, Object>> variables) {
        Map<String, Object> message = new Map<String, Object>{
            'type' => 'Text',
            'sequenceId' => String.valueOf(sequenceId),
            'text' => text
        };
        Map<String, Object> body = new Map<String, Object>{
            'message' => message
        };
        if (variables != null && !variables.isEmpty()) {
            body.put('variables', variables);
        }

        HttpResponse res = doPost(apiPath + '/preview/sessions/' + sessionId + '/messages', body);
        MessageResult result = new MessageResult();
        result.statusCode = res.getStatusCode();
        result.rawBody = res.getBody();
        if (res.getStatusCode() == 200 || res.getStatusCode() == 201) {
            Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
            result.messages = (List<Object>) parsed.get('messages');
        }
        return result;
    }

    // ── 6. Get Plan ──────────────────────────────────────────────────────────

    public PlanResult getPlan(String sessionId, String planId) {
        HttpResponse res = doGet(apiPath + '/preview/sessions/' + sessionId + '/plans/' + planId);
        PlanResult result = new PlanResult();
        result.statusCode = res.getStatusCode();
        result.rawBody = res.getBody();
        if (res.getStatusCode() == 200) {
            Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
            result.planType = (String) parsed.get('type');
            result.planId = (String) parsed.get('planId');
            result.sessionId = (String) parsed.get('sessionId');
            result.intent = (String) parsed.get('intent');
            result.topic = (String) parsed.get('topic');
            result.plan = parsed.get('plan');
        }
        return result;
    }

    // ── 7. End Preview Session ───────────────────────────────────────────────

    public Integer endPreviewSession(String sessionId) {
        HttpResponse res = doRequestWithFallback('DELETE', apiPath + '/preview/sessions/' + sessionId, null);
        return res.getStatusCode();
    }

    // ── 8. Full Publish (Compile → Create Version → Deploy Bundle) ───────────

    /**
     * Complete publish lifecycle matching what the SF CLI does:
     * 1. Compile the .agent script
     * 2. Create a new BotVersion via the Authoring API
     * 3. Deploy the AiAuthoringBundle with target pointing to the new version
     *
     * @param agentApiName  DeveloperName of the BotDefinition (e.g. Healthcare_Agent)
     * @param agentScript   The .agent file content
     * @return PublishResult with compile, version, and deploy details
     */
    public PublishResult publishAgentVersion(String agentApiName, String agentScript) {
        PublishResult result = new PublishResult();

        CompileResult cr = compileAgentScript(agentScript);
        result.compileResult = cr;
        if (cr.status != 'success' || cr.compiledArtifact == null) {
            result.success = false;
            result.errorMessage = 'Compile failed: ' + (cr.errors != null ? JSON.serialize(cr.errors) : cr.rawBody);
            return result;
        }

        List<BotDefinition> bots = [SELECT Id FROM BotDefinition WHERE DeveloperName = :agentApiName LIMIT 1];
        if (bots.isEmpty()) {
            result.success = false;
            result.errorMessage = 'No BotDefinition found for ' + agentApiName;
            return result;
        }

        AgentResult vr = createAgentVersion(bots[0].Id, cr.compiledArtifact, null);
        result.agentResult = vr;
        if (vr.statusCode != 200 && vr.statusCode != 201) {
            result.success = false;
            result.errorMessage = 'Create version failed (HTTP ' + vr.statusCode + '): ' + vr.rawBody;
            return result;
        }

        BotVersion newVer = [SELECT DeveloperName FROM BotVersion WHERE Id = :vr.botVersionId LIMIT 1];
        result.versionName = newVer.DeveloperName;

        if (!Test.isRunningTest()) {
            String bundleName = MetadataScriptRetrieverService.getTargetBundleNameForDeploy(agentApiName, 0);
            if (String.isBlank(bundleName)) {
                bundleName = agentApiName;
            }
            AgentScriptMetadataDeployer.DeployStartResult deploy =
                AgentScriptMetadataDeployer.deployAgentScript(bundleName, agentScript, agentApiName, true);
            if (deploy != null && String.isNotBlank(deploy.asyncDeployId)) {
                result.deployId = deploy.asyncDeployId;
                AgentScriptMetadataDeployer.DeployPollResult poll =
                    AgentScriptMetadataDeployer.pollDeployStatusOnce(deploy.asyncDeployId);
                if (!poll.done) {
                    for (Integer i = 0; i < 10 && !poll.done; i++) {
                        poll = AgentScriptMetadataDeployer.pollDeployStatusOnce(deploy.asyncDeployId);
                    }
                }
                result.deploySuccess = poll.success;
                if (!poll.success && String.isNotBlank(poll.errorMessage)) {
                    result.errorMessage = poll.errorMessage;
                }
            }
        }

        result.success = true;
        return result;
    }

    // ── 9. Activate / Deactivate Version ─────────────────────────────────────

    public ActivationResult activateVersion(String botVersionId) {
        return setVersionStatus(botVersionId, 'Active');
    }

    public ActivationResult deactivateVersion(String botVersionId) {
        return setVersionStatus(botVersionId, 'Inactive');
    }

    private ActivationResult setVersionStatus(String botVersionId, String status) {
        String orgUrl = coreInstanceUrl.removeEnd('/');
        HttpRequest req = new HttpRequest();
        req.setEndpoint(orgUrl + '/services/data/v65.0/connect/bot-versions/' + botVersionId + '/activation');
        req.setMethod('POST');
        req.setHeader('Authorization', 'Bearer ' + UserInfo.getSessionId());
        req.setHeader('Content-Type', 'application/json');
        req.setBody('{"status":"' + status + '"}');
        req.setTimeout(60000);

        HttpResponse res = new Http().send(req);
        ActivationResult result = new ActivationResult();
        result.statusCode = res.getStatusCode();
        result.rawBody = res.getBody();
        if (res.getStatusCode() == 200 || res.getStatusCode() == 201) {
            Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
            result.success = (Boolean) parsed.get('success');
            result.isActivated = parsed.get('isActivated') == true;
        }
        return result;
    }

    // ── HTTP helpers ─────────────────────────────────────────────────────────

    private HttpResponse doPost(String path, Map<String, Object> body) {
        String serialized = JSON.serialize(body);
        return doRequestWithFallback('POST', path, serialized);
    }

    private HttpResponse doGet(String path) {
        return doRequestWithFallback('GET', path, null);
    }

    /**
     * Tries api.salesforce.com first, then test. and dev. on 404 — same as CLI.
     */
    private HttpResponse doRequestWithFallback(String method, String path, String body) {
        List<String> endpoints = apiBaseUrl.contains('api.salesforce.com')
            ? API_ENDPOINT_FALLBACKS
            : new List<String>{ apiBaseUrl };

        HttpResponse lastRes;
        for (String baseUrl : endpoints) {
            HttpRequest req = buildRequest(method, path, baseUrl);
            if (body != null) {
                req.setBody(body);
            }
            lastRes = new Http().send(req);
            if (lastRes.getStatusCode() != 404) {
                return lastRes;
            }
        }
        return lastRes;
    }

    private HttpRequest buildRequest(String method, String path, String baseUrl) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(baseUrl + path);
        req.setMethod(method);
        req.setHeader('Authorization', 'Bearer ' + accessToken);
        req.setHeader('Content-Type', 'application/json');
        req.setHeader('x-org-id', orgId);
        req.setHeader('x-sfdc-core-instance-url', coreInstanceUrl);
        req.setHeader('x-sfdc-app-context', APP_CONTEXT);
        req.setHeader('x-client-feature-id', FEATURE_ID);
        req.setHeader('x-client-name', 'afdx');
        req.setTimeout(DEFAULT_TIMEOUT_MS);
        return req;
    }

    private static String getSessionId() {
        try {
            return Page.AftcSessionId.getContent().toString().trim();
        } catch (Exception e) {
            return UserInfo.getSessionId();
        }
    }

    // ── Data classes ─────────────────────────────────────────────────────────

    public class AuthConfig {
        public String consumerKey;
        public String consumerSecret;
        public String orgId;
        public String orgDomain;     // https://myorg.my.salesforce.com
        public String apiBaseUrl;    // override: e.g. https://api.salesforce.com (null = auto-detect)
        public String apiVersion;    // override: e.g. 'v1' or 'v1.1' (null = default v1.1)
    }

    public class CompileResult {
        public Integer statusCode;
        public String rawBody;
        public String status;       // 'success' | 'failure'
        public Object compiledArtifact;
        public String dslVersion;
        public Object errors;
        public Object syntacticMap;
    }

    public class AgentResult {
        public Integer statusCode;
        public String rawBody;
        public String botId;
        public String botVersionId;
    }

    public class PreviewSessionRequest {
        public Object agentDefinition;
        public Boolean enableSimulationMode = true;
        public String externalSessionKey;
        public String agentVersion;
        public List<Map<String, Object>> variables;
        public Boolean bypassUser = false;
        public String authoringBundleId;
        public String authoringBundleVersionId;
    }

    public class PreviewSessionResult {
        public Integer statusCode;
        public String rawBody;
        public String sessionId;
        public Object links;
        public List<Object> messages;
    }

    public class MessageResult {
        public Integer statusCode;
        public String rawBody;
        public List<Object> messages;
    }

    public class PlanResult {
        public Integer statusCode;
        public String rawBody;
        public String planType;
        public String planId;
        public String sessionId;
        public String intent;
        public String topic;
        public Object plan;
    }

    public class PublishResult {
        public Boolean success = false;
        public String errorMessage;
        public CompileResult compileResult;
        public AgentResult agentResult;
        public String versionName;
        public String deployId;
        public Boolean deploySuccess;
    }

    public class ActivationResult {
        public Integer statusCode;
        public String rawBody;
        public Boolean success;
        public Boolean isActivated;
    }

    public class AuthoringApiException extends Exception {}

    // ── Private helpers ──────────────────────────────────────────────────────

    private AgentResult parseAgentResult(HttpResponse res) {
        AgentResult result = new AgentResult();
        result.statusCode = res.getStatusCode();
        result.rawBody = res.getBody();
        if (res.getStatusCode() == 200 || res.getStatusCode() == 201) {
            Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
            result.botId = (String) parsed.get('botId');
            result.botVersionId = (String) parsed.get('botVersionId');
        }
        return result;
    }
}
