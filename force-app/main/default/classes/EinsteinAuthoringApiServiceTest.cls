@IsTest
private class EinsteinAuthoringApiServiceTest {

    private static final String FAKE_TOKEN = 'test_access_token_abc123';
    private static final String FAKE_ORG_ID = '00Dxx0000000000AAA';
    private static final String FAKE_INSTANCE = 'https://api.salesforce.com';
    private static final String FAKE_ORG_DOMAIN = 'https://myorg.my.salesforce.com';

    // ── OAuth ────────────────────────────────────────────────────────────────

    @IsTest
    static void testGetEcaToken_Success() {
        Test.setMock(HttpCalloutMock.class, new TokenSuccessMock());

        EinsteinAuthoringApiService.AuthConfig cfg = new EinsteinAuthoringApiService.AuthConfig();
        cfg.consumerKey = 'key123';
        cfg.consumerSecret = 'secret456';
        cfg.orgId = FAKE_ORG_ID;
        cfg.orgDomain = FAKE_ORG_DOMAIN;

        Test.startTest();
        Map<String, Object> resp = EinsteinAuthoringApiService.getEcaToken(cfg);
        Test.stopTest();

        System.assertEquals(FAKE_TOKEN, resp.get('access_token'), 'Should return access token');
        System.assertEquals(FAKE_INSTANCE, resp.get('api_instance_url'), 'Should return api_instance_url');
    }

    @IsTest
    static void testGetEcaToken_Failure() {
        Test.setMock(HttpCalloutMock.class, new TokenFailureMock());

        EinsteinAuthoringApiService.AuthConfig cfg = new EinsteinAuthoringApiService.AuthConfig();
        cfg.consumerKey = 'bad_key';
        cfg.consumerSecret = 'bad_secret';
        cfg.orgId = FAKE_ORG_ID;
        cfg.orgDomain = FAKE_ORG_DOMAIN;

        Boolean threw = false;
        Test.startTest();
        try {
            EinsteinAuthoringApiService.getEcaToken(cfg);
        } catch (EinsteinAuthoringApiService.AuthoringApiException e) {
            threw = true;
            System.assert(e.getMessage().contains('401'), 'Should mention status code');
        }
        Test.stopTest();

        System.assert(threw, 'Should throw on auth failure');
    }

    @IsTest
    static void testAuthenticate() {
        Test.setMock(HttpCalloutMock.class, new TokenSuccessMock());

        EinsteinAuthoringApiService.AuthConfig cfg = new EinsteinAuthoringApiService.AuthConfig();
        cfg.consumerKey = 'key';
        cfg.consumerSecret = 'secret';
        cfg.orgId = FAKE_ORG_ID;
        cfg.orgDomain = FAKE_ORG_DOMAIN;

        Test.startTest();
        EinsteinAuthoringApiService svc = EinsteinAuthoringApiService.authenticate(cfg);
        Test.stopTest();

        System.assertNotEquals(null, svc, 'Service should be created');
    }

    // ── Compile ──────────────────────────────────────────────────────────────

    @IsTest
    static void testCompileAgentScript_Success() {
        Test.setMock(HttpCalloutMock.class, new CompileSuccessMock());

        EinsteinAuthoringApiService svc = buildService();

        Test.startTest();
        EinsteinAuthoringApiService.CompileResult result = svc.compileAgentScript('agent Test {}');
        Test.stopTest();

        System.assertEquals(200, result.statusCode);
        System.assertEquals('success', result.status);
        System.assertNotEquals(null, result.compiledArtifact);
    }

    @IsTest
    static void testCompileAgentScript_ValidationError() {
        Test.setMock(HttpCalloutMock.class, new CompileErrorMock());

        EinsteinAuthoringApiService svc = buildService();

        Test.startTest();
        EinsteinAuthoringApiService.CompileResult result = svc.compileAgentScript('invalid script');
        Test.stopTest();

        System.assertEquals(200, result.statusCode);
        System.assertEquals('failure', result.status);
        System.assertNotEquals(null, result.errors);
    }

    // ── Create Agent ─────────────────────────────────────────────────────────

