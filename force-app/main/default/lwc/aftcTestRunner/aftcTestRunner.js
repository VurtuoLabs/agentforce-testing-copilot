import { LightningElement, api, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import getRunsByAgent from '@salesforce/apex/AftcController.getRunsByAgent';
import getAgentDetail from '@salesforce/apex/AftcController.getAgentDetail';
import getAgentFromTestRun from '@salesforce/apex/AftcController.getAgentFromTestRun';
import getTestSuites from '@salesforce/apex/AftcController.getTestSuites';
import getTestResults from '@salesforce/apex/AftcController.getTestResults';
import getTurnResults from '@salesforce/apex/AftcController.getTurnResults';
import getTestResultsForExport from '@salesforce/apex/AftcController.getTestResultsForExport';
import getTestResultsForAllRunsExport from '@salesforce/apex/AftcController.getTestResultsForAllRunsExport';
import startTestRun from '@salesforce/apex/AftcController.startTestRun';
import startTestRunWithOptions from '@salesforce/apex/AftcController.startTestRunWithOptions';
import getModelOptions from '@salesforce/apex/AftcController.getModelOptions';
import { DEFAULT_MODEL } from 'c/modelOptions';
import { exportCSVFile } from 'c/utils';

export default class AftcTestRunner extends NavigationMixin(LightningElement) {
    @api recordId;
    @api agentId;
    @api agentName;
    @api contextMode = 'agent'; // 'agent' | 'testRun' - when 'testRun', recordId is Test Run ID

    showNewRunModal = false;
    isStarting = false;
    isRefreshing = false;

    runs = [];
    suites = [];
    isLoading = true;

    modelOptions = [];
    resolvedAgentId = null;

    runName = '';
    selectedSuiteId = '';
    selectedMode = 'Auto';
    selectedRunType = 'Full';
    selectedJudgeModel = DEFAULT_MODEL;
    channelUrl = '';

    selectedRunId = null;
    selectedRunName = '';
    runResults = [];
    isLoadingResults = false;
    isExporting = false;

    turnDataByResultId = {};
    expandedResultIds = [];
    loadingTurnResultId = null;

    _wiredRuns;
    _agentDetail = null;

    get isTestRunContext() {
        return this.contextMode === 'testRun';
    }

    get recordIdForAgentResolve() {
        return this.isTestRunContext && this.recordId ? this.recordId : null;
    }

    get effectiveId() {
        if (this.resolvedAgentId) return this.resolvedAgentId;
        if (this.isTestRunContext) return undefined;
        return this.agentId || this.recordId;
    }

    @wire(getAgentFromTestRun, { testRunId: '$recordIdForAgentResolve' })
    wiredAgentFromTestRun({ data }) {
        if (data) {
            this.resolvedAgentId = data;
        }
    }

    @wire(getRunsByAgent, { agentId: '$effectiveId' })
    wiredRuns(result) {
        this._wiredRuns = result;
        this.isLoading = false;
        if (result.data) {
            this.runs = result.data;
        } else if (result.error) {
            this.showToast('Error', result.error.body?.message || 'Failed to load runs', 'error');
        }
    }

    @wire(getAgentDetail, { agentId: '$effectiveId' })
    wiredAgentDetail({ data }) {
        this._agentDetail = data || null;
    }

    @wire(getTestSuites, { agentId: '$effectiveId' })
    wiredSuites({ data, error }) {
        if (data) {
            this.suites = data;
        } else if (error) {
            console.error('Failed to load test suites', error);
        }
    }

    @wire(getModelOptions)
    wiredModelOptions({ data }) {
        this.modelOptions = data || [];
    }

    get judgeModelOptions() {
        return this.modelOptions;
    }

    get hasRuns() {
        return this.runs && this.runs.length > 0;
    }

    get activeRun() {
        if (!this.runs.length) return null;
        return this.runs.find(r => r.Status__c === 'Running' || r.Status__c === 'Queued') || null;
    }

    get hasActiveRun() {
        return !!this.activeRun;
    }

    get activeRunName() {
        return this.activeRun?.Name || 'Test Run';
    }

    get activeRunProgress() {
        const run = this.activeRun;
        if (!run || !run.TotalCases__c) return 0;
        const completed = (run.PassedCount__c || 0) + (run.FailedCount__c || 0) + (run.SkippedCount__c || 0);
        return Math.round((completed / run.TotalCases__c) * 100);
    }

    get activeRunProgressStyle() {
        return `width: ${this.activeRunProgress}%`;
    }

    get activeRunPassed() {
        return this.activeRun?.PassedCount__c || 0;
    }

    get activeRunFailed() {
        return this.activeRun?.FailedCount__c || 0;
    }

    get activeRunRemaining() {
        const run = this.activeRun;
        if (!run) return 0;
        const completed = (run.PassedCount__c || 0) + (run.FailedCount__c || 0) + (run.SkippedCount__c || 0);
        return (run.TotalCases__c || 0) - completed;
    }

    get activeRunDuration() {
        return this.activeRun?.Duration__c ? `${this.activeRun.Duration__c}s` : '--';
    }

    get activeRunStartTime() {
        if (!this.activeRun?.StartedAt__c) return '--';
        return new Date(this.activeRun.StartedAt__c).toLocaleString();
    }

    get runHistory() {
        return this.runs.map(r => {
            const total = r.TotalCases__c || 0;
            const passed = r.PassedCount__c || 0;
            const failed = r.FailedCount__c || 0;
            const name = r.Name || 'Test Run';
            return {
                id: r.Id,
                name,
                recordUrl: `/lightning/r/AFTC_Test_Run__c/${r.Id}/view`,
                suiteName: r.TestSuite__r?.Name || '',
                date: r.StartedAt__c ? new Date(r.StartedAt__c).toLocaleDateString() : '',
                total,
                passed,
                failed,
                duration: r.Duration__c ? `${r.Duration__c}s` : '--',
                status: r.Status__c || 'Unknown',
                passRate: r.PassRate__c ? `${r.PassRate__c}%` : '--'
            };
        });
    }

    get runColumns() {
        return [
            { label: 'Name', fieldName: 'recordUrl', type: 'url', typeAttributes: { label: { fieldName: 'name' }, target: '_self' } },
            { label: 'Suite', fieldName: 'suiteName', type: 'text' },
            { label: 'Date', fieldName: 'date', type: 'text' },
            { label: 'Total', fieldName: 'total', type: 'number' },
            { label: 'Passed', fieldName: 'passed', type: 'number' },
            { label: 'Failed', fieldName: 'failed', type: 'number' },
            { label: 'Pass Rate', fieldName: 'passRate', type: 'text' },
            { label: 'Status', fieldName: 'status', type: 'text' },
            {
                type: 'action',
                typeAttributes: {
                    rowActions: [
                        { label: 'View Results', name: 'view_results', iconName: 'utility:preview' }
                    ]
                }
            }
        ];
    }

    get modeOptions() {
        const supported = this._parseSupportedModes(this._agentDetail?.SupportedTestModes__c);
        const allOptions = [
            { label: 'Auto (derive from agent + test case)', value: 'Auto' },
            { label: 'Testing API (Connect API)', value: 'TestingAPI' },
            { label: 'Agent API (Invocable)', value: 'AgentAPI' },
            { label: 'Hybrid (Testing API when available, else Invocable)', value: 'Hybrid' },
            { label: 'Messaging Session (Conversation Replay)', value: 'MessagingSession' },
            { label: 'Visual (Browser Automation)', value: 'Visual' }
        ];
        if (!supported || supported.size === 0) {
            return allOptions;
        }
        return allOptions.filter(opt => {
            if (opt.value === 'Auto') return true;
            if (opt.value === 'Visual') return true;
            if (opt.value === 'TestingAPI') return supported.has('TestingAPI');
            if (opt.value === 'AgentAPI') return supported.has('Invocable');
            if (opt.value === 'Hybrid') return supported.has('TestingAPI') || supported.has('Invocable');
            if (opt.value === 'MessagingSession') return supported.has('MessagingSession');
            return false;
        });
    }

    get effectiveSelectedMode() {
        const opts = this.modeOptions;
        const validValues = new Set(opts.map(o => o.value));
        return validValues.has(this.selectedMode) ? this.selectedMode : 'Auto';
    }

    _parseSupportedModes(str) {
        if (!str || typeof str !== 'string') return new Set();
        return new Set(str.split(';').map(s => s.trim()).filter(Boolean));
    }

    get runTypeOptions() {
        return [
            { label: 'Full Run', value: 'Full' },
            { label: 'Smart Run (Delta)', value: 'Smart' }
        ];
    }

    get suiteOptions() {
        return this.suites.map(s => {
            const cases = s.TotalCases__c || 0;
            const categories = (s.Categories__c || '').trim();
            const categoryLabel = categories
                ? categories.split(';').map(c => c.trim()).filter(Boolean).join(', ')
                : '';
            const parts = [`${s.Name} (${cases} cases)`];
            if (categoryLabel) parts.push(categoryLabel);
            return {
                label: parts.join(' · '),
                value: s.Id
            };
        });
    }

    get hasSuites() {
        return this.suites && this.suites.length > 0;
    }

    openNewRunModal() { this.showNewRunModal = true; }
    closeNewRunModal() { this.showNewRunModal = false; }
    stopPropagation(event) { event.stopPropagation(); }

    get isVisualMode() {
        return this.effectiveSelectedMode === 'Visual';
    }

    handleSuiteChange(event) { this.selectedSuiteId = event.detail.value; }
    handleModeChange(event) { this.selectedMode = event.detail.value; }
    handleRunTypeChange(event) { this.selectedRunType = event.detail.value; }
    handleJudgeModelChange(event) { this.selectedJudgeModel = event.detail.value || DEFAULT_MODEL; }
    handleChannelUrlChange(event) { this.channelUrl = event.detail.value; }

    async handleStartRun() {
        if (!this.selectedSuiteId) {
            this.showToast('Error', 'Please select a test suite', 'error');
            return;
        }
        if (!this.effectiveId) {
            this.showToast('Error', 'No agent context available', 'error');
            return;
        }
        if (this.isVisualMode && !this.channelUrl) {
            this.showToast('Error', 'Channel URL is required for Visual test runs', 'error');
            return;
        }

        this.isStarting = true;
        try {
            if (this.isVisualMode) {
                await startTestRunWithOptions({
                    suiteId: this.selectedSuiteId,
                    agentId: this.effectiveId,
                    runType: this.selectedRunType,
                    executionMode: this.effectiveSelectedMode,
                    judgeProvider: this.selectedJudgeModel || DEFAULT_MODEL,
                    channelUrl: this.channelUrl
                });
            } else {
                await startTestRun({
                    suiteId: this.selectedSuiteId,
                    agentId: this.effectiveId,
                    runType: this.selectedRunType,
                    executionMode: this.effectiveSelectedMode,
                    judgeProvider: this.selectedJudgeModel || DEFAULT_MODEL
                });
            }
            this.showToast('Success', 'Test run started successfully', 'success');
            this.showNewRunModal = false;
            this.channelUrl = '';
            await refreshApex(this._wiredRuns);
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to start test run', 'error');
        } finally {
            this.isStarting = false;
        }
    }

    handleRowAction(event) {
        const actionName = event.detail?.action?.name;
        const row = event.detail?.row;
        if (!row) return;
        if (actionName === 'view_results') {
            this.handleViewResults(row.id);
        }
    }

    async handleViewResults(runId) {
        const run = this.runs.find(r => r.Id === runId);
        if (!runId) return;

        this.selectedRunId = runId;
        this.selectedRunName = run?.Name || 'Test Run';
        this.isLoadingResults = true;
        this.runResults = [];

        try {
            const results = await getTestResults({ testRunId: runId });
            this.runResults = results.map(r => ({
                id: r.Id,
                name: r.Name,
                category: r.TestCase__r?.Category__c || '',
                utterance: r.TestCase__r?.InputUtterance__c || '',
                status: r.Status__c,
                isMultiTurn: r.IsMultiTurn__c || false,
                turnsPassed: r.TurnsPassed__c || 0,
                turnsTotal: r.TurnsTotal__c || 0,
                turnLabel: r.IsMultiTurn__c ? `${r.TurnsPassed__c || 0}/${r.TurnsTotal__c || 0} turns` : '',
                failureReason: r.FailureReason__c || '',
                statusClass: r.Status__c === 'Pass' ? 'status-pass' : r.Status__c === 'Fail' ? 'status-fail' : 'status-other'
            }));
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to load results', 'error');
        } finally {
            this.isLoadingResults = false;
            const firstFailedMultiTurn = this.runResults.find(r => r.isMultiTurn && r.status === 'Fail');
            if (firstFailedMultiTurn) {
                this.expandedResultIds = [firstFailedMultiTurn.id];
                this.turnDataByResultId = {};
                this.loadTurnsForResult(firstFailedMultiTurn.id);
            } else {
                this.expandedResultIds = [];
                this.turnDataByResultId = {};
            }
        }
    }

    async loadTurnsForResult(resultId) {
        if (this.turnDataByResultId[resultId]) return;
        this.loadingTurnResultId = resultId;
        try {
            const turns = await getTurnResults({ testResultId: resultId });
            this.turnDataByResultId = { ...this.turnDataByResultId, [resultId]: turns.map(t => ({
                id: t.Id,
                turnNumber: t.TurnNumber__c,
                input: t.InputSent__c || '',
                response: t.AgentResponse__c || '',
                status: t.Status__c,
                expectedOutcome: t.TestStep__r?.ExpectedOutcome__c || '',
                failureReason: t.FailureReason__c || '',
                latency: t.LatencyMs__c ? `${t.LatencyMs__c}ms` : '--',
                statusClass: t.Status__c === 'Pass' ? 'status-pass' : 'status-fail'
            })) };
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to load turn results', 'error');
        } finally {
            this.loadingTurnResultId = null;
        }
    }

    async handleToggleTurnResults(event) {
        const resultId = event.currentTarget.dataset.resultid;
        const isExpanded = this.expandedResultIds.includes(resultId);
        if (isExpanded) {
            this.expandedResultIds = this.expandedResultIds.filter(id => id !== resultId);
        } else {
            this.expandedResultIds = [...this.expandedResultIds, resultId];
            await this.loadTurnsForResult(resultId);
        }
    }

    closeInlineResults() {
        this.selectedRunId = null;
        this.selectedRunName = '';
        this.expandedResultIds = [];
        this.turnDataByResultId = {};
    }

    navigateToTestRun() {
        if (!this.selectedRunId) return;
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: {
                recordId: this.selectedRunId,
                objectApiName: 'AFTC_Test_Run__c',
                actionName: 'view'
            }
        });
    }

    get hasRunResults() {
        return this.runResults && this.runResults.length > 0;
    }

    get testResultsExportColumns() {
        return [
            { key: 'runName', label: 'Test Run' },
            { key: 'suiteName', label: 'Suite' },
            { key: 'runDate', label: 'Run Date' },
            { key: 'category', label: 'Category' },
            { key: 'isMultiTurn', label: 'Multi-Turn' },
            { key: 'turnNumber', label: 'Turn #' },
            { key: 'inputUtterance', label: 'Input Utterance' },
            { key: 'agentResponse', label: 'Agent Response' },
            { key: 'expectedOutcome', label: 'Expected Outcome' },
            { key: 'status', label: 'Status' },
            { key: 'failureReason', label: 'Failure Reason' },
            { key: 'latencyMs', label: 'Latency (ms)' },
            { key: 'resultStatus', label: 'Result Status' },
            { key: 'turnsPassed', label: 'Turns Passed' }
        ];
    }

    async handleExportThisRun() {
        if (!this.selectedRunId) return;
        this.isExporting = true;
        try {
            const data = await getTestResultsForExport({ testRunId: this.selectedRunId });
            if (!data || !data.length) {
                this.showToast('Info', 'No test results to export for this run', 'info');
                return;
            }
            const safeName = (this.selectedRunName || 'run').replace(/[^a-zA-Z0-9-_]/g, '_');
            const fileTitle = `test-results-${safeName}-${new Date().toISOString().slice(0, 10)}`;
            if (exportCSVFile(this.testResultsExportColumns, data, fileTitle)) {
                this.showToast('Success', 'CSV opened in new tab. Use Save (Ctrl+S / Cmd+S) to download.', 'success');
            }
        } catch (error) {
            this.showToast('Error', error.body?.message || error.message || 'Export failed', 'error');
        } finally {
            this.isExporting = false;
        }
    }

    async handleExportAllRuns() {
        if (!this.effectiveId) {
            this.showToast('Info', 'No agent context available', 'info');
            return;
        }
        this.isExporting = true;
        try {
            const data = await getTestResultsForAllRunsExport({ agentId: this.effectiveId });
            if (!data || !data.length) {
                this.showToast('Info', 'No test results to export for this agent', 'info');
                return;
            }
            const fileTitle = `test-results-all-runs-${new Date().toISOString().slice(0, 10)}`;
            if (exportCSVFile(this.testResultsExportColumns, data, fileTitle)) {
                this.showToast('Success', 'CSV opened in new tab. Use Save (Ctrl+S / Cmd+S) to download.', 'success');
            }
        } catch (error) {
            this.showToast('Error', error.body?.message || error.message || 'Export failed', 'error');
        } finally {
            this.isExporting = false;
        }
    }

    get runResultsWithTurns() {
        return (this.runResults || []).map(r => ({
            ...r,
            isExpanded: this.expandedResultIds.includes(r.id),
            isLoadingTurns: this.loadingTurnResultId === r.id,
            turns: this.turnDataByResultId[r.id] || [],
            expandIcon: this.expandedResultIds.includes(r.id) ? 'utility:chevrondown' : 'utility:chevronright'
        }));
    }



    async handleRefresh() {
        if (!this._wiredRuns) return;
        this.isRefreshing = true;
        try {
            await refreshApex(this._wiredRuns);
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to refresh', 'error');
        } finally {
            this.isRefreshing = false;
        }
    }

    async handleStopAll() {
        this.showToast('Info', 'Stop functionality requires platform event handling', 'info');
    }

    handlePause() {
        this.showToast('Info', 'Pause functionality requires platform event handling', 'info');
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
