import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getTestSuites from '@salesforce/apex/AftcController.getTestSuites';
import getModelOptions from '@salesforce/apex/AftcController.getModelOptions';
import getAutopilotRuns from '@salesforce/apex/AftcController.getAutopilotRuns';
import getAutopilotRunDetails from '@salesforce/apex/AftcController.getAutopilotRunDetails';
import startAutopilotSessionAndRun from '@salesforce/apex/AftcController.startAutopilotSessionAndRun';
import appendAutopilotLog from '@salesforce/apex/AftcController.appendAutopilotLog';
import setAutopilotStopRequested from '@salesforce/apex/AftcController.setAutopilotStopRequested';
import { DEFAULT_MODEL } from 'c/modelOptions';

const STATE_IDLE = 'IDLE';
const STATE_RUNNING_TESTS = 'RUNNING_TESTS';
const STATE_ANALYZING = 'ANALYZING';
const STATE_RECOMMENDING = 'RECOMMENDING';
const STATE_APPLYING = 'APPLYING';
const STATE_WAITING_DEPLOY = 'WAITING_DEPLOY';
const STATE_ACTIVATING = 'ACTIVATING';
const STATE_COMPLETED = 'COMPLETED';
const STATE_STOPPED = 'STOPPED';

const APPLY_MODE_REPLACE = 'ReplaceSection';
const APPLY_MODE_FULL_SCRIPT = 'DeployFullScript';

const DEFAULT_MAX_ITERATIONS = 10;

export default class AftcTestTeam extends LightningElement {
    _agentId;
    @api
    get agentId() { return this._agentId; }
    set agentId(value) {
        this._agentId = value;
        if (this._initialized) this.loadAutopilotRuns();
    }

    suites = [];
    modelOptions = [];

    selectedSuiteId = '';
    selectedMode = 'Auto';
    selectedJudgeModel = DEFAULT_MODEL;
    applyMode = APPLY_MODE_REPLACE;
    maxIterations = String(DEFAULT_MAX_ITERATIONS);

    state = STATE_IDLE;
    sessionId = null;
    currentRunId = null;
    currentIteration = 0;
    iterationHistory = [];
    logEntries = [];
    stopRequested = false;
    startTime = null;

    selectedPastRunId = '';
    autopilotRunOptions = [{ label: '-- View past run --', value: '' }];
    pastRunDetails = null;
    isRefreshingActive = false;
    isRefreshingPastRun = false;

    _wiredSuites;
    _wiredModels;

    get effectiveAgentId() {
        return this._agentId;
    }

    @wire(getTestSuites, { agentId: '$effectiveAgentId' })
    wiredSuites(result) {
        this._wiredSuites = result;
        if (result.data) {
            this.suites = result.data;
        } else {
            this.suites = [];
        }
    }

    @wire(getModelOptions)
    wiredModelOptions(result) {
        this._wiredModels = result;
        if (result.data) {
            this.modelOptions = result.data;
        } else {
            this.modelOptions = [];
        }
    }

    get suiteOptions() {
        return (this.suites || []).map(s => ({
            label: s.Name || s.Id,
            value: s.Id
        }));
    }

    get judgeModelOptions() {
        return this.modelOptions;
    }

    get applyModeOptions() {
        return [
            { label: 'Replace Section', value: APPLY_MODE_REPLACE },
            { label: 'Deploy Full Script', value: APPLY_MODE_FULL_SCRIPT }
        ];
    }

    get maxIterationOptions() {
        return [5, 10, 15, 20, 25, 30].map(n => ({ label: String(n), value: String(n) }));
    }

    get modeOptions() {
        return [
            { label: 'Auto', value: 'Auto' },
            { label: 'Agent API', value: 'AgentAPI' },
            { label: 'Testing API', value: 'TestingAPI' },
            { label: 'Hybrid', value: 'Hybrid' }
        ];
    }

    get hasIterationHistory() {
        return this.iterationHistory && this.iterationHistory.length > 0;
    }

    get hasLogEntries() {
        return this.logEntries && this.logEntries.length > 0;
    }

    get isIdle() {
        return this.state === STATE_IDLE;
    }

    get isRunning() {
        return this.state !== STATE_IDLE && this.state !== STATE_COMPLETED && this.state !== STATE_STOPPED;
    }

    get showStatsBar() {
        return this.isRunning || this.isCompleted || this.isStopped;
    }

    get isCompleted() {
        return this.state === STATE_COMPLETED;
    }

