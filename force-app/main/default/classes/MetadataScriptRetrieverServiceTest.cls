@IsTest
private class MetadataScriptRetrieverServiceTest {

    @IsTest
    static void testRetrieveScriptViaMetadataApiBlankInput() {
        String result = MetadataScriptRetrieverService.retrieveScriptViaMetadataApi('');
        System.assertEquals('', result);
        result = MetadataScriptRetrieverService.retrieveScriptViaMetadataApi(null);
        System.assertEquals('', result);
    }

    @IsTest
    static void testRetrieveScriptViaMetadataApiInTestContext() {
        String result = MetadataScriptRetrieverService.retrieveScriptViaMetadataApi('TestAgent');
        System.assertEquals('', result, 'Returns empty in test context to avoid callouts');
    }

    @IsTest
    static void testStartRetrieveAndScheduleDeferredPollInTestContext() {
        AFTC_Agent__c agent = new AFTC_Agent__c(Name = 'Test', ApiName__c = 'Test_Agent', MetadataJSON__c = '{}');
        insert agent;
        Boolean scheduled = MetadataScriptRetrieverService.startRetrieveAndScheduleDeferredPoll('TestAgent', agent.Id);
        System.assertEquals(false, scheduled, 'Returns false in test context to avoid callouts');
    }

    @IsTest
    static void testPollOnceAndExtractInTestContext() {
        MetadataScriptRetrieverService.PollResult pr = MetadataScriptRetrieverService.pollOnceAndExtract('fake-async-id');
        System.assertEquals(true, pr.done, 'Returns done=true in test context');
        System.assertEquals('', pr.script);
    }
}
