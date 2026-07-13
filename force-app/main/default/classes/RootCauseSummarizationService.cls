/**
 * Summarizes long root cause analysis text for use in recommendation prompts.
 * Reduces prompt size to avoid LLM timeouts when RootCause__c is very large (e.g. 12k+ chars).
 */
public with sharing class RootCauseSummarizationService {

    /** Root cause longer than this is summarized via LLM. */
    private static final Integer SUMMARIZE_THRESHOLD_CHARS = 2000;
    /** Fallback truncation when summarization fails. */
    private static final Integer FALLBACK_TRUNCATE_CHARS = 1500;

    /**
     * Returns a concise version of rootCause for use in recommendation prompts.
     * If rootCause is short (<= SUMMARIZE_THRESHOLD_CHARS), returns as-is.
     * If long, calls LLM to summarize to ~300-500 chars. On failure, returns truncated text.
     * @param sessionId When set, logs step to test team UI via RecommendationStepLogger
     */
    public static String summarizeRootCause(String rootCause, String modelApiName, Id sessionId, Id testRunId) {
        if (String.isBlank(rootCause)) return rootCause;
        if (rootCause.length() <= SUMMARIZE_THRESHOLD_CHARS) return rootCause;

        if (sessionId != null && testRunId != null) {
            RecommendationStepLogger.log(sessionId, testRunId, 'Summarizing root cause',
                'Condensing root cause analysis (' + rootCause.length() + ' chars) for prompt');
        }

        String model = String.isNotBlank(modelApiName) ? modelApiName : 'sfdc_ai__DefaultGPT4Omni';
        String prompt = 'Summarize this root cause analysis in 2-4 concise sentences. '
            + 'Focus on: what is broken, why it happens, and what to fix. Keep under 500 characters.\n\n'
            + '--- ROOT CAUSE ---\n' + rootCause + '\n--- END ---\n\nProvide a concise summary.';

        try {
            aiplatform.ModelsAPI.createChatGenerations_Request request =
                new aiplatform.ModelsAPI.createChatGenerations_Request();
            aiplatform.ModelsAPI_ChatGenerationsRequest body =
                new aiplatform.ModelsAPI_ChatGenerationsRequest();
            List<aiplatform.ModelsAPI_ChatMessageRequest> messages =
                new List<aiplatform.ModelsAPI_ChatMessageRequest>();
            aiplatform.ModelsAPI_ChatMessageRequest msg =
                new aiplatform.ModelsAPI_ChatMessageRequest();
            msg.role = 'user';
            msg.content = prompt;
            messages.add(msg);
            body.messages = messages;
            request.body = body;
            request.modelName = model;

            aiplatform.ModelsAPI modelsAPI = new aiplatform.ModelsAPI();
            aiplatform.ModelsAPI.createChatGenerations_Response response =
                modelsAPI.createChatGenerations(request);
            if (response.Code200 != null && response.Code200.generationDetails != null
                    && response.Code200.generationDetails.generations != null
                    && !response.Code200.generationDetails.generations.isEmpty()) {
                String summary = response.Code200.generationDetails.generations[0].content.trim();
                if (String.isNotBlank(summary)) return summary;
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'RootCauseSummarizationService: ' + e.getMessage());
        }

        return rootCause.length() > FALLBACK_TRUNCATE_CHARS
            ? rootCause.substring(0, FALLBACK_TRUNCATE_CHARS) + '\n[...truncated]'
            : rootCause;
    }
}