    get isStopped() {
        return this.state === STATE_STOPPED;
    }

    get canStart() {
        return this.isIdle && this.selectedSuiteId && this.effectiveAgentId;
    }

    get elapsedTime() {
        if (!this.startTime) return '0m';
        const ms = Date.now() - this.startTime;
        const mins = Math.floor(ms / 60000);
        const secs = Math.floor((ms % 60000) / 1000);
        if (mins >= 60) {
            const hrs = Math.floor(mins / 60);
            return `${hrs}h ${mins % 60}m`;
        }
        return mins > 0 ? `${mins}m ${secs}s` : `${secs}s`;
    }

    get lastPassRate() {
        if (!this.iterationHistory.length) return null;
        return this.iterationHistory[this.iterationHistory.length - 1].passRate;
    }

    get iterationProgress() {
        const max = parseInt(this.maxIterations, 10) || DEFAULT_MAX_ITERATIONS;
        if (max <= 0) return 0;
        return Math.min(Math.round((this.currentIteration / max) * 100), 100);
    }

    get lastIterationStats() {
        if (!this.iterationHistory.length) return null;
        const last = this.iterationHistory[this.iterationHistory.length - 1];
        return `${last.passed}/${last.total} passed (${last.passRate}%)`;
    }

    get hasPastRunSelected() {
        return !!this.selectedPastRunId && !!this.pastRunDetails;
    }

    connectedCallback() {
        this._initialized = true;
        this.loadAutopilotRuns();
    }

    async loadAutopilotRuns() {
        try {
            const data = await getAutopilotRuns({ agentId: this.effectiveAgentId || null });
            if (data && Array.isArray(data)) {
                this.autopilotRunOptions = data;
            } else {
                this.autopilotRunOptions = [{ label: '-- View past run --', value: '' }];
            }
        } catch (err) {
            this.autopilotRunOptions = [{ label: '-- View past run --', value: '' }];
        }
    }

    handleRefreshRuns() {
        this.loadAutopilotRuns();
    }

    async handleRefreshActiveRun() {
        if (!this.sessionId || this.isRefreshingActive) return;
        this.isRefreshingActive = true;
        try {
            const details = await getAutopilotRunDetails({ autopilotRunId: this.sessionId });
            if (!details || !details.id) return;
            const status = details.status || 'Running';
            if (status === 'Completed') {
                this.state = STATE_COMPLETED;
                this.currentIteration = details.totalIterations != null ? details.totalIterations : this.currentIteration;
            } else if (status === 'Stopped' || status === 'Error') {
                this.state = STATE_STOPPED;
                this.currentIteration = details.totalIterations != null ? details.totalIterations : this.currentIteration;
            }
            this.iterationHistory = (details.iterations || []).map((it, idx) => ({
                id: it.id || `iter-${idx}`,
                iteration: it.iteration != null ? it.iteration : idx + 1,
                phase: it.phase || 'Tests',
                passRate: it.passRate != null ? it.passRate : 0,
                total: it.total != null ? it.total : 0,
                passed: it.passed != null ? it.passed : 0,
                failed: it.failed != null ? it.failed : 0,
                timestamp: it.timestamp || ''
            }));
            this.logEntries = (details.logs || []).map((lg, idx) => ({
                id: lg.id || `log-${idx}`,
                phase: lg.phase || '',
                message: lg.message || '',
                timestamp: lg.timestamp || ''
            }));
            if (this.iterationHistory.length > 0) {
                this.currentIteration = this.iterationHistory[this.iterationHistory.length - 1].iteration;
            }
            await this.loadAutopilotRuns();
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to refresh', 'error');
        } finally {
            this.isRefreshingActive = false;
        }
    }

    async handleStart() {
        if (!this.canStart) return;

        this.stopRequested = false;
        this.currentIteration = 1;
        this.sessionId = null;
        this.iterationHistory = [];
        this.logEntries = [];
        this.startTime = Date.now();

        const maxIter = parseInt(this.maxIterations, 10) || DEFAULT_MAX_ITERATIONS;

        try {
            this.state = STATE_RUNNING_TESTS;
            const result = await startAutopilotSessionAndRun({
                suiteId: this.selectedSuiteId,
                agentId: this.effectiveAgentId,
                executionMode: this.selectedMode,
                judgeProvider: this.selectedJudgeModel,
                applyMode: this.applyMode,
                maxIterations: maxIter
            });
            this.sessionId = result.sessionId;
            this.currentRunId = result.runId;
            this.addLogLocal('Starting', `Autopilot started. Max iterations: ${maxIter}`);
            this.addLogLocal('Tests', 'Test run started. Waiting for completion...');
        } catch (error) {
            this.addLog('Error', error.body?.message || 'Failed to start test run');
            this.state = STATE_IDLE;
            this.showToast('Error', error.body?.message || 'Failed to start', 'error');
        }
    }

