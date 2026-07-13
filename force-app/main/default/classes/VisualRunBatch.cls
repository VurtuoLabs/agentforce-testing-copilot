public with sharing class VisualRunBatch implements Database.Batchable<VisualRunBatch.VisualChunk>, Database.AllowsCallouts {

    private static final Integer CHUNK_SIZE = 5;

    private final Id testRunId;
    private final String channelUrl;
    private final Id suiteId;

    public VisualRunBatch(Id testRunId, String channelUrl, Id suiteId) {
        this.testRunId = testRunId;
        this.channelUrl = channelUrl;
        this.suiteId = suiteId;
    }

    public Iterable<VisualRunBatch.VisualChunk> start(Database.BatchableContext bc) {
        List<AFTC_Test_Case__c> all = [
            SELECT Id, ExternalId__c, Category__c, Subcategory__c,
                   InputUtterance__c, ExpectedTopic__c, ExpectedActions__c,
                   ExpectedOutcome__c, Severity__c, TestMode__c,
                   IsMultiTurn__c, TurnCount__c
            FROM AFTC_Test_Case__c
            WHERE TestSuite__c = :suiteId
            WITH USER_MODE
            ORDER BY Severity__c ASC
        ];
        Integer totalBatches = all.isEmpty() ? 0 : (Integer) Math.ceil((Decimal) all.size() / CHUNK_SIZE);
        List<VisualRunBatch.VisualChunk> chunks = new List<VisualRunBatch.VisualChunk>();
        for (Integer i = 0; i < all.size(); i += CHUNK_SIZE) {
            List<AFTC_Test_Case__c> chunkCases = new List<AFTC_Test_Case__c>();
            for (Integer j = i; j < Math.min(i + CHUNK_SIZE, all.size()); j++) {
                chunkCases.add(all[j]);
            }
            chunks.add(new VisualRunBatch.VisualChunk(chunks.size(), totalBatches, chunkCases));
        }
        return chunks;
    }

    public void execute(Database.BatchableContext bc, List<VisualRunBatch.VisualChunk> chunks) {
        if (chunks.isEmpty()) return;
        VisualRunBatch.VisualChunk chunk = chunks[0];
        VisualTestService.triggerVisualRun(testRunId, channelUrl, chunk.cases, chunk.batchIndex, chunk.totalBatches, suiteId);
    }

    public void finish(Database.BatchableContext bc) {
        // Run status is updated via callback when Heroku pushes results; no action here
    }

    public class VisualChunk {
        public Integer batchIndex;
        public Integer totalBatches;
        public List<AFTC_Test_Case__c> cases;

        public VisualChunk(Integer batchIndex, Integer totalBatches, List<AFTC_Test_Case__c> cases) {
            this.batchIndex = batchIndex;
            this.totalBatches = totalBatches;
            this.cases = cases;
        }
    }
}
