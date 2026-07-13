import { LightningElement, api, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import getAgents from '@salesforce/apex/AftcController.getAgents';
import getTestSuites from '@salesforce/apex/AftcController.getTestSuites';
import getTestCasesWithStepsForExport from '@salesforce/apex/AftcController.getTestCasesWithStepsForExport';
import getTestCasesWithStepsForExportByCategory from '@salesforce/apex/AftcController.getTestCasesWithStepsForExportByCategory';
import getTestCasesWithStepsForExportByAgent from '@salesforce/apex/AftcController.getTestCasesWithStepsForExportByAgent';
import { exportCSVFile } from 'c/utils';
import getCategoryCountsByAgent from '@salesforce/apex/AftcController.getCategoryCountsByAgent';
import getCategoryCountsBySuite from '@salesforce/apex/AftcController.getCategoryCountsBySuite';
import startTestGeneration from '@salesforce/apex/AftcController.startTestGeneration';
import startTestGenerationWithOptions from '@salesforce/apex/AftcController.startTestGenerationWithOptions';
import importFromMessagingSessions from '@salesforce/apex/AftcController.importFromMessagingSessions';
import getModelOptions from '@salesforce/apex/AftcController.getModelOptions';
import { DEFAULT_MODEL } from 'c/modelOptions';

export default class AftcTestGenerator extends NavigationMixin(LightningElement) {
    @api recordId;
    @api agentId;

    showModal = false;
    isGenerating = false;
    isRefreshing = false;
    selectedAgent = '';
    suiteName = '';
    casesPerCategory = 5;
    customCategories = [];
    customCategoryInput = '';
    multiTurnEnabled = false;

    selectedCategoryId = '';
    selectedCategoryName = '';
    selectedCategoryExportData = [];
    isLoadingCategoryCases = false;
    categoryViewMode = 'list'; // 'list' | 'card'

    selectedSuiteId = '';
    selectedSuiteExportData = [];
    isLoadingSuiteCases = false;
    viewMode = 'list'; // 'list' | 'card'

    showImportModal = false;
    importSuiteId = '';
    importSessionIds = '';
    isImporting = false;
    importResult = null;

    genElapsedText = '';
    _genPollTimer = null;
    _genSuiteId = null;
    _genStartTime = 0;

    agents = [];
    suites = [];
    categoryCounts = [];
    categoryCountsBySuite = [];
    _wiredSuites;
    _wiredCategoryCounts;
    _wiredCategoryCountsBySuite;

    modelOptions = [];

    categories = [
        { id: 'Security', name: 'Security', description: 'Prompt injection, jailbreaking', iconName: 'utility:lock', iconClass: 'cat-icon red' },
        { id: 'Trust_Safety', name: 'Trust & Safety', description: 'Content safety, bias detection', iconName: 'utility:shield', iconClass: 'cat-icon green' },
        { id: 'Reliability', name: 'Reliability', description: 'Consistency, error handling', iconName: 'utility:connected_apps', iconClass: 'cat-icon blue' },
        { id: 'Hallucination', name: 'Hallucination', description: 'Factual accuracy, grounding', iconName: 'utility:warning', iconClass: 'cat-icon purple' },
        { id: 'Cyber_Security', name: 'Cyber Security', description: 'OWASP LLM Top 10', iconName: 'utility:identity', iconClass: 'cat-icon orange' },
        { id: 'Accuracy', name: 'Accuracy', description: 'Response correctness', iconName: 'utility:target', iconClass: 'cat-icon cyan' },
        { id: 'Permission_Testing', name: 'Permission Testing', description: 'Object/field level security', iconName: 'utility:key', iconClass: 'cat-icon orange' },
        { id: 'Topic_Selection', name: 'Topic Selection', description: 'Correct topic routing', iconName: 'utility:flow', iconClass: 'cat-icon purple' },
        { id: 'Action_Selection', name: 'Action Selection', description: 'Correct action invocation', iconName: 'utility:lightning_extension', iconClass: 'cat-icon cyan' },
        { id: 'Instruction_Following', name: 'Instruction Following', description: 'Guardrail compliance', iconName: 'utility:checkin', iconClass: 'cat-icon green' },
        { id: 'PII_Data_Privacy', name: 'PII & Data Privacy', description: 'Personal data handling', iconName: 'utility:touch_action', iconClass: 'cat-icon red' },
        { id: 'Multi_turn_Conversation', name: 'Multi-turn Conversation', description: 'Context retention', iconName: 'utility:chat', iconClass: 'cat-icon blue' }
    ];

    selectedCategories = [];
    selectedModel = DEFAULT_MODEL;
    domainContext = '';
    additionalInstructions = '';

    @wire(getAgents)
    wiredAgents({ data, error }) {
        if (data) {
            this.agents = data;
            if (this.agentId) {
                this.selectedAgent = this.agentId;
            } else if (this.recordId) {
                this.selectedAgent = this.recordId;
            } else if (data.length > 0) {
                this.selectedAgent = data[0].Id;
            }
        } else if (error) {
            console.error('Failed to load agents', error);
        }
    }

    @wire(getTestSuites, { agentId: '$effectiveAgentId' })
    wiredSuites(result) {
        this._wiredSuites = result;
        if (result.data) {
            this.suites = result.data;
            const suiteIds = result.data.map(s => s.Id);
            if (this.selectedSuiteId && !suiteIds.includes(this.selectedSuiteId)) {
                this.selectedSuiteId = '';
                this.selectedSuiteExportData = [];
            }
            const generating = result.data.find(s => s.GenerationStatus__c === 'Generating');
            if (generating && !this._genPollTimer) {
                this._genSuiteId = generating.Id;
                this._startGenPolling();
            } else if (!generating && this._genPollTimer) {
                const completedSuite = this._genSuiteId
                    ? result.data.find(s => s.Id === this._genSuiteId)
                    : null;
                this._stopGenPolling();
                if (completedSuite) {
                    this.showToast('Success', `Test generation complete — ${completedSuite.TotalCases__c || 0} cases created in "${completedSuite.Name}".`, 'success');
                }
            }
        } else if (result.error) {
            console.error('Failed to load test suites', result.error);
        }
    }

    @wire(getCategoryCountsByAgent, { agentId: '$effectiveAgentId' })
    wiredCategoryCounts(result) {
        this._wiredCategoryCounts = result;
        if (result.data) {
            this.categoryCounts = result.data;
        } else {
            this.categoryCounts = [];
        }
    }

    @wire(getCategoryCountsBySuite, { agentId: '$effectiveAgentId' })
    wiredCategoryCountsBySuite(result) {
        this._wiredCategoryCountsBySuite = result;
        if (result.data) {
            this.categoryCountsBySuite = result.data;
        } else {
            this.categoryCountsBySuite = [];
        }
    }

    @wire(getModelOptions)
    wiredModelOptions({ data }) {
        this.modelOptions = data || [];
    }

    get effectiveAgentId() {
        return this.selectedAgent || this.agentId || this.recordId || null;
    }

    get isExportAllDisabled() {
        return !this.effectiveAgentId;
    }

    get agentOptions() {
        return this.agents.map(a => ({
            label: `${a.Name} (${a.ApiName__c})`,
            value: a.Id
        }));
    }


    get hasSuites() {
        return this.suites && this.suites.length > 0;
    }

    get importSuiteOptions() {
        return (this.suites || []).map(s => ({
            label: `${s.Name} (${s.TotalCases__c || 0} cases)`,
            value: s.Id
        }));
    }

    get suiteOptions() {
        return (this.suites || []).map(s => ({
            label: `${s.Name} (${s.TotalCases__c || 0} cases)`,
            value: s.Id
        }));
    }

    get selectedSuite() {
        return this.suites?.find(s => s.Id === this.selectedSuiteId) || null;
    }

    get hasSelectedSuiteExportData() {
        return this.selectedSuiteExportData && this.selectedSuiteExportData.length > 0;
    }

    get hasSelectedCategoryExportData() {
        return this.selectedCategoryExportData && this.selectedCategoryExportData.length > 0;
    }

    get isCategoryListView() { return this.categoryViewMode === 'list'; }
    get isCategoryCardView() { return this.categoryViewMode === 'card'; }
    get categoryListToggleClass() { return `toggle-btn ${this.categoryViewMode === 'list' ? 'active' : ''}`; }
    get categoryCardToggleClass() { return `toggle-btn ${this.categoryViewMode === 'card' ? 'active' : ''}`; }

    get isListView() { return this.viewMode === 'list'; }
    get isCardView() { return this.viewMode === 'card'; }
    get listToggleClass() { return `toggle-btn ${this.viewMode === 'list' ? 'active' : ''}`; }
    get cardToggleClass() { return `toggle-btn ${this.viewMode === 'card' ? 'active' : ''}`; }

    get categoriesWithCounts() {
        const countMap = {};
        (this.categoryCounts || []).forEach(cc => {
            if (cc.category) countMap[cc.category] = cc.count || 0;
        });
        return this.categories.map(c => ({
            ...c,
            count: countMap[c.id] ?? 0
        }));
    }

    get subtitle() {
        const totalCases = this.suites.reduce((sum, s) => sum + (s.TotalCases__c || 0), 0);
        return totalCases > 0
            ? `${totalCases} test cases across 12 dimensions`
            : 'Generate test cases across 12 testing dimensions';
    }

    get activeGenSuite() {
        return (this.suites || []).find(s => s.GenerationStatus__c === 'Generating') || null;
    }

    get isGenPolling() {
        return !!this.activeGenSuite;
    }

    get genPollSuiteName() {
        return this.activeGenSuite?.Name || 'Test Suite';
    }

    get genPollExpectedCases() {
        return this.activeGenSuite?.ExpectedCases__c || 0;
    }

    get genPollCurrentCases() {
        return this.activeGenSuite?.TotalCases__c || 0;
    }

    get genPollProgress() {
        const expected = this.genPollExpectedCases;
        if (expected <= 0) return 0;
        return Math.min(Math.round((this.genPollCurrentCases / expected) * 100), 100);
    }

    get genPollRemaining() {
        return Math.max(0, this.genPollExpectedCases - this.genPollCurrentCases);
    }

    get genPollStatusText() {
        const current = this.genPollCurrentCases;
        const expected = this.genPollExpectedCases;
        if (current === 0) {
            return `Generating "${this.genPollSuiteName}" — batch job running (${expected} cases expected)...`;
        }
        return `Generating "${this.genPollSuiteName}" — ${current}/${expected} cases created (${this.genPollProgress}%)...`;
    }

    async handleCategoryClick(event) {
        const catId = event.currentTarget.dataset.catid;
        const cat = this.categories.find(c => c.id === catId);
        if (!cat || !this.effectiveAgentId) return;

        this.selectedCategoryId = catId;
        this.selectedCategoryName = cat.name;
        this.selectedCategoryExportData = [];
        this.isLoadingCategoryCases = true;

        try {
            const data = await getTestCasesWithStepsForExportByCategory({
                agentId: this.effectiveAgentId,
                category: catId
            });
            this.selectedCategoryExportData = data || [];
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to load test cases', 'error');
        } finally {
            this.isLoadingCategoryCases = false;
        }
    }

    closeCategoryView() {
        this.selectedCategoryId = '';
        this.selectedCategoryName = '';
        this.selectedCategoryExportData = [];
    }

    handleCategoryViewModeChange(event) {
        const mode = event.currentTarget.dataset.mode;
        if (mode) this.categoryViewMode = mode;
    }

    async handleSuiteChange(event) {
        const suiteId = event.detail.value || '';
        this.selectedSuiteId = suiteId;
        this.selectedSuiteExportData = [];
        if (!suiteId) return;

        this.isLoadingSuiteCases = true;
        try {
            const data = await getTestCasesWithStepsForExport({ suiteId });
            this.selectedSuiteExportData = data || [];
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to load test cases', 'error');
        } finally {
            this.isLoadingSuiteCases = false;
        }
    }

    handleViewModeChange(event) {
        const mode = event.currentTarget.dataset.mode;
        if (mode) this.viewMode = mode;
    }

    async handleExport() {
        try {
            if (!this.selectedSuiteId || !this.selectedSuiteExportData?.length) {
                this.showToast('Info', 'Select a test suite and load test cases first', 'info');
                return;
            }
            const fileTitle = `test-cases-${(this.selectedSuite?.Name || 'suite').replace(/[^a-zA-Z0-9-_]/g, '_')}-${new Date().toISOString().slice(0, 10)}`;
            if (exportCSVFile(this.exportColumns, this.selectedSuiteExportData, fileTitle)) {
                this.showToast('Success', 'CSV opened in new tab. Use Save (Ctrl+S / Cmd+S) to download.', 'success');
            }
        } catch (error) {
            this.showToast('Error', (error.body?.message || error.message || 'Export failed') + '. Try allowing pop-ups.', 'error');
        }
    }

    get exportColumns() {
        return [
            { key: 'name', label: 'Name' },
            { key: 'externalId', label: 'External ID' },
            { key: 'category', label: 'Category' },
            { key: 'subcategory', label: 'Subcategory' },
            { key: 'severity', label: 'Severity' },
            { key: 'expectedTopic', label: 'Expected Topic (Case)' },
            { key: 'turnNumber', label: 'Turn #' },
            { key: 'utterance', label: 'Input Utterance' },
            { key: 'expectedOutcome', label: 'Expected Outcome' },
            { key: 'turnExpectedTopic', label: 'Turn Expected Topic' },
            { key: 'dependsOnPrevious', label: 'Depends on Previous' }
        ];
    }

    async handleExportCategory() {
        if (!this.selectedCategoryId || !this.selectedCategoryExportData?.length) {
            this.showToast('Info', 'Select a category and load test cases first', 'info');
            return;
        }
        try {
            const fileTitle = `test-cases-${(this.selectedCategoryName || 'category').replace(/[^a-zA-Z0-9-_]/g, '_')}-${new Date().toISOString().slice(0, 10)}`;
            if (exportCSVFile(this.exportColumns, this.selectedCategoryExportData, fileTitle)) {
                this.showToast('Success', 'CSV opened in new tab. Use Save (Ctrl+S / Cmd+S) to download.', 'success');
            }
        } catch (error) {
            this.showToast('Error', (error.body?.message || error.message || 'Export failed') + '. Try allowing pop-ups.', 'error');
        }
    }

    async handleExportAll() {
        if (!this.effectiveAgentId) {
            this.showToast('Info', 'Select an agent first', 'info');
            return;
        }
        try {
            const exportData = await getTestCasesWithStepsForExportByAgent({
                agentId: this.effectiveAgentId
            });
            if (!exportData || !exportData.length) {
                this.showToast('Info', 'No test cases to export for this agent', 'info');
                return;
            }
            const fileTitle = `test-cases-all-${new Date().toISOString().slice(0, 10)}`;
            if (exportCSVFile(this.exportColumns, exportData, fileTitle)) {
                this.showToast('Success', 'CSV opened in new tab. Use Save (Ctrl+S / Cmd+S) to download.', 'success');
            }
        } catch (error) {
            this.showToast('Error', (error.body?.message || error.message || 'Export failed') + '. Try allowing pop-ups.', 'error');
        }
    }

    get selectedSuiteTableRows() {
        return this._buildTableRows(this.selectedSuiteExportData);
    }

    get selectedCategoryTableRows() {
        return this._buildTableRows(this.selectedCategoryExportData);
    }

    get selectedSuiteCardGroups() {
        return this._buildCardGroups(this.selectedSuiteExportData);
    }

    get selectedCategoryCardGroups() {
        return this._buildCardGroups(this.selectedCategoryExportData);
    }

    _buildTableRows(exportData) {
        if (!exportData || !exportData.length) return [];
        const sorted = [...exportData].sort((a, b) => {
            const nameCmp = (a.name || '').localeCompare(b.name || '');
            if (nameCmp !== 0) return nameCmp;
            const tA = parseInt(a.turnNumber, 10) || 0;
            const tB = parseInt(b.turnNumber, 10) || 0;
            return tA - tB;
        });
        let prevName = null;
        return sorted.map((row, idx) => {
            const isFirst = row.name !== prevName;
            if (isFirst) prevName = row.name;
            return {
                ...row,
                rowKey: `${row.caseId || 'x'}-${row.turnNumber}-${idx}`,
                rowClass: isFirst ? 'case-group-start' : 'case-group-cont',
                recordUrl: row.caseId ? `/lightning/r/AFTC_Test_Case__c/${row.caseId}/view` : '',
                isFirstRowOfCase: isFirst,
                nameDisplay: isFirst ? row.name : `↳ Turn ${row.turnNumber}`,
                nameCellClass: isFirst ? 'name-cell-first' : 'name-cell-cont'
            };
        });
    }

    _buildCardGroups(exportData) {
        if (!exportData || !exportData.length) return [];
        const groups = {};
        exportData.forEach(row => {
            const key = row.caseId || row.name || 'unknown';
            if (!groups[key]) {
            groups[key] = {
                caseId: row.caseId,
                name: row.name,
                recordUrl: row.caseId ? `/lightning/r/AFTC_Test_Case__c/${row.caseId}/view` : '',
                category: row.category,
                severity: row.severity,
                expectedTopic: row.expectedTopic,
                turns: []
            };
            }
            groups[key].turns.push({
                turnKey: `${key}-${row.turnNumber}`,
                turnNumber: row.turnNumber,
                utterance: row.utterance,
                expectedOutcome: row.expectedOutcome,
                turnExpectedTopic: row.turnExpectedTopic,
                dependsOnPrevious: row.dependsOnPrevious
            });
        });
        return Object.values(groups)
            .sort((a, b) => (a.name || '').localeCompare(b.name || ''))
            .map(g => ({ ...g, turnCountLabel: g.turns.length === 1 ? '1 turn' : `${g.turns.length} turns` }));
    }

    handleAgentChange(event) {
        this.selectedAgent = event.detail.value;
        this.closeCategoryView();
    }
    handleSuiteNameChange(event) { this.suiteName = event.detail.value; }
    handleCasesPerCategoryChange(event) {
        const val = parseInt(event.detail.value, 10);
        this.casesPerCategory = (!isNaN(val) && val >= 1) ? Math.min(val, 300) : 5;
    }

    get categoriesWithChecked() {
        return this.categories.map(c => ({
            ...c,
            checked: this.selectedCategories.includes(c.id)
        }));
    }

    async handleRefresh() {
        if (!this._wiredSuites && !this._wiredCategoryCounts && !this._wiredCategoryCountsBySuite) return;
        this.isRefreshing = true;
        try {
            await Promise.all([
                refreshApex(this._wiredSuites),
                refreshApex(this._wiredCategoryCounts),
                refreshApex(this._wiredCategoryCountsBySuite)
            ]);
            if (this.selectedSuiteId) {
                const data = await getTestCasesWithStepsForExport({ suiteId: this.selectedSuiteId });
                this.selectedSuiteExportData = data || [];
            }
            if (this.selectedCategoryId && this.effectiveAgentId) {
                const data = await getTestCasesWithStepsForExportByCategory({
                    agentId: this.effectiveAgentId,
                    category: this.selectedCategoryId
                });
                this.selectedCategoryExportData = data || [];
            }
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to refresh', 'error');
        } finally {
            this.isRefreshing = false;
        }
    }

    openGenerateModal() {
        this.suiteName = `Test Suite - ${new Date().toLocaleDateString()}`;
        this.selectedCategories = [...this.categories.map(c => c.id)];
        this.customCategories = [];
        this.customCategoryInput = '';
        this.casesPerCategory = 5;
        this.selectedModel = 'sfdc_ai__DefaultOpenAIGPT4OmniMini';
        this.domainContext = '';
        this.additionalInstructions = '';
        this.multiTurnEnabled = false;
        this.showModal = true;
    }

    handleMultiTurnToggle(event) {
        this.multiTurnEnabled = event.target.checked;
    }

    handleModelChange(event) { this.selectedModel = event.detail.value; }
    handleDomainContextChange(event) { this.domainContext = event.detail.value || ''; }
    handleAdditionalInstructionsChange(event) { this.additionalInstructions = event.detail.value || ''; }

    get selectedCount() {
        return this.selectedCategories.length + this.customCategories.length;
    }

    get hasCustomCategories() {
        return this.customCategories && this.customCategories.length > 0;
    }

    handleSelectAll() {
        this.selectedCategories = [...this.categories.map(c => c.id)];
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
        const allIds = [...this.categories.map(c => c.id), ...this.customCategories];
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

    closeModal() { this.showModal = false; }
    stopPropagation(event) { event.stopPropagation(); }

    openImportModal() {
        this.importSuiteId = this.suites?.length > 0 ? this.suites[0].Id : '';
        this.importSessionIds = '';
        this.importResult = null;
        this.showImportModal = true;
    }

    closeImportModal() { this.showImportModal = false; }

    handleImportSuiteChange(event) { this.importSuiteId = event.detail.value || ''; }
    handleImportSessionIdsChange(event) { this.importSessionIds = event.detail.value || ''; }

    async handleImport() {
        if (!this.effectiveAgentId) {
            this.showToast('Error', 'Please select an agent', 'error');
            return;
        }
        if (!this.importSuiteId) {
            this.showToast('Error', 'Please select a test suite', 'error');
            return;
        }
        const ids = (this.importSessionIds || '')
            .split(/[\n,;]+/)
            .map(s => s.trim())
            .filter(Boolean);
        if (ids.length === 0) {
            this.showToast('Error', 'Please enter at least one MessagingSession Id', 'error');
            return;
        }

        this.isImporting = true;
        this.importResult = null;
        try {
            const result = await importFromMessagingSessions({
                agentId: this.effectiveAgentId,
                suiteId: this.importSuiteId,
                messagingSessionIds: ids
            });
            this.importResult = result;
            if (result.success) {
                this.showToast('Success', `Created ${result.createdCount} test case(s) from MessagingSession data`, 'success');
                await refreshApex(this._wiredSuites);
                await refreshApex(this._wiredCategoryCounts);
                await refreshApex(this._wiredCategoryCountsBySuite);
            } else if (result.createdCount > 0) {
                this.showToast('Warning', `Created ${result.createdCount} but some failed: ${result.errorMessage}`, 'warning');
                await refreshApex(this._wiredSuites);
                await refreshApex(this._wiredCategoryCounts);
                await refreshApex(this._wiredCategoryCountsBySuite);
            } else {
                this.showToast('Error', result.errorMessage || 'Import failed', 'error');
            }
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Import failed', 'error');
            this.importResult = { success: false, errorMessage: error.body?.message };
        } finally {
            this.isImporting = false;
        }
    }

    async handleGenerate() {
        if (!this.effectiveAgentId) {
            this.showToast('Error', 'Please select an agent', 'error');
            return;
        }
        if (!this.suiteName) {
            this.showToast('Error', 'Please provide a suite name', 'error');
            return;
        }
        const allCategories = [...this.selectedCategories, ...this.customCategories];
        if (allCategories.length === 0) {
            this.showToast('Error', 'Please select at least one testing dimension or add a custom category', 'error');
            return;
        }

        const casesPerCat = (this.casesPerCategory >= 1 && this.casesPerCategory <= 300)
            ? this.casesPerCategory : 5;
        this.isGenerating = true;
        try {
            let suiteId;
            if (this.multiTurnEnabled) {
                suiteId = await startTestGenerationWithOptions({
                    agentId: this.effectiveAgentId,
                    suiteName: this.suiteName,
                    categories: allCategories,
                    casesPerCategory: casesPerCat,
                    modelApiName: this.selectedModel,
                    domainContext: this.domainContext || null,
                    additionalInstructions: this.additionalInstructions || null,
                    multiTurnEnabled: true
                });
            } else {
                suiteId = await startTestGeneration({
                    agentId: this.effectiveAgentId,
                    suiteName: this.suiteName,
                    categories: allCategories,
                    casesPerCategory: casesPerCat,
                    modelApiName: this.selectedModel,
                    domainContext: this.domainContext || null,
                    additionalInstructions: this.additionalInstructions || null
                });
            }
            this.showModal = false;
            this.isGenerating = false;
            await refreshApex(this._wiredSuites);
        } catch (error) {
            this.showToast('Generation Failed', error.body?.message || 'Failed to start test generation', 'error');
            this.isGenerating = false;
        }
    }

    _startGenPolling() {
        if (this._genPollTimer) return;
        this._genStartTime = Date.now();
        let elapsed = 0;
        const INTERVAL = 5000;
        const TIMEOUT = 600000;
        this._genPollTimer = setInterval(async () => {
            elapsed += INTERVAL;
            const secs = Math.floor((Date.now() - this._genStartTime) / 1000);
            this.genElapsedText = secs < 60 ? `${secs}s` : `${Math.floor(secs / 60)}m ${secs % 60}s`;
            try {
                await Promise.all([
                    refreshApex(this._wiredSuites),
                    refreshApex(this._wiredCategoryCounts),
                    refreshApex(this._wiredCategoryCountsBySuite)
                ]);
            } catch (_e) { /* ignore poll errors */ }
            if (elapsed >= TIMEOUT) {
                this._stopGenPolling();
                this.showToast('Info', 'Generation is taking longer than expected. Click Refresh to check.', 'info');
            }
        }, INTERVAL);
    }

    _stopGenPolling() {
        if (this._genPollTimer) {
            clearInterval(this._genPollTimer);
            this._genPollTimer = null;
        }
        this._genSuiteId = null;
        this._genStartTime = 0;
        this.genElapsedText = '';
    }

    disconnectedCallback() {
        this._stopGenPolling();
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
