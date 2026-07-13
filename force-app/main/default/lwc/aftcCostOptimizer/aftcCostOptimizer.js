import { LightningElement, wire } from 'lwc';
import getRecentRuns from '@salesforce/apex/AftcController.getRecentRuns';
import getCostSavings from '@salesforce/apex/AftcController.getCostSavings';

export default class AftcCostOptimizer extends LightningElement {
    runs = [];
    selectedRunId = '';
    costData = null;
    isLoading = false;

    strategies = [
        { name: 'Delta Testing', desc: 'Only test changed topics/actions since last run', reduction: '60-70%' },
        { name: 'Risk-Based Priority', desc: 'Run critical tests first, skip low-risk stable tests', reduction: '40-50%' },
        { name: 'Cached Responses', desc: 'Cache deterministic test results for unchanged configs', reduction: '30-40%' },
        { name: 'Batch API Calls', desc: 'Group tests by topic for efficient session reuse', reduction: '20-30%' },
        { name: 'Progressive Testing', desc: 'Stop early if failure rate exceeds threshold', reduction: '15-25%' },
        { name: 'Embedding Similarity', desc: 'Deduplicate semantically similar test cases', reduction: '10-20%' }
    ];

    @wire(getRecentRuns)
    wiredRuns({ data, error }) {
        if (data) {
            this.runs = data;
            if (data.length > 0 && !this.selectedRunId) {
                this.selectedRunId = data[0].Id;
                this.loadCostData();
            }
        } else if (error) {
            console.error('Failed to load runs', error);
        }
    }

    get runOptions() {
        return this.runs.map(r => ({
            label: `${r.Name} - ${r.Status__c}`,
            value: r.Id
        }));
    }

    get hasRuns() {
        return this.runs && this.runs.length > 0;
    }

    get costSaved() {
        if (!this.costData) return '$0.00';
        return '$' + (this.costData.costSaved || 0).toFixed(2);
    }

    get tokensSaved() {
        if (!this.costData) return '0';
        const tokens = this.costData.tokensSaved || 0;
        return tokens >= 1000000 ? (tokens / 1000000).toFixed(1) + 'M' :
               tokens >= 1000 ? (tokens / 1000).toFixed(0) + 'K' : String(tokens);
    }

    get percentageSaved() {
        if (!this.costData) return '0%';
        return (this.costData.percentageSaved || 0) + '%';
    }

    get selectedRun() {
        return this.runs.find(r => r.Id === this.selectedRunId);
    }

    get fullRunCost() {
        if (!this.selectedRun) return '$0.00';
        return '$' + (this.selectedRun.EstimatedCost__c || 0).toFixed(2);
    }

    get fullRunDetail() {
        const run = this.selectedRun;
        if (!run) return '';
        return `${run.TotalCases__c || 0} tests · ${run.TokensUsed__c || 0} tokens`;
    }

    get smartRunCost() {
        if (!this.costData || !this.selectedRun) return '$0.00';
        const full = this.selectedRun.EstimatedCost__c || 0;
        const saved = this.costData.costSaved || 0;
        return '$' + (full - saved).toFixed(2);
    }

    handleRunChange(event) {
        this.selectedRunId = event.detail.value;
        this.loadCostData();
    }

    async loadCostData() {
        if (!this.selectedRunId) return;
        this.isLoading = true;
        try {
            this.costData = await getCostSavings({ testRunId: this.selectedRunId });
        } catch (error) {
            console.error('Failed to load cost data', error);
            this.costData = null;
        } finally {
            this.isLoading = false;
        }
    }
}
