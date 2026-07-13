import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import getRunsByAgent from '@salesforce/apex/AftcController.getRunsByAgent';
import getFindings from '@salesforce/apex/AftcController.getFindings';
import getContextFromRecord from '@salesforce/apex/AftcController.getContextFromRecord';
import getAnalysisPromptPreview from '@salesforce/apex/AftcController.getAnalysisPromptPreview';
import getModelOptions from '@salesforce/apex/AftcController.getModelOptions';
import getRecommendationPromptPreview from '@salesforce/apex/AftcController.getRecommendationPromptPreview';
import getRecommendationPromptPreviewForWontFix from '@salesforce/apex/AftcController.getRecommendationPromptPreviewForWontFix';
import triggerAnalysis from '@salesforce/apex/AftcController.triggerAnalysis';
import triggerRecommendations from '@salesforce/apex/AftcController.triggerRecommendations';
import isAutopilotRunningForTestRun from '@salesforce/apex/AftcController.isAutopilotRunningForTestRun';
import reopenFindingAndRegenerate from '@salesforce/apex/AftcController.reopenFindingAndRegenerate';
import reopenWontFixFindingsAndRegenerate from '@salesforce/apex/AftcController.reopenWontFixFindingsAndRegenerate';

export default class AftcResultAnalyzer extends LightningElement {
    @api recordId;
    @api agentId;
    @api contextMode = 'agent'; // 'agent' | 'testRun' | 'finding' | 'testResult'

    runs = [];
    findings = [];
    selectedRunId = '';
    selectedFinding = null;
    activeDetailTab = 'rootCause'; // 'rootCause' | 'script' | 'prompt'
    resolvedAgentId = null;
    resolvedTestRunId = null;
    isLoading = false;
    isAnalyzing = false;
    isRefreshing = false;
    showPromptModal = false;
    showRecommendModal = false;
    promptPreviews = [];
    recommendPromptPreviews = [];
    selectedPromptIndex = 0;
    selectedRecommendPromptIndex = 0;
    editablePromptText = '';
    additionalPromptText = '';
    recommendAdditionalInstructions = '';
    _isWontFixRegeneration = false;
    _wiredFindings;
    _wiredRuns;
    _wiredAutopilotStatus;
    isAutopilotRunningForSelectedRun = false;
    modelOptions = [];
    selectedModelApiName = 'sfdc_ai__DefaultGPT4Omni';
    selectedRecommendModelApiName = 'sfdc_ai__DefaultGPT4Omni';

    get effectiveId() {
        return this.agentId || this.recordId;
    }

    get isTestRunContext() {
        return this.contextMode === 'testRun';
    }

    get isRecordContext() {
        return this.contextMode === 'finding' || this.contextMode === 'testResult';
    }

    get recordIdForContext() {
        return this.isRecordContext && this.recordId ? this.recordId : null;
    }

    get objectApiNameForContext() {
        if (this.contextMode === 'finding') return 'AFTC_Finding__c';
        if (this.contextMode === 'testResult') return 'AFTC_Test_Result__c';
        return null;
    }

    get effectiveIdForRuns() {
        if (this.isTestRunContext) return undefined;
        if (this.resolvedAgentId) return this.resolvedAgentId;
        if (this.isRecordContext) return undefined; // wait for getContextFromRecord
        return this.effectiveId;
    }

    get selectedRunIdResolved() {
        if (this.isTestRunContext && this.recordId) return this.recordId;
        return this.selectedRunId;
    }

    get showRunSelector() {
        return !this.isTestRunContext && this.hasRuns;
    }

    @wire(getModelOptions)
    wiredModelOptions({ data }) {
        this.modelOptions = data || [];
    }

    @wire(getContextFromRecord, { recordId: '$recordIdForContext', objectApiName: '$objectApiNameForContext' })
    wiredContext({ data, error }) {
        if (data && data.agentId && data.testRunId) {
            this.resolvedAgentId = data.agentId;
            this.resolvedTestRunId = data.testRunId;
            this.selectedRunId = data.testRunId;
        } else if (error) {
            console.error('Failed to load record context', error);
        }
    }

