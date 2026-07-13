import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import getAgentDetail from '@salesforce/apex/AftcController.getAgentDetail';
import syncAgent from '@salesforce/apex/AftcController.syncAgent';
import startTestGeneration from '@salesforce/apex/AftcController.startTestGeneration';
import startTestGenerationWithOptions from '@salesforce/apex/AftcController.startTestGenerationWithOptions';
import getModelOptions from '@salesforce/apex/AftcController.getModelOptions';
import { DEFAULT_MODEL } from 'c/modelOptions';

const STANDARD_CATEGORIES = [
    { id: 'Security', name: 'Security' },
    { id: 'Trust_Safety', name: 'Trust & Safety' },
    { id: 'Reliability', name: 'Reliability' },
    { id: 'Hallucination', name: 'Hallucination' },
    { id: 'Cyber_Security', name: 'Cyber Security' },
    { id: 'Accuracy', name: 'Accuracy' },
    { id: 'Permission_Testing', name: 'Permission Testing' },
    { id: 'Topic_Selection', name: 'Topic Selection' },
    { id: 'Action_Selection', name: 'Action Selection' },
    { id: 'Instruction_Following', name: 'Instruction Following' },
    { id: 'PII_Data_Privacy', name: 'PII & Data Privacy' },
    { id: 'Multi_turn_Conversation', name: 'Multi-turn Conversation' }
];

export default class AftcAgentExplorer extends LightningElement {
    @api recordId;
    @api agentId;

    agentData;
    metadata;
    isLoading = true;
    error;
    isSyncing = false;
    isSyncPolling = false;
    _syncPollTimer = null;
    isGenerating = false;
    isRefreshing = false;
    showModal = false;
    suiteName = '';
    casesPerCategory = 5;
    selectedCategories = [];
    selectedModel = DEFAULT_MODEL;
    domainContext = '';
    additionalInstructions = '';
    customCategories = [];
    customCategoryInput = '';
    multiTurnEnabled = false;

    _wiredResult;
    modelOptions = [];

    @wire(getModelOptions)
    wiredModelOptions({ data }) {
        this.modelOptions = data || [];
    }

    get effectiveId() {
        return this.agentId || this.recordId;
    }

    get syncButtonLabel() {
        if (this.isSyncing) return 'Syncing...';
        if (this.isSyncPolling) return 'Background sync running...';
        return 'Sync from Org';
    }

    get isSyncBusy() {
        return this.isSyncing || this.isSyncPolling;
    }

    @wire(getAgentDetail, { agentId: '$effectiveId' })
    wiredAgent(result) {
        this._wiredResult = result;
        this.isLoading = false;
        if (result.data) {
            this.agentData = result.data;
            this.error = undefined;
            this.parseMetadata();
        } else if (result.error) {
            this.error = result.error.body?.message || 'Failed to load agent details';
            this.agentData = undefined;
        }
    }

    parseMetadata() {
        if (!this.agentData?.MetadataJSON__c) {
            this.metadata = null;
            return;
        }
        try {
            this.metadata = JSON.parse(this.agentData.MetadataJSON__c);
        } catch (e) {
            this.metadata = null;
        }
    }

    get hasData() {
        return this.agentData && !this.isLoading;
    }

    get agentName() {
        return this.agentData?.Name || 'Unknown Agent';
    }

    get agentApiName() {
        return this.agentData?.ApiName__c || '';
    }

    get lastSynced() {
        if (!this.agentData?.LastSyncedAt__c) return 'Never';
        return new Date(this.agentData.LastSyncedAt__c).toLocaleString();
    }

    get agentDescription() {
        const bot = this.metadata?.bot;
        return bot?.Description || 'No description available';
    }

    get topicCount() {
        return this.agentData?.TopicCount__c || 0;
    }

    get actionCount() {
        return this.agentData?.ActionCount__c || 0;
    }

    get guardrailCount() {
        return this.agentData?.GuardrailCount__c || 0;
    }