    @IsTest
    static void testCreateAgent() {
        Test.setMock(HttpCalloutMock.class, new CreateAgentMock());

        EinsteinAuthoringApiService svc = buildService();
        Map<String, Object> dsl = new Map<String, Object>{ 'name' => 'TestBot' };

        Test.startTest();
        EinsteinAuthoringApiService.AgentResult result = svc.createAgent(dsl);
        Test.stopTest();

        System.assertEquals(201, result.statusCode);
        System.assertEquals('bot123', result.botId);
        System.assertEquals('ver456', result.botVersionId);
    }

    // ── Create Version ───────────────────────────────────────────────────────

    @IsTest
    static void testCreateAgentVersion() {
        Test.setMock(HttpCalloutMock.class, new CreateVersionMock());

        EinsteinAuthoringApiService svc = buildService();
        Map<String, Object> dsl = new Map<String, Object>{ 'name' => 'TestBot' };

        Test.startTest();
        EinsteinAuthoringApiService.AgentResult result = svc.createAgentVersion('bot123', dsl, 'v2');
        Test.stopTest();

        System.assertEquals(201, result.statusCode);
        System.assertEquals('bot123', result.botId);
    }

    // ── Preview Session ──────────────────────────────────────────────────────

    @IsTest
    static void testStartPreviewSession() {
        Test.setMock(HttpCalloutMock.class, new PreviewSessionMock());

        EinsteinAuthoringApiService svc = buildService();
        EinsteinAuthoringApiService.PreviewSessionRequest psr = new EinsteinAuthoringApiService.PreviewSessionRequest();
        psr.agentDefinition = new Map<String, Object>{ 'name' => 'Test' };
        psr.enableSimulationMode = true;
        psr.externalSessionKey = 'test-key-123';
        psr.agentVersion = 'v1';
        psr.variables = new List<Map<String, Object>>{
            new Map<String, Object>{ 'name' => 'customerName', 'type' => 'Text', 'value' => 'John' }
        };

        Test.startTest();
        EinsteinAuthoringApiService.PreviewSessionResult result = svc.startPreviewSession(psr);
        Test.stopTest();

        System.assertEquals(200, result.statusCode);
        System.assertEquals('session-abc-123', result.sessionId);
        System.assertNotEquals(null, result.messages);
    }

    @IsTest
    static void testStartPreviewSession_WithAuthoring() {
        Test.setMock(HttpCalloutMock.class, new PreviewSessionMock());

        EinsteinAuthoringApiService svc = buildService();
        EinsteinAuthoringApiService.PreviewSessionRequest psr = new EinsteinAuthoringApiService.PreviewSessionRequest();
        psr.agentDefinition = new Map<String, Object>{ 'name' => 'Test' };
        psr.authoringBundleId = 'bundle-id';
        psr.authoringBundleVersionId = 'bundle-ver-id';

        Test.startTest();
        EinsteinAuthoringApiService.PreviewSessionResult result = svc.startPreviewSession(psr);
        Test.stopTest();

        System.assertEquals(200, result.statusCode);
    }

    // ── Send Message ─────────────────────────────────────────────────────────

    @IsTest
    static void testSendMessage() {
        Test.setMock(HttpCalloutMock.class, new SendMessageMock());

        EinsteinAuthoringApiService svc = buildService();

        Test.startTest();
        EinsteinAuthoringApiService.MessageResult result = svc.sendMessage('session-abc', 'Hello', 1);
        Test.stopTest();

        System.assertEquals(200, result.statusCode);
        System.assertNotEquals(null, result.messages);
        System.assert(!result.messages.isEmpty(), 'Should have messages');
    }

    @IsTest
    static void testSendMessage_WithVariables() {
        Test.setMock(HttpCalloutMock.class, new SendMessageMock());

        EinsteinAuthoringApiService svc = buildService();
        List<Map<String, Object>> vars = new List<Map<String, Object>>{
            new Map<String, Object>{ 'name' => 'customerId', 'type' => 'Text', 'value' => 'C-001' }
        };

        Test.startTest();
        EinsteinAuthoringApiService.MessageResult result = svc.sendMessage('session-abc', 'Help me', 2, vars);
        Test.stopTest();

        System.assertEquals(200, result.statusCode);
    }

