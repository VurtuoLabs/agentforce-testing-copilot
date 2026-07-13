import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import getTestSuites from '@salesforce/apex/AftcController.getTestSuites';
import getRunsByAgent from '@salesforce/apex/AftcController.getRunsByAgent';
import getTestResults from '@salesforce/apex/AftcController.getTestResults';
import startLLMJudgeTestSuite from '@salesforce/apex/AftcController.startLLMJudgeTestSuite';
import getModelOptions from '@salesforce/apex/AftcController.getModelOptions';

export default class AftcLlmJudge extends LightningElement {
    @api agentId;

    suites = [];
    runs = [];
    testResults = [];
    selectedSuiteId = '';
    selectedRunId = '';

    modelOptions = [];
    selectedAnalyzerModels = [];
    selectedJudgeModel = 'sfdc_ai__DefaultGPT4Omni';
    isRunning = false;
    isRefreshing = false;
    _wiredTestResults;
    _wiredRuns;

    @wire(getModelOptions)
    wiredModelOptions({ data }) {
        this.modelOptions = data || [];
    }

    get effectiveId() {
        return this.agentId;
    }

    get judgeModelOptions() {
        return this.modelOptions;
    }

    get analyzerOptions() {
        return this.modelOptions;
    }

    get suiteOptions() {
        return this.suites.map(s => ({
            label: `${s.Name} (${s.TotalCases__c || 0} cases)`,
            value: s.Id
        }));
    }

    get runOptions() {
        return this.runs.filter(r => r.RunType__c === 'LLMJudge').map(r => ({
            label: `${r.Name} - ${r.Status__c} (${r.PassRate__c || 0}% pass, ${r.FailedCount__c || 0} failed)`,
            value: r.Id
        }));
    }

    get hasSuites() {
        return this.suites && this.suites.length > 0;
    }

    get hasRuns() {
        return this.runOptions && this.runOptions.length > 0;
    }

    get hasTestResults() {
        return this.testResults && this.testResults.length > 0;
    }

    get runButtonDisabled() {
        return this.isRunning || !this.selectedSuiteId || this.selectedAnalyzerModels.length === 0;
    }

    get selectedSuiteCaseCount() {
        if (!this.selectedSuiteId) return 0;
        const suite = this.suites.find(s => s.Id === this.selectedSuiteId);
        return suite ? (suite.TotalCases__c || 0) : 0;
    }

    get estimatedCallouts() {
        const analyzerCount = this.selectedAnalyzerModels.length;
        const caseCount = this.selectedSuiteCaseCount;
        if (!analyzerCount || !caseCount) return 0;
        const evalCalls = analyzerCount * caseCount;
        const judgeCalls = caseCount;
        return caseCount + evalCalls + judgeCalls;
    }

    get showCostEstimate() {
        return this.selectedAnalyzerModels.length > 0 && this.selectedSuiteId;
    }

    get costEstimateText() {
        const n = this.selectedAnalyzerModels.length;
        const total = this.estimatedCallouts;
        return `~${total} LLM calls (${n} analyzer${n > 1 ? 's' : ''} + 1 judge per test case)`;
    }

    get testResultsList() {
        return this.testResults.map(r => ({
            id: r.Id,
            externalId: r.TestCase__r?.ExternalId__c || '',
            category: r.TestCase__r?.Category__c || '',
            input: r.TestCase__r?.InputUtterance__c || '',
            status: r.Status__c || '',
            judgeConfidence: r.JudgeConfidence__c != null ? String(r.JudgeConfidence__c) : '',
            avgConfidence: r.AverageConfidence__c != null ? String(Number(r.AverageConfidence__c).toFixed(1)) : '',
            evaluationReasoning: r.EvaluationReasoning__c || '',
            judgeReasoning: r.JudgeReasoning__c || '',
            judgeComment: r.JudgeComment__c || '',
            statusBadge: r.Status__c === 'Pass' ? 'pass' : r.Status__c === 'Fail' ? 'fail' : 'pending'
        }));
    }

    get testResultColumns() {
        return [
            { label: 'Case', fieldName: 'externalId', type: 'text', initialWidth: 100 },
            { label: 'Category', fieldName: 'category', type: 'text', initialWidth: 120 },
            { label: 'Input', fieldName: 'input', type: 'text', wrapText: true },
            { label: 'Status', fieldName: 'status', type: 'text', initialWidth: 90 },
            { label: 'Judge Conf.', fieldName: 'judgeConfidence', type: 'text', initialWidth: 90 },
            { label: 'Avg Conf.', fieldName: 'avgConfidence', type: 'text', initialWidth: 90 },
            { label: 'Why Pass/Fail', fieldName: 'evaluationReasoning', type: 'text', wrapText: true },
            { label: 'Judge Comment', fieldName: 'judgeComment', type: 'text', wrapText: true },
            { label: 'Judge Selection Reason', fieldName: 'judgeReasoning', type: 'text', wrapText: true }
        ];
    }

    get passedCount() {
        return this.testResults.filter(r => r.Status__c === 'Pass').length;
    }

    get failedCount() {
        return this.testResults.filter(r => r.Status__c === 'Fail').length;
    }

    @wire(getTestSuites, { agentId: '$effectiveId' })
    wiredSuites({ data, error }) {
        if (data) {
            this.suites = data;
            if (data.length > 0 && !this.selectedSuiteId) {
                this.selectedSuiteId = data[0].Id;
            }
        } else if (error) {
            console.error('Failed to load suites', error);
        }
    }

    @wire(getRunsByAgent, { agentId: '$effectiveId' })
    wiredRuns(result) {
        this._wiredRuns = result;
        if (result.data) {
            this.runs = result.data;
        } else if (result.error) {
            this.runs = [];
        }
    }

    @wire(getTestResults, { testRunId: '$selectedRunId' })
    wiredTestResults(result) {
        this._wiredTestResults = result;
        if (result.data) {
            this.testResults = result.data;
        } else if (result.error) {
            this.testResults = [];
        }
    }

    async handleRefresh() {
        if (!this._wiredRuns && !this._wiredTestResults) return;
        this.isRefreshing = true;
        try {
            const promises = [];
            if (this._wiredRuns) promises.push(refreshApex(this._wiredRuns));
            if (this._wiredTestResults) promises.push(refreshApex(this._wiredTestResults));
            await Promise.all(promises);
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to refresh', 'error');
        } finally {
            this.isRefreshing = false;
        }
    }

    handleSuiteChange(event) {
        this.selectedSuiteId = event.detail.value;
    }

    handleRunChange(event) {
        this.selectedRunId = event.detail.value;
    }

    handleAnalyzerChange(event) {
        this.selectedAnalyzerModels = event.detail.value || [];
    }

    handleJudgeChange(event) {
        this.selectedJudgeModel = event.detail.value || 'sfdc_ai__DefaultGPT4Omni';
    }

    async handleRunAnalysis() {
        if (!this.selectedSuiteId || this.selectedAnalyzerModels.length === 0) {
            this.showToast('Error', 'Select a test suite and at least one analyzer model', 'error');
            return;
        }
        this.isRunning = true;
        try {
            const runId = await startLLMJudgeTestSuite({
                testSuiteId: this.selectedSuiteId,
                agentId: this.effectiveId,
                analyzerModels: this.selectedAnalyzerModels,
                judgeModel: this.selectedJudgeModel
            });
            this.selectedRunId = runId;
            this.showToast('Info', 'LLM Judge suite execution started. Results will appear when complete.', 'info');
            await refreshApex(this._wiredRuns);
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to start execution', 'error');
        } finally {
            this.isRunning = false;
        }
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