    @wire(getRunsByAgent, { agentId: '$effectiveIdForRuns' })
    wiredRuns(result) {
        this._wiredRuns = result;
        const { data, error } = result;
        if (data) {
            this.runs = data;
            if (data.length > 0 && !this.selectedRunId) {
                this.selectedRunId = data[0].Id;
            }
        } else if (error) {
            console.error('Failed to load runs', error);
        }
    }

    async handleRefresh() {
        if (!this._wiredFindings && !this._wiredRuns) return;
        this.isRefreshing = true;
        try {
            const promises = [];
            if (this._wiredFindings) promises.push(refreshApex(this._wiredFindings));
            if (this._wiredRuns) promises.push(refreshApex(this._wiredRuns));
            await Promise.all(promises);
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to refresh', 'error');
        } finally {
            this.isRefreshing = false;
        }
    }

    @wire(getFindings, { testRunId: '$selectedRunIdResolved' })
    wiredFindings(result) {
        this._wiredFindings = result;
        if (result.data) {
            this.findings = result.data;
        } else if (result.error) {
            this.findings = [];
        }
    }

    @wire(isAutopilotRunningForTestRun, { testRunId: '$selectedRunIdResolved' })
    wiredAutopilotStatus(result) {
        this._wiredAutopilotStatus = result;
        this.isAutopilotRunningForSelectedRun = result.data === true;
    }

    get runOptions() {
        return this.runs.map(r => ({
            label: `${r.Name} - ${r.Status__c} (${r.PassRate__c || 0}% pass)`,
            value: r.Id
        }));
    }

    get hasRuns() {
        return this.runs && this.runs.length > 0;
    }

    get hasFindings() {
        return this.findings && this.findings.length > 0;
    }

    get generateFixDisabled() {
        return !this.hasFindings;
    }

    get analyzeRunDisabled() {
        return this.isAnalyzing || this.isAutopilotRunningForSelectedRun;
    }

    get analyzeRunDisabledTitle() {
        return this.isAutopilotRunningForSelectedRun
            ? 'Cannot re-analyze while autopilot is running. Wait for the current iteration to complete.'
            : '';
    }

    get currentPromptText() {
        if (!this.promptPreviews.length) return '';
        const idx = this.selectedPromptIndex;
        return this.promptPreviews[idx]?.prompt || '';
    }

    get consolidatedPromptText() {
        const base = this.editablePromptText || this.currentPromptText;
        const extra = (this.additionalPromptText || '').trim();
        if (!extra) return base;
        return base + '\n\n--- Additional instructions ---\n\n' + extra;
    }

    get promptPreviewOptions() {
        return this.promptPreviews.map((p, i) => ({
            label: `${p.findingType} (${p.affectedCount} tests)`,
            value: String(i)
        }));
    }

    get hasMultiplePrompts() {
        return this.promptPreviews.length > 1;
    }

    get selectedPromptIndexStr() {
        return String(this.selectedPromptIndex);
    }

    get currentRecommendPromptText() {
        if (!this.recommendPromptPreviews.length) return '';
        const idx = this.selectedRecommendPromptIndex;
        return this.recommendPromptPreviews[idx]?.prompt || '';
    }

    get recommendPromptPreviewOptions() {
        return this.recommendPromptPreviews.map((p, i) => ({
            label: `${p.findingType} (${p.affectedCount} tests)`,
            value: String(i)
        }));
    }

    get hasMultipleRecommendPrompts() {
        return this.recommendPromptPreviews.length > 1;
    }

    get selectedRecommendPromptIndexStr() {
        return String(this.selectedRecommendPromptIndex);
    }

    get totalFindings() {
        return String(this.findings.length);
    }

    get criticalCount() {
        return String(this.findings.filter(f => f.Severity__c === 'Critical').length);
    }

    get affectedTests() {
        let total = 0;
        this.findings.forEach(f => { total += f.AffectedTestCount__c || 0; });
        return String(total);
    }

