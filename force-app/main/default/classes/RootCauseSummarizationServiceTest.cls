@IsTest
private class RootCauseSummarizationServiceTest {

    @IsTest
    static void testSummarizeRootCauseBlank() {
        Test.startTest();
        String resultNull = RootCauseSummarizationService.summarizeRootCause(null, null, null, null);
        String resultEmpty = RootCauseSummarizationService.summarizeRootCause('', null, null, null);
        Test.stopTest();
        System.assertEquals(null, resultNull);
        System.assertEquals('', resultEmpty);
    }

    @IsTest
    static void testSummarizeRootCauseShort() {
        String shortRootCause = 'The agent fails to route to Lead_Management topic.';
        Test.startTest();
        String result = RootCauseSummarizationService.summarizeRootCause(shortRootCause, null, null, null);
        Test.stopTest();
        System.assertEquals(shortRootCause, result);
    }

    @IsTest
    static void testSummarizeRootCauseLong() {
        String longRootCause = 'A'.repeat(2500);
        Test.startTest();
        String result = RootCauseSummarizationService.summarizeRootCause(longRootCause, null, null, null);
        Test.stopTest();
        // In test context LLM may fail; method returns summarized or fallback truncated
        System.assertNotEquals(null, result);
        System.assert(result.length() <= 1600, 'Should be summarized or truncated');
    }
}
