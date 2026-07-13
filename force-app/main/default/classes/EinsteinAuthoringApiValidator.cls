/**
 * Validates the Einstein AI Agent Authoring API v1.1 endpoints.
 *
 * Simplest usage (Named User JWT — no ECA needed):
 *   EinsteinAuthoringApiValidator.run();
 *
 * With ECA credentials (requires AgentApiEnhancedAuthoring perm set):
 *   EinsteinAuthoringApiValidator.ValidationConfig cfg = new EinsteinAuthoringApiValidator.ValidationConfig();
 *   cfg.consumerKey    = 'YOUR_KEY';
 *   cfg.consumerSecret = 'YOUR_SECRET';
 *   cfg.orgId          = '00Dxx0000000000AAA';
 *   cfg.orgDomain      = 'https://myorg.my.salesforce.com';
 *   EinsteinAuthoringApiValidator.run(cfg);
 */
public with sharing class EinsteinAuthoringApiValidator {

    private static final String DIVIDER = '────────────────────────────────────────';

    public class ValidationConfig {
        public String consumerKey;
        public String consumerSecret;
        public String orgId;
        public String orgDomain;
        public String agentScript;
        public String apiBaseUrl;    // explicit API base URL override (null = auto-detect from token)
        public String apiVersion;    // 'v1' or 'v1.1' (null = default v1.1)
        public Boolean skipCreate = true;
    }

    public class StepResult {
        public String step;
        public Boolean passed;
        public String detail;
        public Integer httpStatus;

        public StepResult(String step) {
            this.step = step;
            this.passed = false;
        }
    }

    /**
     * Runs the full validation suite using Named User JWT (no ECA needed).
     */
    public static List<StepResult> run() {
        ValidationConfig cfg = new ValidationConfig();
        return run(cfg);
    }

    /**
     * Runs the full validation suite. Uses Named User JWT when no ECA credentials provided.
     */
    public static List<StepResult> run(ValidationConfig cfg) {
        List<StepResult> results = new List<StepResult>();
        log('Einstein AI Agent Authoring API v1.1 — Validation Suite');
        log(DIVIDER);

        Boolean useNamedUser = String.isBlank(cfg.consumerKey);
        StepResult authStep = new StepResult('1. Auth (' + (useNamedUser ? 'Named User JWT' : 'ECA client_credentials') + ')');
        EinsteinAuthoringApiService svc;
        try {
            if (useNamedUser) {
                svc = EinsteinAuthoringApiService.authenticateAsNamedUser(
                    String.isNotBlank(cfg.apiVersion) ? cfg.apiVersion : 'v1.1'
                );
            } else {
                EinsteinAuthoringApiService.AuthConfig authCfg = buildAuthConfig(cfg);
                svc = EinsteinAuthoringApiService.authenticate(authCfg);
            }
            authStep.passed = true;
            authStep.detail = 'Token acquired';
        } catch (Exception e) {
            authStep.detail = e.getMessage();
        }
        results.add(authStep);
        logStep(authStep);

        if (svc == null) {
            log('Cannot continue without a valid token. Aborting.');
            printSummary(results);
            return results;
        }

        // ── Step 2: Compile AgentScript ─────────────────────────────────────

        StepResult compileStep = new StepResult('2. Compile AgentScript');
        Object compiledDsl = null;
        try {
            String script = String.isNotBlank(cfg.agentScript)
                ? cfg.agentScript
                : getMinimalTestScript();
            EinsteinAuthoringApiService.CompileResult cr = svc.compileAgentScript(script);
            compileStep.httpStatus = cr.statusCode;
            if (cr.statusCode == 200 || cr.statusCode == 201) {
                compileStep.passed = 'success'.equalsIgnoreCase(cr.status);
                compileStep.detail = 'status=' + cr.status
                    + ', dslVersion=' + cr.dslVersion
                    + (cr.errors != null ? ', errors=' + JSON.serialize(cr.errors) : '');
                if (cr.compiledArtifact != null) {
                    compiledDsl = cr.compiledArtifact;
                }
            } else {
                compileStep.detail = 'HTTP ' + cr.statusCode + ': ' + truncate(cr.rawBody, 500);
            }
        } catch (Exception e) {
            compileStep.detail = e.getMessage();
        }
        results.add(compileStep);
        logStep(compileStep);

        // ── Step 3: Create Agent (optional — skipped by default) ────────────

        StepResult createStep = new StepResult('3. Create Agent');
        if (cfg.skipCreate == true) {
            createStep.detail = 'SKIPPED (set skipCreate=false to enable)';
            createStep.passed = true;
        } else if (compiledDsl == null) {
            createStep.detail = 'SKIPPED (no compiled DSL from step 2)';
        } else {
            try {
                EinsteinAuthoringApiService.AgentResult ar = svc.createAgent(compiledDsl);
                createStep.httpStatus = ar.statusCode;
                if (ar.statusCode == 200 || ar.statusCode == 201) {
                    createStep.passed = true;
                    createStep.detail = 'botId=' + ar.botId + ', botVersionId=' + ar.botVersionId;
                } else {
                    createStep.detail = 'HTTP ' + ar.statusCode + ': ' + truncate(ar.rawBody, 500);
                }
            } catch (Exception e) {
                createStep.detail = e.getMessage();
            }
        }
        results.add(createStep);
        logStep(createStep);

        // ── Step 4: Start Preview Session ───────────────────────────────────

        StepResult previewStep = new StepResult('4. Start Preview Session');
        String sessionId = null;
        if (compiledDsl == null) {
            previewStep.detail = 'SKIPPED (no compiled DSL from step 2)';
        } else {
            try {
                EinsteinAuthoringApiService.PreviewSessionRequest psr = new EinsteinAuthoringApiService.PreviewSessionRequest();
                psr.agentDefinition = compiledDsl;
                psr.enableSimulationMode = true;
                psr.externalSessionKey = generateSessionKey();
                psr.agentVersion = 'v1';
                psr.bypassUser = false;

                EinsteinAuthoringApiService.PreviewSessionResult pr = svc.startPreviewSession(psr);
                previewStep.httpStatus = pr.statusCode;
                if (pr.statusCode == 200 || pr.statusCode == 201) {
                    previewStep.passed = String.isNotBlank(pr.sessionId);
                    sessionId = pr.sessionId;
                    String greeting = '';
                    if (pr.messages != null && !pr.messages.isEmpty()) {
                        Map<String, Object> firstMsg = (Map<String, Object>) pr.messages[0];
                        greeting = (String) firstMsg.get('message');
                    }
                    previewStep.detail = 'sessionId=' + sessionId
                        + (String.isNotBlank(greeting) ? ', greeting="' + truncate(greeting, 80) + '"' : '');
                } else {
                    previewStep.detail = 'HTTP ' + pr.statusCode + ': ' + truncate(pr.rawBody, 500);
                }
            } catch (Exception e) {
                previewStep.detail = e.getMessage();
            }
        }
        results.add(previewStep);
        logStep(previewStep);

        // ── Step 5: Send Message ────────────────────────────────────────────

        StepResult msgStep = new StepResult('5. Send Message');
        if (String.isBlank(sessionId)) {
            msgStep.detail = 'SKIPPED (no active preview session)';
        } else {
            try {
                EinsteinAuthoringApiService.MessageResult mr = svc.sendMessage(
                    sessionId, 'Hello, can you help me?', 1
                );
                msgStep.httpStatus = mr.statusCode;
                if (mr.statusCode == 200 || mr.statusCode == 201) {
                    msgStep.passed = true;
                    String responsePreview = '';
                    if (mr.messages != null && !mr.messages.isEmpty()) {
                        Map<String, Object> firstMsg = (Map<String, Object>) mr.messages[0];
                        responsePreview = String.valueOf(firstMsg.get('message'));
                    }
                    msgStep.detail = 'messages=' + (mr.messages != null ? mr.messages.size() : 0)
                        + (String.isNotBlank(responsePreview) ? ', response="' + truncate(responsePreview, 100) + '"' : '');
                } else {
                    msgStep.detail = 'HTTP ' + mr.statusCode + ': ' + truncate(mr.rawBody, 500);
                }
            } catch (Exception e) {
                msgStep.detail = e.getMessage();
            }
        }
        results.add(msgStep);
        logStep(msgStep);

        // ── Step 6: Get Plan ────────────────────────────────────────────────

        StepResult planStep = new StepResult('6. Get Plan');
        if (String.isBlank(sessionId)) {
            planStep.detail = 'SKIPPED (no active preview session)';
        } else {
            try {
                EinsteinAuthoringApiService.PlanResult plr = svc.getPlan(sessionId, 'latest');
                planStep.httpStatus = plr.statusCode;
                if (plr.statusCode == 200) {
                    planStep.passed = true;
                    planStep.detail = 'type=' + plr.planType + ', intent=' + plr.intent + ', topic=' + plr.topic;
                } else if (plr.statusCode == 404) {
                    planStep.passed = true;
                    planStep.detail = 'No plan available (404) — expected for simulation mode';
                } else {
                    planStep.detail = 'HTTP ' + plr.statusCode + ': ' + truncate(plr.rawBody, 500);
                }
            } catch (Exception e) {
                planStep.detail = e.getMessage();
            }
        }
        results.add(planStep);
        logStep(planStep);

        // ── Step 7: End Preview Session (cleanup) ───────────────────────────

        StepResult endStep = new StepResult('7. End Preview Session');
        if (String.isBlank(sessionId)) {
            endStep.detail = 'SKIPPED (no session to end)';
        } else {
            try {
                Integer endStatus = svc.endPreviewSession(sessionId);
                endStep.httpStatus = endStatus;
                endStep.passed = (endStatus >= 200 && endStatus < 300) || endStatus == 404;
                endStep.detail = 'HTTP ' + endStatus;
            } catch (Exception e) {
                endStep.detail = e.getMessage();
            }
        }
        results.add(endStep);
        logStep(endStep);

        printSummary(results);
        return results;
    }

    /**
     * Quick connectivity check: only validates OAuth token acquisition.
     */
    public static StepResult validateAuth(ValidationConfig cfg) {
        StepResult step = new StepResult('OAuth Token (client_credentials)');
        try {
            EinsteinAuthoringApiService.AuthConfig authCfg = buildAuthConfig(cfg);
            Map<String, Object> tokenResp = EinsteinAuthoringApiService.getEcaToken(authCfg);
            step.passed = tokenResp.containsKey('access_token') && String.isNotBlank((String) tokenResp.get('access_token'));
            step.detail = step.passed
                ? 'Token acquired. api_instance_url=' + tokenResp.get('api_instance_url')
                    + ', instance_url=' + tokenResp.get('instance_url')
                    + ', keys=' + tokenResp.keySet()
                : 'Token response missing access_token: ' + JSON.serialize(tokenResp);
        } catch (Exception e) {
            step.detail = e.getMessage();
        }
        logStep(step);
        return step;
    }

    /**
     * Validates compile endpoint only — useful for iterating on script syntax.
     */
    public static StepResult validateCompile(ValidationConfig cfg, String agentScript) {
        StepResult step = new StepResult('Compile AgentScript');
        try {
            EinsteinAuthoringApiService.AuthConfig authCfg = buildAuthConfig(cfg);
            EinsteinAuthoringApiService svc = EinsteinAuthoringApiService.authenticate(authCfg);
            EinsteinAuthoringApiService.CompileResult cr = svc.compileAgentScript(agentScript);
            step.httpStatus = cr.statusCode;
            step.passed = (cr.statusCode == 200 || cr.statusCode == 201) && 'success'.equalsIgnoreCase(cr.status);
            step.detail = 'status=' + cr.status + ', dslVersion=' + cr.dslVersion;
            if (cr.errors != null) {
                step.detail += ', errors=' + JSON.serialize(cr.errors);
            }
            if (!step.passed && cr.statusCode != 200 && cr.statusCode != 201) {
                step.detail = 'HTTP ' + cr.statusCode + ': ' + truncate(cr.rawBody, 500);
            }
        } catch (Exception e) {
            step.detail = e.getMessage();
        }
        logStep(step);
        return step;
    }

    // ── Helpers ──────────────────────────────────────────────────────────────

    private static EinsteinAuthoringApiService.AuthConfig buildAuthConfig(ValidationConfig cfg) {
        EinsteinAuthoringApiService.AuthConfig authCfg = new EinsteinAuthoringApiService.AuthConfig();
        authCfg.consumerKey = cfg.consumerKey;
        authCfg.consumerSecret = cfg.consumerSecret;
        authCfg.orgId = cfg.orgId;
        authCfg.orgDomain = cfg.orgDomain;
        authCfg.apiBaseUrl = cfg.apiBaseUrl;
        authCfg.apiVersion = cfg.apiVersion;
        return authCfg;
    }

    private static String getMinimalTestScript() {
        return 'system:\n' +
            '  instructions: "You are a helpful AI assistant."\n' +
            '  messages:\n' +
            '    welcome: "Hi, how can I help you?"\n' +
            '    error: "Sorry, something went wrong."\n' +
            '\n' +
            'config:\n' +
            '  developer_name: "ValidationTestAgent"\n' +
            '  default_agent_user: "NEW AGENT USER"\n' +
            '  agent_label: "Validation Test Agent"\n' +
            '  description: "Minimal agent for API validation"\n' +
            '\n' +
            'start_agent topic_selector:\n' +
            '  label: "Topic Selector"\n' +
            '  description: "Route user to the right topic"\n' +
            '  reasoning:\n' +
            '    instructions: ->\n' +
            '      | Select the best matching topic.\n' +
            '    actions:\n' +
            '      go_to_greeting: @utils.transition to @topic.greeting\n' +
            '\n' +
            'topic greeting:\n' +
            '  label: "Greeting"\n' +
            '  description: "Handle greetings"\n' +
            '  reasoning:\n' +
            '    instructions: ->\n' +
            '      | Greet the user and ask how you can help.\n';
    }

    private static String generateSessionKey() {
        Blob b = Crypto.generateAesKey(128);
        return EncodingUtil.convertToHex(b).substring(0, 32);
    }

    private static String truncate(String value, Integer maxLen) {
        if (value == null) return '';
        return value.length() > maxLen ? value.substring(0, maxLen) + '...' : value;
    }

    private static void log(String message) {
        System.debug(LoggingLevel.INFO, message);
    }

    private static void logStep(StepResult step) {
        String icon = step.passed ? 'PASS' : 'FAIL';
        String httpInfo = step.httpStatus != null ? ' [HTTP ' + step.httpStatus + ']' : '';
        log('[' + icon + '] ' + step.step + httpInfo);
        if (String.isNotBlank(step.detail)) {
            log('       ' + step.detail);
        }
    }

    private static void printSummary(List<StepResult> results) {
        log(DIVIDER);
        Integer passed = 0;
        Integer failed = 0;
        Integer skipped = 0;
        for (StepResult r : results) {
            if (r.passed) {
                if (r.detail != null && r.detail.startsWith('SKIPPED')) {
                    skipped++;
                } else {
                    passed++;
                }
            } else {
                failed++;
            }
        }
        log('Summary: ' + passed + ' passed, ' + failed + ' failed, ' + skipped + ' skipped out of ' + results.size() + ' steps');

        if (failed > 0) {
            log('Failed steps:');
            for (StepResult r : results) {
                if (!r.passed) {
                    log('  - ' + r.step + ': ' + r.detail);
                }
            }
        }
        log(DIVIDER);
    }
}