    get findingsList() {
        return this.findings.map(f => ({
            id: f.Id,
            type: f.FindingType__c || '',
            severity: f.Severity__c || '',
            affected: f.AffectedTestCount__c || 0,
            pattern: f.FailurePattern__c || '',
            status: f.Status__c || '',
            rootCause: f.RootCause__c || '',
            scriptSection: f.ScriptSection__c || '',
            promptSent: f.PromptSent__c || '',
            severityBadge: f.Severity__c === 'Critical' ? 'fail' : f.Severity__c === 'High' ? 'warn' : 'pending'
        }));
    }

    get isRootCauseTab() { return this.activeDetailTab === 'rootCause' || this.activeDetailTab === 'script'; }
    get isScriptTab() { return this.activeDetailTab === 'script'; }
    get isPromptTab() { return this.activeDetailTab === 'prompt'; }
    get rootCauseTabClass() { return 'detail-tab' + (this.activeDetailTab === 'rootCause' ? ' active' : ''); }
    get scriptTabClass() { return 'detail-tab' + (this.activeDetailTab === 'script' ? ' active' : ''); }
    get promptTabClass() { return 'detail-tab' + (this.activeDetailTab === 'prompt' ? ' active' : ''); }

    get findingColumns() {
        return [
            { label: 'Type', fieldName: 'type', type: 'text' },
            { label: 'Severity', fieldName: 'severity', type: 'text', initialWidth: 100 },
            { label: 'Affected Tests', fieldName: 'affected', type: 'number', initialWidth: 120 },
            { label: 'Pattern', fieldName: 'pattern', type: 'text' },
            { label: 'Status', fieldName: 'status', type: 'text', initialWidth: 100 },
            { type: 'action', typeAttributes: { rowActions: this.getFindingRowActions.bind(this) } }
        ];
    }

    getFindingRowActions(row, doneCallback) {
        const actions = [{ label: 'View Details', name: 'view' }];
        if (row.status === 'WontFix') {
            actions.push({ label: 'Regenerate', name: 'regenerate' });
        }
        doneCallback(actions);
    }

    handleRunChange(event) {
        this.selectedRunId = event.detail.value;
        this.selectedFinding = null;
    }

    handleFindingAction(event) {
        const { row, action } = event.detail;
        if (action.name === 'view') {
            this.selectedFinding = row;
            this.activeDetailTab = 'rootCause';
        } else if (action.name === 'regenerate') {
            this.handleRegenerate(row);
        }
    }

    async handleRegenerate(row) {
        const findingId = row.id;
        if (!findingId) return;
        try {
            await reopenFindingAndRegenerate({ findingId, additionalInstructions: null });
            this.showToast('Success', 'Reopened and regeneration started. Check Script Recommender.', 'success');
            await refreshApex(this._wiredFindings);
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to reopen for regeneration', 'error');
        }
    }

    handleDetailTabClick(event) {
        const tab = event.currentTarget.dataset.tab;
        if (tab && tab !== 'script') this.activeDetailTab = tab;
    }

    async handleAnalyze() {
        const runId = this.selectedRunIdResolved;
        if (!runId) {
            this.showToast('Error', 'Please select a test run first', 'error');
            return;
        }
        this.isAnalyzing = true;
        try {
            const previews = await getAnalysisPromptPreview({ testRunId: runId });
            if (!previews || previews.length === 0) {
                this.showToast('Info', 'No failures to analyze. All tests passed.', 'info');
                return;
            }
            this.promptPreviews = previews;
            this.selectedPromptIndex = 0;
            this.editablePromptText = previews[0]?.prompt || '';
            this.additionalPromptText = '';
            this.showPromptModal = true;
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to load prompt preview', 'error');
        } finally {
            this.isAnalyzing = false;
        }
    }

    handleModelChange(event) {
        this.selectedModelApiName = event.detail.value || 'sfdc_ai__DefaultGPT4Omni';
    }

    handlePromptIndexChange(event) {
        this.selectedPromptIndex = parseInt(event.detail.value, 10) || 0;
        this.editablePromptText = this.currentPromptText;
    }

    handlePromptInput(event) {
        this.editablePromptText = event.target.value;
    }

