/**
 * Fetches conversation entries from MessagingSession via the Conversation Data API.
 * Used for MessagingSession/Conversation Replay mode: extract user/bot messages to create
 * test cases or compare against historical responses.
 *
 * Prerequisites:
 * - Enable Conversation Service APIs in Setup
 * - For api.salesforce.com: Configure External Client App with OAuth (Client Credentials or JWT)
 * - Session ID may work for same-org calls in some configurations
 */
public with sharing class ConversationDataService {

    private static final String CONV_DATA_API_BASE = 'https://api.salesforce.com/platform/engagement/v1.0';
    private static final String CONV_ENTRIES_PATH = '/conversation-entries';

    /**
     * Represents a single user/bot exchange (one turn) in a conversation.
     */
    public class ConversationTurn {
        @AuraEnabled public Integer turnNumber;
        @AuraEnabled public String userMessage;
        @AuraEnabled public String botResponse;
        @AuraEnabled public Datetime transcriptedTimestamp;
    }

    /**
     * Result of fetching conversation data for a MessagingSession.
     */
    public class FetchResult {
        @AuraEnabled public Boolean success;
        @AuraEnabled public String errorMessage;
        @AuraEnabled public List<ConversationTurn> turns;
        @AuraEnabled public String conversationIdentifier;
    }

    /**
     * Fetches conversation entries for a MessagingSession and parses user/bot message turns.
     * @param messagingSessionId Id of the MessagingSession record
     * @return FetchResult with turns (userMessage, botResponse) or error
     */
    public static FetchResult fetchConversationTurns(Id messagingSessionId) {
        FetchResult result = new FetchResult();
        result.turns = new List<ConversationTurn>();
        result.success = false;

        if (messagingSessionId == null) {
            result.errorMessage = 'MessagingSession Id is required';
            return result;
        }

        String convIdentifier;
        try {
            convIdentifier = getConversationIdentifier(messagingSessionId);
        } catch (Exception e) {
            result.errorMessage = 'Failed to get ConversationIdentifier: ' + e.getMessage();
            return result;
        }

        if (String.isBlank(convIdentifier)) {
            result.errorMessage = 'No ConversationIdentifier found for MessagingSession ' + messagingSessionId;
            return result;
        }

        result.conversationIdentifier = convIdentifier;

        try {
            List<Map<String, Object>> entries = callConversationDataApi(convIdentifier);
            result.turns = parseTurnsFromEntries(entries);
            result.success = true;
        } catch (Exception e) {
            result.errorMessage = 'Conversation Data API error: ' + e.getMessage();
        }

        return result;
    }

    /**
     * Queries MessagingSession for the Conversation.ConversationIdentifier.
     */
    public static String getConversationIdentifier(Id messagingSessionId) {
        List<SObject> rows;
        try {
            rows = Database.query(
                'SELECT Conversation.ConversationIdentifier FROM MessagingSession WHERE Id = :messagingSessionId WITH USER_MODE LIMIT 1'
            );
        } catch (QueryException e) {
            throw new AgentParserService.AftcException('MessagingSession query failed. Ensure Conversation relationship is available: ' + e.getMessage());
        }

        if (rows == null || rows.isEmpty()) {
            return null;
        }

        SObject ms = rows[0];
        SObject conv = ms.getSObject('Conversation');
        if (conv == null) {
            return null;
        }

        return (String) conv.get('ConversationIdentifier');
    }

    /**
     * Calls the Conversation Data API to fetch entries.
     * Uses session ID. If API returns 401/403, configure External Client App per docs.
     */
    private static List<Map<String, Object>> callConversationDataApi(String conversationIdentifier) {
        String url = CONV_DATA_API_BASE + CONV_ENTRIES_PATH
            + '?conversationIdentifier=' + EncodingUtil.urlEncode(conversationIdentifier, 'UTF-8');

        HttpRequest req = new HttpRequest();
        req.setEndpoint(url);
        req.setMethod('GET');
        req.setHeader('Authorization', 'Bearer ' + UserInfo.getSessionId());
        req.setHeader('Content-Type', 'application/json');
        req.setTimeout(120000);

        HttpResponse res = new Http().send(req);

        if (res.getStatusCode() != 200) {
            throw new AgentParserService.AftcException('Conversation Data API returned ' + res.getStatusCode() + ': ' + res.getStatus() + '. ' + res.getBody());
        }

        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
        List<Object> records = (List<Object>) body.get('records');
        if (records == null) {
            return new List<Map<String, Object>>();
        }

        List<Map<String, Object>> typed = new List<Map<String, Object>>();
        for (Object r : records) {
            typed.add((Map<String, Object>) r);
        }
        return typed;
    }

    /**
     * Parses API response entries into ConversationTurn list (user message + bot response pairs).
     * Filters by entry_type MESSAGE and extracts text from entry_payload.
     */
    private static List<ConversationTurn> parseTurnsFromEntries(List<Map<String, Object>> entries) {
        List<ConversationTurn> turns = new List<ConversationTurn>();
        String lastUserMessage = null;
        Integer turnNum = 0;

        for (Map<String, Object> entry : entries) {
            String entryType = (String) entry.get('entry_type');
            if (entryType == null || !'MESSAGE'.equalsIgnoreCase(entryType)) {
                continue;
            }

            String payloadStr = (String) entry.get('entry_payload');
            if (String.isBlank(payloadStr)) continue;

            Map<String, Object> payload;
            try {
                payload = (Map<String, Object>) JSON.deserializeUntyped(payloadStr);
            } catch (Exception e) {
                continue;
            }

            String text = extractMessageText(payload);
            if (String.isBlank(text)) continue;

            String senderRole = extractSenderRole(entry);

            if ('EndUser'.equalsIgnoreCase(senderRole) || 'USER'.equalsIgnoreCase(senderRole)) {
                lastUserMessage = text;
            } else if (lastUserMessage != null && ('Bot'.equalsIgnoreCase(senderRole) || 'AGENT'.equalsIgnoreCase(senderRole))) {
                turnNum++;
                ConversationTurn turn = new ConversationTurn();
                turn.turnNumber = turnNum;
                turn.userMessage = lastUserMessage;
                turn.botResponse = text;
                Object ts = entry.get('transcripted_timestamp');
                if (ts != null) {
                    try {
                        String tsStr = String.valueOf(ts).replace('T', ' ').replace('Z', '').substringBefore('.');
                        turn.transcriptedTimestamp = Datetime.valueOf(tsStr);
                    } catch (Exception ignored) { }
                }
                turns.add(turn);
                lastUserMessage = null;
            }
        }

        return turns;
    }

    private static String extractMessageText(Map<String, Object> payload) {
        if (payload == null) return null;
        Object text = payload.get('text');
        if (text != null) return String.valueOf(text);
        Object content = payload.get('content');
        if (content != null) return String.valueOf(content);
        List<Object> contentList = (List<Object>) payload.get('contentList');
        if (contentList != null && !contentList.isEmpty()) {
            Object first = contentList[0];
            if (first instanceof Map<String, Object>) {
                Map<String, Object> m = (Map<String, Object>) first;
                Object t = m.get('text');
                if (t != null) return String.valueOf(t);
            }
        }
        return null;
    }

    private static String extractSenderRole(Map<String, Object> entry) {
        Object sender = entry.get('sender');
        if (sender == null) return null;
        if (sender instanceof String) {
            Map<String, Object> m;
            try {
                m = (Map<String, Object>) JSON.deserializeUntyped((String) sender);
            } catch (Exception e) {
                return null;
            }
            return m != null ? (String) m.get('role') : null;
        }
        if (sender instanceof Map<String, Object>) {
            return (String) ((Map<String, Object>) sender).get('role');
        }
        return null;
    }
}