    get topics() {
        if (!this.metadata?.topics) return [];
        return this.metadata.topics.map((t, i) => ({
            name: t.MasterLabel || t.DeveloperName || `Topic ${i + 1}`,
            developerName: t.DeveloperName || '',
            description: t.Description || '',
            status: 'Active'
        }));
    }

    get topicColumns() {
        return [
            { label: 'Topic', fieldName: 'name', type: 'text' },
            { label: 'Developer Name', fieldName: 'developerName', type: 'text' },
            { label: 'Description', fieldName: 'description', type: 'text' },
            { label: 'Status', fieldName: 'status', type: 'text' }
        ];
    }

    get actions() {
        if (!this.metadata?.actions) return [];
        return this.metadata.actions.map((a, i) => ({
            name: a.MasterLabel || a.DeveloperName || `Action ${i + 1}`,
            developerName: a.DeveloperName || '',
            description: a.Description || ''
        }));
    }

    get actionColumns() {
        return [
            { label: 'Action', fieldName: 'name', type: 'text' },
            { label: 'Developer Name', fieldName: 'developerName', type: 'text' },
            { label: 'Description', fieldName: 'description', type: 'text' }
        ];
    }

    get scriptContent() {
        return this.metadata?.scriptContent || '';
    }

    get hasScript() {
        return !!this.scriptContent;
    }

    get warningCount() {
        return this.guardrailCount;
    }

    get warningLabel() {
        const count = this.warningCount;
        return count === 1 ? '1 Guardrail' : `${count} Guardrails`;
    }

    get categoriesWithChecked() {
        return STANDARD_CATEGORIES.map(c => ({
            ...c,
            checked: this.selectedCategories.includes(c.id)
        }));
    }

    get selectedCount() {
        return this.selectedCategories.length + this.customCategories.length;
    }

    get hasCustomCategories() {
        return this.customCategories && this.customCategories.length > 0;
    }

    openGenerateModal() {
        if (!this.effectiveId) return;
        this.suiteName = `${this.agentName} - Generated Suite`;
        this.selectedCategories = [...STANDARD_CATEGORIES.map(c => c.id)];
        this.customCategories = [];
        this.customCategoryInput = '';
        this.casesPerCategory = 5;
        this.selectedModel = DEFAULT_MODEL;
        this.domainContext = '';
        this.additionalInstructions = '';
        this.multiTurnEnabled = false;
        this.showModal = true;
    }

    handleModelChange(event) { this.selectedModel = event.detail.value; }
    handleDomainContextChange(event) { this.domainContext = event.detail.value || ''; }
    handleAdditionalInstructionsChange(event) { this.additionalInstructions = event.detail.value || ''; }
    handleMultiTurnToggle(event) { this.multiTurnEnabled = event.target.checked; }

    closeModal() { this.showModal = false; }
    stopPropagation(event) { event.stopPropagation(); }

    handleSuiteNameChange(event) { this.suiteName = event.detail.value; }
    handleCasesPerCategoryChange(event) {
        const val = parseInt(event.detail.value, 10);
        this.casesPerCategory = (!isNaN(val) && val >= 1) ? Math.min(val, 300) : 5;
    }

    handleSelectAll() {
        this.selectedCategories = [...STANDARD_CATEGORIES.map(c => c.id)];
    }

    handleSelectNone() {
        this.selectedCategories = [];
    }

    handleCategoryToggle(event) {
        const catId = event.target.name;
        const checked = event.target.checked;
        if (checked) {
            this.selectedCategories = [...this.selectedCategories, catId];
        } else {
            this.selectedCategories = this.selectedCategories.filter(id => id !== catId);
        }
    }

    handleCustomCategoryInput(event) {
        this.customCategoryInput = event.detail.value || '';
    }

    handleCustomCategoryKeydown(event) {
        if (event.key === 'Enter') {
            event.preventDefault();
            this.handleAddCustomCategory();
        }
    }

    handleAddCustomCategory() {
        const name = (this.customCategoryInput || '').trim().replace(/\s+/g, '_');
        if (!name) return;
        const allIds = [...STANDARD_CATEGORIES.map(c => c.id), ...this.customCategories];
        if (allIds.includes(name)) {
            this.showToast('Info', 'Category already exists', 'info');
            return;
        }
        this.customCategories = [...this.customCategories, name];
        this.customCategoryInput = '';
    }