    handleAdditionalPromptInput(event) {
        this.additionalPromptText = event.target.value;
    }

    handleCopyPrompt() {
        const text = this.consolidatedPromptText;
        if (!text) return;
        if (navigator.clipboard) {
            navigator.clipboard.writeText(text).then(() => {
                this.showToast('Success', 'Prompt copied to clipboard', 'success');
            }).catch(() => {
                this.showToast('Error', 'Failed to copy', 'error');
            });
        }
    }

    async handleRunAnalysisFromModal() {
        const runId = this.selectedRunIdResolved;
        if (!runId) return;
        this.isAnalyzing = true;
        this.showPromptModal = false;
        try {
            const consolidated = this.consolidatedPromptText;
            const preview = this.promptPreviews[this.selectedPromptIndex];
            const hasCustomPrompt = (this.editablePromptText !== (preview?.prompt || '')) || (this.additionalPromptText || '').trim();
            await triggerAnalysis({
                testRunId: runId,
                customPrompt: hasCustomPrompt ? consolidated : null,
                findingType: hasCustomPrompt && preview ? preview.findingType : null,
                modelApiName: this.selectedModelApiName || null,
                fromAutopilot: false
            });
            this.showToast('Success', 'Analysis triggered. Findings will appear when complete.', 'success');
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to trigger analysis', 'error');
        } finally {
            this.isAnalyzing = false;
        }
    }

    handleClosePromptModal() {
        this.showPromptModal = false;
        this.promptPreviews = [];
        this.editablePromptText = '';
        this.additionalPromptText = '';
    }

    async handleGenerateFix() {
        const runId = this.selectedRunIdResolved;
        if (!runId) return;
        try {
            let previews = await getRecommendationPromptPreview({ testRunId: runId });
            let isWontFixRegeneration = false;
            if (!previews || previews.length === 0) {
                const hasWontFix = this.findings?.some(f => f.Status__c === 'WontFix');
                if (hasWontFix) {
                    previews = await getRecommendationPromptPreviewForWontFix({ testRunId: runId });
                    isWontFixRegeneration = previews && previews.length > 0;
                }
                if (!previews || previews.length === 0) {
                    this.showToast('Info', 'No open findings to generate recommendations for.', 'info');
                    return;
                }
            }
            this.recommendPromptPreviews = previews;
            this.selectedRecommendPromptIndex = 0;
            this.recommendAdditionalInstructions = '';
            this._isWontFixRegeneration = isWontFixRegeneration;
            this.showRecommendModal = true;
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to load prompt preview', 'error');
        }
    }

    handleRecommendModelChange(event) {
        this.selectedRecommendModelApiName = event.detail.value || 'sfdc_ai__DefaultGPT4Omni';
    }

    handleRecommendPromptIndexChange(event) {
        this.selectedRecommendPromptIndex = parseInt(event.detail.value, 10) || 0;
    }

    handleRecommendAdditionalInput(event) {
        this.recommendAdditionalInstructions = event.target.value;
    }

    async handleRunRecommendationsFromModal() {
        const runId = this.selectedRunIdResolved;
        if (!runId) return;
        this.showRecommendModal = false;
        try {
            const additionalInstructions = (this.recommendAdditionalInstructions || '').trim() || null;
            const modelApiName = this.selectedRecommendModelApiName || null;
            if (this._isWontFixRegeneration) {
                await reopenWontFixFindingsAndRegenerate({ testRunId: runId, additionalInstructions, modelApiName });
                this.showToast('Success', 'Reopened WontFix findings and regeneration started. Check Script Recommender.', 'success');
                await refreshApex(this._wiredFindings);
            } else {
                await triggerRecommendations({ testRunId: runId, additionalInstructions, modelApiName });
                this.showToast('Success', 'Recommendation generation started. Check Script Recommender.', 'success');
            }
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to generate recommendations', 'error');
        }
    }

    handleCloseRecommendModal() {
        this.showRecommendModal = false;
        this.recommendPromptPreviews = [];
        this.recommendAdditionalInstructions = '';
        this._isWontFixRegeneration = false;
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
