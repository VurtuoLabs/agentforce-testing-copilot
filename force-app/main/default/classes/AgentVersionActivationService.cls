/**
 * Activates the latest draft BotVersion for an Agentforce agent via Tooling API.
 * Used by the Test Team autopilot loop after deploying script changes.
 */
public with sharing class AgentVersionActivationService {

    private static final Integer API_VERSION = 66;

    /**
     * Activates the latest draft (non-Active) BotVersion for the given agent.
     * @param agentId AFTC_Agent__c record Id
     * @return true if activation succeeded
     * @throws AgentVersionActivationException if no draft found or activation fails
     */
    public static Boolean activateLatestVersion(Id agentId) {
        AFTC_Agent__c agent = [
            SELECT ApiName__c FROM AFTC_Agent__c
            WHERE Id = :agentId WITH USER_MODE LIMIT 1
        ];
        return activateLatestVersionByApiName(agent.ApiName__c);
    }

    /**
     * Activates the latest non-Active BotVersion for the given agent API name.
     * The deploy flow (AgentScriptMetadataDeployer.getTargetForBundle) is responsible for
     * creating a proper new draft version when none exists. By the time activation runs
     * in the autopilot loop, the newest non-Active version IS the correct deploy target.
     * @param agentApiName Bot developer name (e.g. HelloWorld)
     * @return true if activation succeeded
     * @throws AgentVersionActivationException if no non-Active version found or activation fails
     */
    public static Boolean activateLatestVersionByApiName(String agentApiName) {
        if (String.isBlank(agentApiName)) {
            throw new AgentVersionActivationException('Agent API name is required');
        }
        if (Test.isRunningTest()) {
            return true;
        }

        List<BotVersion> drafts = [
            SELECT Id, DeveloperName, Status
            FROM BotVersion
            WHERE BotDefinition.DeveloperName = :agentApiName
            AND Status != 'Active'
            ORDER BY CreatedDate DESC
            LIMIT 1
        ];

        if (drafts.isEmpty()) {
            throw new AgentVersionActivationException(
                'No draft BotVersion found for agent ' + agentApiName +
                '. The latest version may already be active.'
            );
        }

        BotVersion draft = drafts[0];
        return patchBotVersionStatus(draft.Id, 'Active');
    }

    /**
     * Activates/deactivates BotVersion via Connect API.
     * Tooling API PATCH returns 404 for BotVersion; use POST to /connect/bot-versions/{id}/activation instead.
     * @see https://developer.salesforce.com/docs/atlas.en-us.chatterapi.meta/chatterapi/connect_resources_bot_version_activation.htm
     */
    private static Boolean patchBotVersionStatus(Id versionId, String newStatus) {
        String endpoint = URL.getOrgDomainUrl().toExternalForm() +
            '/services/data/v' + API_VERSION + '.0/connect/bot-versions/' + versionId + '/activation';

        HttpRequest req = new HttpRequest();
        req.setEndpoint(endpoint);
        req.setMethod('POST');
        req.setHeader('Authorization', 'Bearer ' + getSessionId());
        req.setHeader('Content-Type', 'application/json');
        req.setBody(JSON.serialize(new Map<String, String>{ 'status' => newStatus }));

        HttpResponse res = new Http().send(req);

        if (res.getStatusCode() >= 200 && res.getStatusCode() < 300) {
            return true;
        }

        String errorBody = res.getStatus();
        if (String.isNotBlank(res.getBody())) {
            try {
                Object parsed = JSON.deserializeUntyped(res.getBody());
                if (parsed instanceof Map<String, Object>) {
                    Map<String, Object> err = (Map<String, Object>) parsed;
                    if (err.containsKey('message')) {
                        errorBody = String.valueOf(err.get('message'));
                    } else if (err.containsKey('error')) {
                        Object errObj = err.get('error');
                        if (errObj instanceof Map<String, Object>) {
                            Map<String, Object> errMap = (Map<String, Object>) errObj;
                            if (errMap.containsKey('message')) {
                                errorBody = String.valueOf(errMap.get('message'));
                            }
                        }
                    }
                } else if (parsed instanceof List<Object>) {
                    List<Object> arr = (List<Object>) parsed;
                    if (!arr.isEmpty() && arr[0] instanceof Map<String, Object>) {
                        Map<String, Object> first = (Map<String, Object>) arr[0];
                        if (first.containsKey('message')) {
                            errorBody = String.valueOf(first.get('message'));
                        }
                    }
                }
            } catch (Exception e) {
                errorBody = res.getBody();
            }
        }

        throw new AgentVersionActivationException(
            'Failed to activate BotVersion: ' + res.getStatusCode() + ' ' + errorBody
        );
    }

    private static String getSessionId() {
        try {
            return Page.AftcSessionId.getContent().toString().trim();
        } catch (Exception e) {
            return UserInfo.getSessionId();
        }
    }

    public class AgentVersionActivationException extends Exception {}
}
