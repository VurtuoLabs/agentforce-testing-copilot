import { LightningElement, api } from 'lwc';
import getTestResults from '@salesforce/apex/AftcController.getTestResults';
import getTurnResults from '@salesforce/apex/AftcController.getTurnResults';

export default class AftcVisualTestResults extends LightningElement {
    @api testRunId;

    results = [];
    isLoading = true;
    error = null;

    selectedResult = null;
    showScreenshotModal = false;
    showTurnModal = false;
    turnResults = [];
    isLoadingTurns = false;

    async connectedCallback() {
        await this.loadResults();
    }

    async loadResults() {
        if (!this.testRunId) {
            this.isLoading = false;
            return;
        }
        try {
            const data = await getTestResults({ testRunId: this.testRunId });
            this.results = data.map(r => ({
                id: r.Id,
                name: r.Name,
                testCaseName: r.TestCase__r?.Name || '',
                category: r.TestCase__r?.Category__c || '',
                utterance: r.TestCase__r?.InputUtterance__c || '',
                expectedOutcome: r.TestCase__r?.ExpectedOutcome__c || '',
                status: r.Status__c,
                agentResponse: r.AgentResponse__c || '',
                failureReason: r.FailureReason__c || '',
                screenshotFileId: r.ScreenshotFileId__c || '',
                visualStatus: r.VisualStatus__c || '',
                isMultiTurn: r.IsMultiTurn__c || false,
                turnsPassed: r.TurnsPassed__c || 0,
                turnsTotal: r.TurnsTotal__c || 0,
                latency: r.LatencyMs__c ? `${r.LatencyMs__c}ms` : '--',
                hasScreenshot: !!r.ScreenshotFileId__c,
                screenshotUrl: r.ScreenshotFileId__c
                    ? `/sfc/servlet.shepherd/document/download/${r.ScreenshotFileId__c}`
                    : '',
                statusClass: this._statusClass(r.Status__c),
                statusIcon: r.Status__c === 'Pass' ? 'utility:check' : 'utility:close',
                turnLabel: r.IsMultiTurn__c
                    ? `${r.TurnsPassed__c || 0}/${r.TurnsTotal__c || 0} turns`
                    : '',
                visualStatusClass: this._visualStatusClass(r.VisualStatus__c),
                visualStatusIcon: this._visualStatusIcon(r.VisualStatus__c),
                visualStatusDisplay: r.VisualStatus__c || ', ',
                modalTitle: r.TestCase__r?.Name || r.TestCase__r?.InputUtterance__c || r.Name || 'Screenshot'
            }));
        } catch (err) {
            this.error = err.body?.message || 'Failed to load visual test results';
        } finally {
            this.isLoading = false;
        }
    }

    get hasResults() {
        return this.results && this.results.length > 0;
    }

    get passedCount() {
        return this.results.filter(r => r.status === 'Pass').length;
    }

    get failedCount() {
        return this.results.filter(r => r.status !== 'Pass').length;
    }

    get totalCount() {
        return this.results.length;
    }

    get passRate() {
        if (!this.totalCount) return '0%';
        return `${Math.round((this.passedCount / this.totalCount) * 100)}%`;
    }

    get visualErrorsCount() {
        return this.results.filter(r => {
            const s = (r.visualStatus || '').toLowerCase();
            return s === 'error' || s === 'timeout';
        }).length;
    }

    get hasVisualErrors() {
        return this.visualErrorsCount > 0;
    }

    handleViewScreenshot(event) {
        const resultId = event.currentTarget.dataset.resultid;
        this.selectedResult = this.results.find(r => r.id === resultId);
        this.showScreenshotModal = true;
    }

    closeScreenshotModal() {
        this.showScreenshotModal = false;
        this.selectedResult = null;
    }

    async handleViewTurns(event) {
        const resultId = event.currentTarget.dataset.resultid;
        const result = this.results.find(r => r.id === resultId);
        this.selectedResult = result;
        this.showTurnModal = true;
        this.isLoadingTurns = true;
        this.turnResults = [];

        try {
            const turns = await getTurnResults({ testResultId: resultId });
            this.turnResults = turns.map(t => ({
                id: t.Id,
                turnNumber: t.TurnNumber__c,
                input: t.InputSent__c || '',
                response: t.AgentResponse__c || '',
                status: t.Status__c,
                failureReason: t.FailureReason__c || '',
                latency: t.LatencyMs__c ? `${t.LatencyMs__c}ms` : '--',
                screenshotFileId: t.ScreenshotFileId__c || '',
                hasScreenshot: !!t.ScreenshotFileId__c,
                screenshotUrl: t.ScreenshotFileId__c
                    ? `/sfc/servlet.shepherd/document/download/${t.ScreenshotFileId__c}`
                    : '',
                statusClass: this._statusClass(t.Status__c)
            }));
        } catch (err) {
            console.error('Failed to load turn results:', err);
        } finally {
            this.isLoadingTurns = false;
        }
    }

    closeTurnModal() {
        this.showTurnModal = false;
        this.selectedResult = null;
        this.turnResults = [];
    }

    get hasTurnResults() {
        return this.turnResults && this.turnResults.length > 0;
    }

    stopPropagation(event) {
        event.stopPropagation();
    }

    _statusClass(status) {
        if (status === 'Pass') return 'status-pass';
        if (status === 'Fail') return 'status-fail';
        return 'status-other';
    }

    _visualStatusClass(visualStatus) {
        if (!visualStatus) return 'visual-status-other';
        const s = (visualStatus || '').toLowerCase();
        if (s === 'rendered') return 'visual-status-rendered';
        if (s === 'error') return 'visual-status-error';
        if (s === 'timeout') return 'visual-status-timeout';
        return 'visual-status-other';
    }

    _visualStatusIcon(visualStatus) {
        if (!visualStatus) return 'utility:image';
        const s = (visualStatus || '').toLowerCase();
        if (s === 'rendered') return 'utility:success';
        if (s === 'error') return 'utility:error';
        if (s === 'timeout') return 'utility:warning';
        return 'utility:image';
    }
}
