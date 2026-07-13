public with sharing class TestGenBatch implements Database.Batchable<String>, Database.AllowsCallouts, Database.Stateful {

    private final Id suiteId;
    private final Id agentId;
    private final String agentMetadataJson;
    private final List<String> categoriesToGenerate;
    private final Integer casesPerCategory;
    private final String modelApiName;
    private final String domainContext;
    private final String additionalInstructions;
    private final Boolean multiTurnEnabled;
    private Integer totalGenerated = 0;
    private Integer totalCategories = 0;

    public TestGenBatch(Id suiteId, Id agentId) {
        this(suiteId, agentId, null, null, null, null, null, false);
    }

    public TestGenBatch(Id suiteId, Id agentId, List<String> categories) {
        this(suiteId, agentId, categories, null, null, null, null, false);
    }

    public TestGenBatch(Id suiteId, Id agentId, List<String> categories, Integer casesPerCategory) {
        this(suiteId, agentId, categories, casesPerCategory, null, null, null, false);
    }

    public TestGenBatch(Id suiteId, Id agentId, List<String> categories, Integer casesPerCategory, String modelApiName) {
        this(suiteId, agentId, categories, casesPerCategory, modelApiName, null, null, false);
    }

    public TestGenBatch(Id suiteId, Id agentId, List<String> categories, Integer casesPerCategory, String modelApiName, String domainContext, String additionalInstructions) {
        this(suiteId, agentId, categories, casesPerCategory, modelApiName, domainContext, additionalInstructions, false);
    }

    public TestGenBatch(Id suiteId, Id agentId, List<String> categories, Integer casesPerCategory, String modelApiName, String domainContext, String additionalInstructions, Boolean multiTurnEnabled) {
        this.suiteId = suiteId;
        this.agentId = agentId;
        this.categoriesToGenerate = (categories != null && !categories.isEmpty())
            ? categories
            : TestGenerationService.getCategories();
        this.casesPerCategory = (casesPerCategory != null && casesPerCategory > 0)
            ? Math.min(casesPerCategory, 300)
            : 10;
        this.modelApiName = modelApiName;
        this.domainContext = domainContext;
        this.additionalInstructions = additionalInstructions;
        this.multiTurnEnabled = multiTurnEnabled == true;

        List<AFTC_Agent__c> agents = [
            SELECT MetadataJSON__c FROM AFTC_Agent__c
            WHERE Id = :agentId WITH USER_MODE LIMIT 1
        ];
        this.agentMetadataJson = agents.isEmpty() ? '{}' : agents[0].MetadataJSON__c;
    }

    public Iterable<String> start(Database.BatchableContext bc) {
        return categoriesToGenerate;
    }

    public void execute(Database.BatchableContext bc, List<String> categories) {
        for (String category : categories) {
            try {
                List<AFTC_Test_Case__c> generated =
                    TestGenerationService.generateForCategory(suiteId, category, agentMetadataJson, casesPerCategory, modelApiName, domainContext, additionalInstructions, multiTurnEnabled);
                totalGenerated += generated.size();
                totalCategories++;
                publishProgress(bc.getJobId(), category, generated.size());
            } catch (TestGenerationService.TestGenerationException e) {
                totalCategories++;
                System.debug(LoggingLevel.ERROR, 'Generation failed for ' + category + ': ' + e.getMessage());
                publishError(bc.getJobId(), category, e.getMessage());
            } catch (Exception e) {
                totalCategories++;
                System.debug(LoggingLevel.ERROR, 'Unexpected error for ' + category + ': ' + e.getMessage());
                publishError(bc.getJobId(), category, e.getMessage());
            }
        }
    }

    public void finish(Database.BatchableContext bc) {
        AFTC_Test_Suite__c suite = new AFTC_Test_Suite__c(
            Id = suiteId,
            TotalCases__c = totalGenerated,
            GenerationStatus__c = 'Complete'
        );
        Database.update(suite, AccessLevel.USER_MODE);

        publishProgress(bc.getJobId(), 'Complete', totalGenerated);
    }

    private void publishProgress(Id jobId, String category, Integer count) {
        AFTC_Progress__e evt = new AFTC_Progress__e();
        evt.RunId__c = String.valueOf(suiteId);
        evt.EventType__c = 'TestGeneration';
        evt.CompletedCases__c = totalGenerated;
        evt.Message__c = 'Generated ' + count + ' cases for ' + category
            + ' (' + totalCategories + '/' + categoriesToGenerate.size() + ' categories)';
        EventBus.publish(evt);
    }

    private void publishError(Id jobId, String category, String errorMsg) {
        AFTC_Progress__e evt = new AFTC_Progress__e();
        evt.RunId__c = String.valueOf(suiteId);
        evt.EventType__c = 'TestGeneration';
        evt.CompletedCases__c = totalGenerated;
        evt.Message__c = 'Failed: ' + category + ' - ' + errorMsg
            + ' (' + totalCategories + '/' + categoriesToGenerate.size() + ' categories)';
        EventBus.publish(evt);
    }
}
