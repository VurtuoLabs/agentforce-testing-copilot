import { LightningElement, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getRecentRuns from '@salesforce/apex/AftcController.getRecentRuns';
import getTestResults from '@salesforce/apex/AftcController.getTestResults';
import getLLMConsensus from '@salesforce/apex/AftcController.getLLMConsensus';

export default class AftcMultiLlmReview extends LightningElement {
    runs = [];
    testResults = [];
    selectedRunId = '';
    selectedResultId = '';
    consensusData = null;
    evaluators = [];
    isLoading = false;

    @wire(getRecentRuns)
    wiredRuns({ data, error }) {
        if (data) {
            this.runs = data;
            if (data.length > 0 && !this.selectedRunId) {
                this.selectedRunId = data[0].Id;
                this.loadTestResults();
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

    get resultOptions() {
        return this.testResults.slice(0, 50).map(r => ({
            label: `${r.TestCase__r?.ExternalId__c || r.Name} - ${r.Status__c}`,
            value: r.Id
        }));
    }

    get hasRuns() { return this.runs.length > 0; }
    get hasResults() { return this.testResults.length > 0; }
    get hasEvaluators() { return this.evaluators.length > 0; }
    get hasConsensus() { return !!this.consensusData; }

    get passCount() {
        return this.evaluators.filter(e => e.verdict?.toUpperCase().includes('PASS')).length;
    }

    get totalEvaluators() {
        return this.evaluators.length;
    }

    get consensusLabel() {
        return `${this.passCount}/${this.totalEvaluators}`;
    }

    get avgConfidence() {
        if (!this.evaluators.length) return '0';
        const total = this.evaluators.reduce((s, e) => s + (e.confidence || 0), 0);
        return (total / this.evaluators.length).toFixed(1);
    }

    get disagreements() {
        const verdicts = this.evaluators.map(e => e.verdict?.toUpperCase().includes('PASS'));
        const passes = verdicts.filter(v => v).length;
        const fails = verdicts.filter(v => !v).length;
        return String(Math.min(passes, fails));
    }

    handleRunChange(event) {
        this.selectedRunId = event.detail.value;
        this.selectedResultId = '';
        this.consensusData = null;
        this.evaluators = [];
        this.loadTestResults();
    }

    handleResultChange(event) {
        this.selectedResultId = event.detail.value;
    }

    async loadTestResults() {
        if (!this.selectedRunId) return;
        try {
            this.testResults = await getTestResults({ testRunId: this.selectedRunId });
        } catch (error) {
            console.error('Failed to load test results', error);
            this.testResults = [];
        }
    }

    async handleRunEval() {
        if (!this.selectedResultId) {
            this.showToast('Error', 'Please select a test result to evaluate', 'error');
            return;
        }
        this.isLoading = true;
        try {
            this.consensusData = await getLLMConsensus({ testResultId: this.selectedResultId });
            if (this.consensusData && this.consensusData.evaluations) {
                this.evaluators = Object.entries(this.consensusData.evaluations).map(([name, eval_]) => {
                    const e = typeof eval_ === 'object' ? eval_ : {};
                    const confidence = e.confidence || 0;
                    return {
                        name,
                        avatar: name.substring(0, 2).toUpperCase(),
                        avatarStyle: `background:${this.getModelColor(name)}`,
                        confidence,
                        confClass: confidence >= 90 ? 'conf high' : confidence >= 75 ? 'conf medium' : 'conf low',
                        verdict: e.verdict || 'Unknown',
                        scoreEntries: this.buildScoreEntries(e.scores || {}),
                        headerStyle: ''
                    };
                });
            }
            this.showToast('Success', 'Multi-LLM evaluation completed', 'success');
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to run evaluation', 'error');
        } finally {
            this.isLoading = false;
        }
    }

    getModelColor(name) {
        const lower = name.toLowerCase();
        if (lower.includes('gpt')) return '#10b981';
        if (lower.includes('claude')) return '#6366f1';
        if (lower.includes('gemini')) return '#f59e0b';
        return '#3b82f6';
    }

    buildScoreEntries(scores) {
        return Object.entries(scores).map(([label, value]) => ({
            label,
            value: typeof value === 'number' ? value : 0,
            colorClass: typeof value === 'number' && value >= 85 ? 'score green' : 'score orange'
        }));
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
