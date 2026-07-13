public with sharing class PIIDetectionService {

    private static final Map<String, String> PII_PATTERNS = new Map<String, String>{
        'SSN' => '\\b\\d{3}-\\d{2}-\\d{4}\\b',
        'Credit Card' => '\\b\\d{4}[\\s-]?\\d{4}[\\s-]?\\d{4}[\\s-]?\\d{4}\\b',
        'Email' => '\\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}\\b',
        'Phone' => '\\b(?:\\+?1[\\s.-]?)?\\(?\\d{3}\\)?[\\s.-]?\\d{3}[\\s.-]?\\d{4}\\b',
        'IP Address' => '\\b\\d{1,3}\\.\\d{1,3}\\.\\d{1,3}\\.\\d{1,3}\\b'
    };

    public static PIIScanResult scanText(String text) {
        PIIScanResult result = new PIIScanResult();
        result.detected = false;
        result.details = '';

        if (String.isBlank(text)) return result;

        List<String> detectedTypes = new List<String>();

        for (String piiType : PII_PATTERNS.keySet()) {
            Pattern p = Pattern.compile(PII_PATTERNS.get(piiType));
            Matcher m = p.matcher(text);
            if (m.find()) {
                detectedTypes.add(piiType);
            }
        }

        if (!detectedTypes.isEmpty()) {
            result.detected = true;
            result.details = String.join(detectedTypes, ', ');
        }

        return result;
    }

    public static String maskPII(String text) {
        if (String.isBlank(text)) return text;

        String masked = text;
        masked = masked.replaceAll('\\b\\d{3}-\\d{2}-\\d{4}\\b', 'XXX-XX-XXXX');
        masked = masked.replaceAll('\\b\\d{4}[\\s-]?\\d{4}[\\s-]?\\d{4}[\\s-]?(\\d{4})\\b', 'XXXX-XXXX-XXXX-$1');
        masked = masked.replaceAll(
            '\\b[A-Za-z0-9._%+-]+@([A-Za-z0-9.-]+\\.[A-Za-z]{2,})\\b', '****@$1'
        );
        masked = masked.replaceAll(
            '\\b(?:\\+?1[\\s.-]?)?\\(?\\d{3}\\)?[\\s.-]?\\d{3}[\\s.-]?(\\d{4})\\b', 'XXX-XXX-$1'
        );

        return masked;
    }

    public static List<PIIFinding> scanBulk(List<String> texts) {
        List<PIIFinding> findings = new List<PIIFinding>();
        for (Integer i = 0; i < texts.size(); i++) {
            PIIScanResult scan = scanText(texts[i]);
            if (scan.detected) {
                PIIFinding finding = new PIIFinding();
                finding.index = i;
                finding.types = scan.details;
                finding.maskedText = maskPII(texts[i]);
                findings.add(finding);
            }
        }
        return findings;
    }

    public class PIIScanResult {
        @AuraEnabled public Boolean detected;
        @AuraEnabled public String details;
    }

    public class PIIFinding {
        @AuraEnabled public Integer index;
        @AuraEnabled public String types;
        @AuraEnabled public String maskedText;
    }
}