    // ── Get Plan ─────────────────────────────────────────────────────────────

    @IsTest
    static void testGetPlan() {
        Test.setMock(HttpCalloutMock.class, new GetPlanMock());

        EinsteinAuthoringApiService svc = buildService();

        Test.startTest();
        EinsteinAuthoringApiService.PlanResult result = svc.getPlan('session-abc', 'plan-001');
        Test.stopTest();

        System.assertEquals(200, result.statusCode);
        System.assertEquals('PlanSuccessResponse', result.planType);
        System.assertEquals('order_inquiry', result.intent);
        System.assertEquals('OrderManagement', result.topic);
    }

    // ── End Session ──────────────────────────────────────────────────────────

    @IsTest
    static void testEndPreviewSession() {
        Test.setMock(HttpCalloutMock.class, new EndSessionMock());

        EinsteinAuthoringApiService svc = buildService();

        Test.startTest();
        Integer status = svc.endPreviewSession('session-abc');
        Test.stopTest();

        System.assert(status >= 200 && status < 300, 'Should return 2xx');
    }

    // ── Validator ────────────────────────────────────────────────────────────

    @IsTest
    static void testValidatorRun() {
        Test.setMock(HttpCalloutMock.class, new FullFlowMock());

        EinsteinAuthoringApiValidator.ValidationConfig cfg = new EinsteinAuthoringApiValidator.ValidationConfig();
        cfg.consumerKey = 'key';
        cfg.consumerSecret = 'secret';
        cfg.orgId = FAKE_ORG_ID;
        cfg.orgDomain = FAKE_ORG_DOMAIN;
        cfg.skipCreate = true;

        Test.startTest();
        List<EinsteinAuthoringApiValidator.StepResult> results = EinsteinAuthoringApiValidator.run(cfg);
        Test.stopTest();

        System.assert(!results.isEmpty(), 'Should have validation results');
        System.assert(results[0].passed, 'Auth step should pass');
    }

    @IsTest
    static void testValidatorAuthOnly() {
        Test.setMock(HttpCalloutMock.class, new TokenSuccessMock());

        EinsteinAuthoringApiValidator.ValidationConfig cfg = new EinsteinAuthoringApiValidator.ValidationConfig();
        cfg.consumerKey = 'key';
        cfg.consumerSecret = 'secret';
        cfg.orgId = FAKE_ORG_ID;
        cfg.orgDomain = FAKE_ORG_DOMAIN;

        Test.startTest();
        EinsteinAuthoringApiValidator.StepResult result = EinsteinAuthoringApiValidator.validateAuth(cfg);
        Test.stopTest();

        System.assert(result.passed, 'Auth-only validation should pass');
    }

    @IsTest
    static void testValidatorCompileOnly() {
        Test.setMock(HttpCalloutMock.class, new FullFlowMock());

        EinsteinAuthoringApiValidator.ValidationConfig cfg = new EinsteinAuthoringApiValidator.ValidationConfig();
        cfg.consumerKey = 'key';
        cfg.consumerSecret = 'secret';
        cfg.orgId = FAKE_ORG_ID;
        cfg.orgDomain = FAKE_ORG_DOMAIN;

        Test.startTest();
        EinsteinAuthoringApiValidator.StepResult result = EinsteinAuthoringApiValidator.validateCompile(cfg, 'agent Test {}');
        Test.stopTest();

        System.assert(result.passed, 'Compile validation should pass');
    }

    @IsTest
    static void testValidatorRun_AuthFails() {
        Test.setMock(HttpCalloutMock.class, new TokenFailureMock());

        EinsteinAuthoringApiValidator.ValidationConfig cfg = new EinsteinAuthoringApiValidator.ValidationConfig();
        cfg.consumerKey = 'bad';
        cfg.consumerSecret = 'bad';
        cfg.orgId = FAKE_ORG_ID;
        cfg.orgDomain = FAKE_ORG_DOMAIN;

        Test.startTest();
        List<EinsteinAuthoringApiValidator.StepResult> results = EinsteinAuthoringApiValidator.run(cfg);
        Test.stopTest();

        System.assert(!results[0].passed, 'Auth step should fail');
        System.assertEquals(1, results.size(), 'Should abort after auth failure');
    }

