import { LightningElement, api, track } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import captureDebugLogs from '@salesforce/apex/AftcController.captureDebugLogs';
import getDebugLogBody from '@salesforce/apex/AftcController.getDebugLogBody';
import getCallTree from '@salesforce/apex/AftcController.getCallTree';
import getApexLogMetadata from '@salesforce/apex/AftcController.getApexLogMetadata';
import queryAgentEventLogs from '@salesforce/apex/AftcController.queryAgentEventLogs';
import analyzeDebugLogWithLLM from '@salesforce/apex/AftcController.analyzeDebugLogWithLLM';
import getModelOptions from '@salesforce/apex/AftcController.getModelOptions';
import { DEFAULT_MODEL } from 'c/modelOptions';

export default class AftcDebugAnalyzer extends LightningElement {
    @api recordId;
    @api agentId;
    @api contextMode = 'agent';

    @track logEntries = [];
    @track apexLogs = [];
    @track analysisResult = null;
    @track callTree = [];
    @track logMetadata = null;
    modelOptions = [];

    logSource = 'agent_event';
    activeFilter = 'all';
    logView = 'stream';
    bulkCapture = true;
    autoParse = true;
    selectedModel = DEFAULT_MODEL;

    isCapturing = false;
    isAnalyzing = false;
    isRefreshing = false;
    selectedApexLogId = '';

    connectedCallback() {
        this.loadModelOptions();
    }

    async loadModelOptions() {
        try {
            this.modelOptions = await getModelOptions();
        } catch (e) {
            this.modelOptions = [];
        }
    }

    get effectiveAgentId() {
        return this.agentId || this.recordId || '';
    }

    // --- Log Source ---

    get logSourceOptions() {
        return [
            { label: 'Agent Event Log', value: 'agent_event' },
            { label: 'Apex Log', value: 'apex' }
        ];
    }

    get isApexSource() {
        return this.logSource === 'apex';
    }

    get isAgentEventSource() {
        return this.logSource === 'agent_event';
    }

    get showCallTree() {
        return this.isApexSource && this.logView === 'tree' && this.callTree.length > 0;
    }

    get showLogStream() {
        return this.logView === 'stream';
    }

    get isCallTreeAvailable() {
        return this.isApexSource && this.selectedApexLogId && this.hasEntries;
    }

    get refreshButtonDisabled() {
        return this.isRefreshing || this.isCapturing;
    }

    get viewToggleItems() {
        return [
            { id: 'stream', label: 'Log Stream', isActive: this.logView === 'stream', pillClass: this.logView === 'stream' ? 'filter-pill filter-pill-active' : 'filter-pill' },
            { id: 'tree', label: 'Call Tree', isActive: this.logView === 'tree', pillClass: this.logView === 'tree' ? 'filter-pill filter-pill-active' : 'filter-pill' }
        ];
    }

    get callTreeWithKeys() {
        return (this.callTree || []).map((n, i) => ({ ...n, key: `root-${i}-${n.name}` }));
    }

    get rootDepth() {
        return 0;
    }

    get hasCallTreeData() {
        return (this.callTree || []).length > 0;
    }

    // --- Apex Log Selection ---

    get apexLogOptions() {
        return this.apexLogs.map(log => {
            const user = log.LogUserName || '';
            const suffix = user ? ` • ${user}` : '';
            return {
                label: `${log.Operation || 'Log'} - ${log.Status || ''} (${log.LogLength || 0} bytes)${suffix}`,
                value: log.Id
            };
        });
    }

    get hasApexLogs() {
        return this.apexLogs.length > 0;
    }

    // --- Filters ---

    get filterItems() {
        return [
            { id: 'all', label: 'All', isActive: this.activeFilter === 'all', pillClass: this.activeFilter === 'all' ? 'filter-pill filter-pill-active' : 'filter-pill' },
            { id: 'error', label: 'Error', isActive: this.activeFilter === 'error', pillClass: this.activeFilter === 'error' ? 'filter-pill filter-pill-active' : 'filter-pill' },
            { id: 'warn', label: 'Warn', isActive: this.activeFilter === 'warn', pillClass: this.activeFilter === 'warn' ? 'filter-pill filter-pill-active' : 'filter-pill' },
            { id: 'info', label: 'Info', isActive: this.activeFilter === 'info', pillClass: this.activeFilter === 'info' ? 'filter-pill filter-pill-active' : 'filter-pill' },
            { id: 'debug', label: 'Debug', isActive: this.activeFilter === 'debug', pillClass: this.activeFilter === 'debug' ? 'filter-pill filter-pill-active' : 'filter-pill' }
        ];
    }

    get filteredEntries() {
        if (this.activeFilter === 'all') return this.logEntries;
        return this.logEntries.filter(e => e.level === this.activeFilter);
    }

    get displayEntries() {
        return this.filteredEntries.map((e, idx) => ({
            ...e,
            key: `entry-${idx}`,
            levelClass: `level-badge level-${e.level}`,
            levelLabel: (e.level || 'info').toUpperCase(),
            isError: e.level === 'error',
            isWarn: e.level === 'warn',
            isDebug: e.level === 'debug',
            isInfo: e.level === 'info'
        }));
    }

    get hasEntries() {
        return this.logEntries.length > 0;
    }

    get hasFilteredEntries() {
        return this.filteredEntries.length > 0;
    }

    // --- Log Metadata ---

    get hasLogMetadata() {
        return this.logMetadata != null && this.metadataItems.length > 0;
    }

