public with sharing class CostTrackingService {

    private static final Decimal DEFAULT_INPUT_COST_PER_TOKEN = 0.00001;
    private static final Decimal DEFAULT_OUTPUT_COST_PER_TOKEN = 0.00003;

    public static AFTC_Cost_Record__c trackRunCost(Id testRunId) {
        AFTC_Test_Run__c run = [
            SELECT Id, TokensUsed__c, TotalCases__c, RunType__c,
                   PreviousRunId__c
            FROM AFTC_Test_Run__c
            WHERE Id = :testRunId WITH USER_MODE LIMIT 1
        ];

        Decimal inputCostRate = DEFAULT_INPUT_COST_PER_TOKEN;
        Decimal outputCostRate = DEFAULT_OUTPUT_COST_PER_TOKEN;

        List<AFTC_Config__mdt> configs = [
            SELECT CostPerInputToken__c, CostPerOutputToken__c
            FROM AFTC_Config__mdt
            WHERE Category__c = 'CostTracking' AND IsActive__c = true LIMIT 1
        ];
        if (!configs.isEmpty()) {
            if (configs[0].CostPerInputToken__c != null) inputCostRate = configs[0].CostPerInputToken__c;
            if (configs[0].CostPerOutputToken__c != null) outputCostRate = configs[0].CostPerOutputToken__c;
        }

        Decimal totalTokens = run.TokensUsed__c != null ? run.TokensUsed__c : estimateTokens(run.TotalCases__c);
        Decimal avgCostPerToken = (inputCostRate + outputCostRate) / 2;

        AFTC_Cost_Record__c cost = new AFTC_Cost_Record__c();
        cost.TestRun__c = testRunId;

        if (run.RunType__c == 'Smart' || run.RunType__c == 'Revalidation') {
            cost.SmartRunTokens__c = totalTokens;
            cost.SmartRunCost__c = totalTokens * avgCostPerToken;
            Decimal fullRunEstimate = estimateFullRunTokens(run);
            cost.FullRunTokens__c = fullRunEstimate;
            cost.FullRunCost__c = fullRunEstimate * avgCostPerToken;
            cost.Strategy__c = run.RunType__c == 'Revalidation' ? 'Revalidation (failing only)' : 'Smart regression';
        } else {
            cost.FullRunTokens__c = totalTokens;
            cost.FullRunCost__c = totalTokens * avgCostPerToken;
            cost.SmartRunTokens__c = estimateSmartRunTokens(totalTokens);
            cost.SmartRunCost__c = cost.SmartRunTokens__c * avgCostPerToken;
            cost.Strategy__c = 'Full run';
        }

        Database.insert(cost, AccessLevel.USER_MODE);

        run.EstimatedCost__c = cost.FullRunCost__c;
        Database.update(run, AccessLevel.USER_MODE);

        return cost;
    }

    private static Decimal estimateTokens(Decimal testCaseCount) {
        Decimal count = testCaseCount != null ? testCaseCount : 0;
        return count * 650;
    }

    private static Decimal estimateFullRunTokens(AFTC_Test_Run__c smartRun) {
        if (smartRun.PreviousRunId__c != null) {
            List<AFTC_Cost_Record__c> prevCosts = [
                SELECT FullRunTokens__c FROM AFTC_Cost_Record__c
                WHERE TestRun__c = :smartRun.PreviousRunId__c
                WITH USER_MODE LIMIT 1
            ];
            if (!prevCosts.isEmpty() && prevCosts[0].FullRunTokens__c != null) {
                return prevCosts[0].FullRunTokens__c;
            }
        }
        return estimateTokens(3600);
    }

    private static Decimal estimateSmartRunTokens(Decimal fullTokens) {
        return fullTokens * 0.242;
    }

    public static Map<String, Decimal> calculateSavings(Id testRunId) {
        List<AFTC_Cost_Record__c> costs = [
            SELECT FullRunTokens__c, SmartRunTokens__c, FullRunCost__c, SmartRunCost__c
            FROM AFTC_Cost_Record__c
            WHERE TestRun__c = :testRunId WITH USER_MODE LIMIT 1
        ];

        if (costs.isEmpty()) {
            return new Map<String, Decimal>{
                'tokensSaved' => 0, 'costSaved' => 0, 'percentageSaved' => 0
            };
        }

        AFTC_Cost_Record__c c = costs[0];
        Decimal tokensSaved = (c.FullRunTokens__c != null ? c.FullRunTokens__c : 0)
            - (c.SmartRunTokens__c != null ? c.SmartRunTokens__c : 0);
        Decimal costSaved = (c.FullRunCost__c != null ? c.FullRunCost__c : 0)
            - (c.SmartRunCost__c != null ? c.SmartRunCost__c : 0);
        Decimal pctSaved = c.FullRunCost__c != null && c.FullRunCost__c > 0
            ? (costSaved / c.FullRunCost__c) * 100 : 0;

        return new Map<String, Decimal>{
            'tokensSaved' => tokensSaved,
            'costSaved' => costSaved,
            'percentageSaved' => pctSaved.setScale(1)
        };
    }
}
