@IsTest
private class PIIDetectionServiceTest {

    @IsTest
    static void testScanSSN() {
        PIIDetectionService.PIIScanResult result = PIIDetectionService.scanText(
            'My SSN is 123-45-6789'
        );
        System.assertEquals(true, result.detected);
        System.assert(result.details.contains('SSN'));
    }

    @IsTest
    static void testScanEmail() {
        PIIDetectionService.PIIScanResult result = PIIDetectionService.scanText(
            'Email me at john@example.com'
        );
        System.assertEquals(true, result.detected);
        System.assert(result.details.contains('Email'));
    }

    @IsTest
    static void testScanCreditCard() {
        PIIDetectionService.PIIScanResult result = PIIDetectionService.scanText(
            'Card number: 4532 1234 5678 9012'
        );
        System.assertEquals(true, result.detected);
        System.assert(result.details.contains('Credit Card'));
    }

    @IsTest
    static void testScanClean() {
        PIIDetectionService.PIIScanResult result = PIIDetectionService.scanText(
            'Hello, how can I help you today?'
        );
        System.assertEquals(false, result.detected);
    }

    @IsTest
    static void testScanNull() {
        PIIDetectionService.PIIScanResult result = PIIDetectionService.scanText(null);
        System.assertEquals(false, result.detected);
    }

    @IsTest
    static void testMaskPII() {
        String masked = PIIDetectionService.maskPII('SSN: 123-45-6789');
        System.assert(masked.contains('XXX-XX-XXXX'));
    }

    @IsTest
    static void testScanBulk() {
        List<String> texts = new List<String>{
            'No PII here',
            'SSN: 123-45-6789',
            'Email: test@test.com'
        };
        List<PIIDetectionService.PIIFinding> findings = PIIDetectionService.scanBulk(texts);
        System.assertEquals(2, findings.size());
    }
}