    // ── Helpers ──────────────────────────────────────────────────────────────

    private static EinsteinAuthoringApiService buildService() {
        return new EinsteinAuthoringApiService(FAKE_TOKEN, FAKE_INSTANCE, FAKE_ORG_ID, FAKE_ORG_DOMAIN);
    }

    // ── Mock classes ─────────────────────────────────────────────────────────

    private class TokenSuccessMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"access_token":"' + FAKE_TOKEN + '","api_instance_url":"' + FAKE_INSTANCE + '","token_type":"Bearer"}');
            return res;
        }
    }

    private class TokenFailureMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(401);
            res.setBody('{"error":"invalid_client","error_description":"client_id not found"}');
            return res;
        }
    }

    private class CompileSuccessMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"status":"success","compiledArtifact":{"name":"TestAgent","topics":[]},"dslVersion":"1.0.1","errors":[],"syntacticMap":{"blocks":[]}}');
            return res;
        }
    }

    private class CompileErrorMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"status":"failure","compiledArtifact":null,"errors":[{"errorType":"SyntaxError","description":"Unexpected token","lineStart":1,"lineEnd":1,"colStart":1,"colEnd":10}]}');
            return res;
        }
    }

    private class CreateAgentMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(201);
            res.setBody('{"botId":"bot123","botVersionId":"ver456"}');
            return res;
        }
    }

    private class CreateVersionMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(201);
            res.setBody('{"botId":"bot123","botVersionId":"ver789"}');
            return res;
        }
    }

    private class PreviewSessionMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"sessionId":"session-abc-123","_links":{"messages":{"href":"https://api.salesforce.com/sessions/session-abc-123/messages"}},"messages":[{"type":"Inform","id":"msg-001","isContentSafe":true,"message":"Hi, how can I help?","result":[],"citedReferences":[]}]}');
            return res;
        }
    }

    private class SendMessageMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"messages":[{"id":"msg-002","type":"Inform","isContentSafe":true,"message":"Hello! How can I help you today?","result":[],"citedReferences":[]}]}');
            return res;
        }
    }

    private class GetPlanMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"type":"PlanSuccessResponse","planId":"plan-001","sessionId":"session-abc","intent":"order_inquiry","topic":"OrderManagement","plan":{"steps":[]}}');
            return res;
        }
    }

    private class EndSessionMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(204);
            res.setBody('');
            return res;
        }
    }

    /**
     * Routes requests to the right mock based on endpoint path.
     * Used by the full Validator flow test.
     */
    private class FullFlowMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            String endpoint = req.getEndpoint();
            String method = req.getMethod();

            if (endpoint.contains('/services/oauth2/token')) {
                return new TokenSuccessMock().respond(req);
            }
            if (endpoint.contains('/authoring/scripts')) {
                return new CompileSuccessMock().respond(req);
            }
            if (endpoint.contains('/authoring/agents') && !endpoint.contains('/versions')) {
                return new CreateAgentMock().respond(req);
            }
            if (endpoint.contains('/versions')) {
                return new CreateVersionMock().respond(req);
            }
            if (endpoint.contains('/preview/sessions') && !endpoint.contains('/messages') && !endpoint.contains('/plans')) {
                if ('DELETE'.equals(method)) {
                    return new EndSessionMock().respond(req);
                }
                return new PreviewSessionMock().respond(req);
            }
            if (endpoint.contains('/messages')) {
                return new SendMessageMock().respond(req);
            }
            if (endpoint.contains('/plans')) {
                return new GetPlanMock().respond(req);
            }

            HttpResponse res = new HttpResponse();
            res.setStatusCode(404);
            res.setBody('{"error":"Mock not found for: ' + endpoint + '"}');
            return res;
        }
    }
}