    get metadataItems() {
        if (!this.logMetadata) return [];
        const m = this.logMetadata;
        const items = [];
        if (m.capturedBy) items.push({ label: 'Captured by', value: m.capturedBy });
        if (m.capturedAt) items.push({ label: 'Date/Time', value: m.capturedAt });
        if (m.source === 'apex') {
            if (m.operation) items.push({ label: 'Operation', value: m.operation });
            if (m.status) items.push({ label: 'Status', value: m.status });
            if (m.logLength != null) items.push({ label: 'Size', value: `${m.logLength} bytes` });
            if (m.durationMs != null) items.push({ label: 'Duration', value: `${m.durationMs} ms` });
        } else {
            if (m.eventCount != null) items.push({ label: 'Events', value: String(m.eventCount) });
            if (m.firstEventDate) items.push({ label: 'From', value: m.firstEventDate });
            if (m.lastEventDate) items.push({ label: 'To', value: m.lastEventDate });
        }
        return items;
    }

    // --- Summary Counts ---

    get infoCount() {
        return String(this.logEntries.filter(e => e.level === 'info').length);
    }

    get debugCount() {
        return String(this.logEntries.filter(e => e.level === 'debug').length);
    }

    get warnCount() {
        return String(this.logEntries.filter(e => e.level === 'warn').length);
    }

    get errorCount() {
        return String(this.logEntries.filter(e => e.level === 'error').length);
    }

    get totalEntryCount() {
        return String(this.logEntries.length);
    }

    // --- Analysis ---

    get hasAnalysis() {
        return !!this.analysisResult;
    }

    get logHealthStatus() {
        return this.logEntries.filter(e => e.level === 'error').length === 0 ? 'pass' : 'warn';
    }

    get analyzeDisabled() {
        return this.isAnalyzing || this.logEntries.length === 0;
    }

    // --- Event Handlers ---

    handleLogSourceChange(event) {
        this.logSource = event.detail.value;
        this.logEntries = [];
        this.analysisResult = null;
        this.apexLogs = [];
        this.selectedApexLogId = '';
        this.callTree = [];
        this.logMetadata = null;
        this.logView = 'stream';
    }

    handleFilterClick(event) {
        this.activeFilter = event.currentTarget.dataset.filter;
    }

    handleViewToggle(event) {
        this.logView = event.currentTarget.dataset.view;
        if (this.logView === 'tree' && this.callTree.length === 0 && this.selectedApexLogId) {
            this.loadCallTree();
        }
    }

    handleBulkCaptureChange(event) {
        this.bulkCapture = event.target.checked;
    }

    handleAutoParseChange(event) {
        this.autoParse = event.target.checked;
    }

    handleModelChange(event) {
        this.selectedModel = event.detail.value;
    }

    handleApexLogChange(event) {
        this.selectedApexLogId = event.detail.value;
        this.loadApexLogBody();
    }

    // --- Capture Logs ---

    async handleRefresh() {
        if (this.isCapturing || this.isRefreshing) return;
        this.isRefreshing = true;
        try {
            await this.handleCaptureLogs();
        } finally {
            this.isRefreshing = false;
        }
    }

    async handleCaptureLogs() {
        this.isCapturing = true;
        this.analysisResult = null;
        try {
            if (this.logSource === 'apex') {
                const logs = await captureDebugLogs({ limitCount: this.bulkCapture ? 50 : 10 });
                this.apexLogs = logs || [];
                if (this.apexLogs.length > 0) {
                    this.selectedApexLogId = this.apexLogs[0].Id;
                    if (this.autoParse) {
                        await this.loadApexLogBody();
                    }
                } else {
                    this.logEntries = [];
                    this.logMetadata = null;
                    this.showToast('Info', 'No Apex debug logs found', 'info');
                }
            } else {
                const result = await queryAgentEventLogs({
                    limitCount: this.bulkCapture ? 100 : 25,
                    conversationDefinitionId: null
                });
                this.logEntries = result?.entries || [];
                this.logMetadata = result?.metadata || null;
                if (this.logEntries.length === 0) {
                    this.showToast('Info', 'No agent event logs found', 'info');
                }
            }
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to capture logs', 'error');
        } finally {
            this.isCapturing = false;
        }
    }

    async loadApexLogBody() {
        if (!this.selectedApexLogId) return;
        this.isCapturing = true;
        this.callTree = [];
        try {
            const [entries, tree, metadata] = await Promise.all([
                getDebugLogBody({ logId: this.selectedApexLogId }),
                getCallTree({ logId: this.selectedApexLogId }),
                getApexLogMetadata({ logId: this.selectedApexLogId })
            ]);
            this.logEntries = entries || [];
            this.callTree = tree || [];
            this.logMetadata = metadata || null;
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to load log body', 'error');
        } finally {
            this.isCapturing = false;
        }
    }

    async loadCallTree() {
        if (!this.selectedApexLogId) return;
        try {
            const tree = await getCallTree({ logId: this.selectedApexLogId });
            this.callTree = tree || [];
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to load call tree', 'error');
        }
    }

    // --- LLM Analysis ---

    async handleAnalyze() {
        if (this.logEntries.length === 0) {
            this.showToast('Info', 'Capture logs first before analyzing', 'info');
            return;
        }
        this.isAnalyzing = true;
        try {
            const logBody = this.logEntries
                .map(e => e.raw || e.message || '')
                .join('\n')
                .substring(0, 20000);

            const result = await analyzeDebugLogWithLLM({
                logBody: logBody,
                modelName: this.selectedModel
            });
            this.analysisResult = result;
        } catch (error) {
            this.showToast('Error', error.body?.message || 'LLM analysis failed', 'error');
        } finally {
            this.isAnalyzing = false;
        }
    }

    // --- Utilities ---

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