    handleStop() {
        this.stopRequested = true;
        if (this.sessionId) {
            setAutopilotStopRequested({ sessionId: this.sessionId }).catch(() => {});
        }
        this.addLog('Stop requested', 'Will stop at next checkpoint');
        this.showToast('Info', 'Stop requested. Will stop at next checkpoint.', 'info');
    }

    handleSuiteChange(event) {
        this.selectedSuiteId = event.detail.value || '';
    }

    handleModeChange(event) {
        this.selectedMode = event.detail.value || 'Auto';
    }

    handleJudgeChange(event) {
        this.selectedJudgeModel = event.detail.value || DEFAULT_MODEL;
    }

    handleApplyModeChange(event) {
        this.applyMode = event.detail.value || APPLY_MODE_REPLACE;
    }

    handleMaxIterationsChange(event) {
        this.maxIterations = event.detail.value || String(DEFAULT_MAX_ITERATIONS);
    }

    async handleRefreshPastRunDetails() {
        if (!this.selectedPastRunId || this.isRefreshingPastRun) return;
        this.isRefreshingPastRun = true;
        try {
            await this._loadPastRunDetails(this.selectedPastRunId);
            await this.loadAutopilotRuns();
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to refresh', 'error');
        } finally {
            this.isRefreshingPastRun = false;
        }
    }

    async handlePastRunChange(event) {
        const runId = event.detail.value || '';
        this.selectedPastRunId = runId;
        this.pastRunDetails = null;
        if (!runId) return;
        await this._loadPastRunDetails(runId);
    }

    async _loadPastRunDetails(runId) {
        try {
            const details = await getAutopilotRunDetails({ autopilotRunId: runId });
            if (!details || !details.id) return;
            const secs = details.durationSeconds != null ? Number(details.durationSeconds) : 0;
            const mins = Math.floor(secs / 60);
            const hrs = Math.floor(mins / 60);
            const durationFormatted = hrs > 0
                ? `${hrs}h ${mins % 60}m`
                : mins > 0 ? `${mins}m ${secs % 60}s` : `${secs}s`;
            this.pastRunDetails = {
                status: details.status || ', ',
                finalPassRate: details.finalPassRate != null ? details.finalPassRate : ', ',
                totalIterations: details.totalIterations != null ? details.totalIterations : 0,
                maxIterations: details.maxIterations != null ? details.maxIterations : ', ',
                durationFormatted,
                startedAt: details.startedAt || ', ',
                completedAt: details.completedAt || ', ',
                errorMessage: details.errorMessage || '',
                iterations: (details.iterations || []).map((it, idx) => ({
                    ...it,
                    id: it.id || `iter-${idx}`,
                    iteration: it.iteration != null ? it.iteration : idx + 1,
                    passed: it.passed != null ? it.passed : 0,
                    total: it.total != null ? it.total : 0,
                    passRate: it.passRate != null ? it.passRate : 0,
                    timestamp: it.timestamp || ''
                })),
                logs: (details.logs || []).map((lg, idx) => ({
                    ...lg,
                    id: lg.id || `log-${idx}`,
                    phase: lg.phase || '',
                    message: lg.message || '',
                    timestamp: lg.timestamp || ''
                }))
            };
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to load run details', 'error');
        }
    }

    addLog(phase, message) {
        const entry = {
            id: `log-${Date.now()}-${Math.random().toString(36).slice(2)}`,
            phase,
            message,
            timestamp: new Date().toLocaleTimeString()
        };
        this.logEntries = [...this.logEntries, entry];
        if (this.sessionId) {
            appendAutopilotLog({ sessionId: this.sessionId, phase, message }).catch(() => {});
        }
    }

    addLogLocal(phase, message) {
        const entry = {
            id: `log-${Date.now()}-${Math.random().toString(36).slice(2)}`,
            phase,
            message,
            timestamp: new Date().toLocaleTimeString()
        };
        this.logEntries = [...this.logEntries, entry];
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