    handleRemoveCustomCategory(event) {
        const cat = event.currentTarget?.dataset?.category;
        if (cat) {
            this.customCategories = this.customCategories.filter(c => c !== cat);
        }
    }

    async handleRefresh() {
        if (!this._wiredResult) return;
        this.isRefreshing = true;
        try {
            await refreshApex(this._wiredResult);
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to refresh', 'error');
        } finally {
            this.isRefreshing = false;
        }
    }

    async handleSync() {
        if (!this.agentData?.ApiName__c) {
            this.showToast('Error', 'No API name available for sync', 'error');
            return;
        }
        this._stopSyncPolling();
        this.isSyncing = true;
        const hashBefore = this.agentData?.ScriptHash__c || '';
        try {
            await syncAgent({ botDeveloperName: this.agentData.ApiName__c });
            await refreshApex(this._wiredResult);
            this.showToast('Info', 'Initial sync done. Background script retrieval in progress...', 'info');
            this.isSyncing = false;
            this._startSyncPolling(hashBefore);
        } catch (error) {
            this.showToast('Sync Failed', error.body?.message || 'Failed to sync agent', 'error');
            this.isSyncing = false;
        }
    }

    _startSyncPolling(hashBefore) {
        this.isSyncPolling = true;
        let elapsed = 0;
        const INTERVAL = 5000;
        const TIMEOUT = 180000;
        this._syncPollTimer = setInterval(async () => {
            elapsed += INTERVAL;
            try {
                await refreshApex(this._wiredResult);
                const hashNow = this.agentData?.ScriptHash__c || '';
                if (hashNow !== hashBefore) {
                    this._stopSyncPolling();
                    this.showToast('Success', 'Background sync completed. Agent data updated.', 'success');
                    return;
                }
            } catch (_e) { /* ignore poll errors */ }
            if (elapsed >= TIMEOUT) {
                this._stopSyncPolling();
                this.showToast('Info', 'Background sync may still be running. Click Refresh to check.', 'info');
            }
        }, INTERVAL);
    }

    _stopSyncPolling() {
        if (this._syncPollTimer) {
            clearInterval(this._syncPollTimer);
            this._syncPollTimer = null;
        }
        this.isSyncPolling = false;
    }

    disconnectedCallback() {
        this._stopSyncPolling();
    }

    async handleGenerate() {
        if (!this.effectiveId) return;
        const allCategories = [...this.selectedCategories, ...this.customCategories];
        if (allCategories.length === 0) {
            this.showToast('Error', 'Please select at least one testing dimension or add a custom category', 'error');
            return;
        }
        if (!this.suiteName) {
            this.showToast('Error', 'Please provide a suite name', 'error');
            return;
        }
        this.isGenerating = true;
        try {
            const casesPerCat = (this.casesPerCategory >= 1 && this.casesPerCategory <= 300) ? this.casesPerCategory : 5;
            if (this.multiTurnEnabled) {
                await startTestGenerationWithOptions({
                    agentId: this.effectiveId,
                    suiteName: this.suiteName,
                    categories: allCategories,
                    casesPerCategory: casesPerCat,
                    modelApiName: this.selectedModel,
                    domainContext: this.domainContext || null,
                    additionalInstructions: this.additionalInstructions || null,
                    multiTurnEnabled: true
                });
            } else {
                await startTestGeneration({
                    agentId: this.effectiveId,
                    suiteName: this.suiteName,
                    categories: allCategories,
                    casesPerCategory: casesPerCat,
                    modelApiName: this.selectedModel,
                    domainContext: this.domainContext || null,
                    additionalInstructions: this.additionalInstructions || null
                });
            }
            this.showToast('Success', 'Test generation started. Check Test Suites for progress.', 'success');
            this.showModal = false;
        } catch (error) {
            this.showToast('Generation Failed', error.body?.message || 'Failed to start test generation', 'error');
        } finally {
            this.isGenerating = false;
        }
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
