import { LightningElement, wire, track } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import getAgents from '@salesforce/apex/AftcController.getAgents';
import getRecentRuns from '@salesforce/apex/AftcController.getRecentRuns';
import discoverOrgAgents from '@salesforce/apex/AftcController.discoverOrgAgents';
import syncAgent from '@salesforce/apex/AftcController.syncAgent';
import syncMultipleAgents from '@salesforce/apex/AftcController.syncMultipleAgents';

export default class AftcDashboard extends LightningElement {
    @track agents = [];
    @track orgAgents = [];
    @track runs = [];

    selectedAgentId = '';
    agentSearchTerm = '';
    activeTab = 'overview';

    isLoading = true;
    isDiscovering = false;
    isSyncing = false;
    showDiscoveryModal = false;
    @track selectedBots = [];

    _wiredAgents;
    _wiredRuns;

    @wire(getAgents)
    wiredAgents(result) {
        this._wiredAgents = result;
        this.isLoading = false;
        if (result.data) {
            this.agents = result.data;
            if (!this.selectedAgentId && result.data.length > 0) {
                this.selectedAgentId = result.data[0].Id;
            }
        } else if (result.error) {
            this.showToast('Error', result.error.body?.message || 'Failed to load agents', 'error');
        }
    }

    @wire(getRecentRuns)
    wiredRuns(result) {
        this._wiredRuns = result;
        if (result.data) {
            this.runs = result.data;
        }
    }

    // --- Global Stats ---

    get totalAgentsCount() {
        return String(this.agents.length);
    }

    get totalRunsCount() {
        return String(this.runs.length);
    }

    get overallPassRate() {
        if (!this.runs.length) return '0%';
        let passed = 0, total = 0;
        this.runs.forEach(r => {
            passed += r.PassedCount__c || 0;
            total += r.TotalCases__c || 0;
        });
        if (total === 0) return '0%';
        return ((passed / total) * 100).toFixed(1) + '%';
    }

    get totalTestCases() {
        let total = 0;
        this.runs.forEach(r => { total += r.TotalCases__c || 0; });
        return total >= 1000 ? (total / 1000).toFixed(1) + 'k' : String(total);
    }

    // --- Agent List ---

    get hasAgents() {
        return this.agents && this.agents.length > 0;
    }

    get filteredAgents() {
        if (!this.agentSearchTerm) return this.agents;
        const term = this.agentSearchTerm.toLowerCase();
        return this.agents.filter(a =>
            (a.Name && a.Name.toLowerCase().includes(term)) ||
            (a.ApiName__c && a.ApiName__c.toLowerCase().includes(term))
        );
    }

    get agentListItems() {
        return this.filteredAgents.map(a => ({
            id: a.Id,
            name: a.Name,
            apiName: a.ApiName__c || '',
            topicCount: a.TopicCount__c || 0,
            actionCount: a.ActionCount__c || 0,
            lastSynced: a.LastSyncedAt__c
                ? this.formatRelativeTime(new Date(a.LastSyncedAt__c))
                : 'Never synced',
            isSelected: a.Id === this.selectedAgentId,
            itemClass: a.Id === this.selectedAgentId
                ? 'agent-item agent-item-selected'
                : 'agent-item'
        }));
    }

    get hasSelectedAgent() {
        return !!this.selectedAgentId;
    }

    get selectedAgentName() {
        const agent = this.agents.find(a => a.Id === this.selectedAgentId);
        return agent ? agent.Name : '';
    }

    // --- Tabs ---

    get isOverviewTab() { return this.activeTab === 'overview'; }
    get isTestGenTab() { return this.activeTab === 'testgen'; }
    get isTestRunTab() { return this.activeTab === 'testrun'; }
    get isTestTeamTab() { return this.activeTab === 'testteam'; }
    get isFindingsTab() { return this.activeTab === 'findings'; }
    get isRecommendationsTab() { return this.activeTab === 'recommendations'; }
    get isPermissionsTab() { return this.activeTab === 'permissions'; }
    get isFieldCategorizationTab() { return this.activeTab === 'fieldcategorization'; }
    get isReportsTab() { return this.activeTab === 'reports'; }
    get isLlmJudgeTab() { return this.activeTab === 'llmjudge'; }
    get isDebugAnalyzerTab() { return this.activeTab === 'debuganalyzer'; }

    get tabItems() {
        const tabs = [
            { id: 'overview', label: 'Overview', iconName: 'utility:info' },
            { id: 'testgen', label: 'Test Generation', iconName: 'utility:sparkle' },
            { id: 'testrun', label: 'Test Runs', iconName: 'utility:play' },
            { id: 'testteam', label: 'Test Team', iconName: 'utility:automation' },
            { id: 'findings', label: 'Findings', iconName: 'utility:search' },
            { id: 'llmjudge', label: 'LLM as Judge', iconName: 'utility:approval' },
            { id: 'recommendations', label: 'Recommendations', iconName: 'utility:magicwand' },
            { id: 'permissions', label: 'AFTC Permissions', iconName: 'utility:lock' },
            { id: 'fieldcategorization', label: 'Field Categorization', iconName: 'utility:shield' },
            { id: 'debuganalyzer', label: 'Debug Analyzer', iconName: 'utility:bug' },
            { id: 'reports', label: 'Reports', iconName: 'utility:chart' }
        ];
        return tabs.map(t => ({
            ...t,
            isActive: t.id === this.activeTab,
            tabClass: t.id === this.activeTab ? 'tab-btn tab-btn-active' : 'tab-btn'
        }));
    }

    // --- Discovery Modal ---

    get discoveredAgents() {
        return this.orgAgents.map(a => ({
            ...a,
            isChecked: this.selectedBots.includes(a.apiName),
            syncLabel: a.isSynced === 'true' ? 'Synced' : 'Not synced',
            syncClass: a.isSynced === 'true' ? 'sync-badge synced' : 'sync-badge unsynced',
            isSyncedBool: a.isSynced === 'true'
        }));
    }

    get hasDiscoveredAgents() {
        return this.orgAgents && this.orgAgents.length > 0;
    }

    get selectedBotCount() {
        return this.selectedBots.length;
    }

    get hasSelectedBots() {
        return this.selectedBots.length > 0;
    }

    get syncButtonLabel() {
        const count = this.selectedBots.length;
        return count === 1 ? 'Sync 1 Agent' : `Sync ${count} Agents`;
    }

    // --- Event Handlers ---

    handleAgentSearch(event) {
        this.agentSearchTerm = event.target.value;
    }

    handleSelectAgent(event) {
        const agentId = event.currentTarget.dataset.id;
        this.selectedAgentId = agentId;
        this.activeTab = 'overview';
    }

    handleTabClick(event) {
        this.activeTab = event.currentTarget.dataset.tab;
    }

    async handleRefresh() {
        this.isLoading = true;
        try {
            await refreshApex(this._wiredAgents);
            await refreshApex(this._wiredRuns);
        } catch (error) {
            this.showToast('Error', 'Failed to refresh data', 'error');
        } finally {
            this.isLoading = false;
        }
    }

    async handleDiscoverAgents() {
        this.isDiscovering = true;
        this.showDiscoveryModal = true;
        this.selectedBots = [];
        try {
            const result = await discoverOrgAgents();
            this.orgAgents = result || [];
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to discover agents', 'error');
            this.orgAgents = [];
        } finally {
            this.isDiscovering = false;
        }
    }

    handleCloseDiscovery() {
        this.showDiscoveryModal = false;
        this.orgAgents = [];
        this.selectedBots = [];
    }

    handleModalContentClick(event) {
        event.stopPropagation();
    }

    handleBotCheckbox(event) {
        const apiName = event.target.dataset.apiname;
        const isChecked = event.target.checked;
        if (isChecked) {
            this.selectedBots = [...this.selectedBots, apiName];
        } else {
            this.selectedBots = this.selectedBots.filter(b => b !== apiName);
        }
    }

    async handleSyncSelected() {
        if (this.selectedBots.length === 0) return;
        this.isSyncing = true;
        try {
            await syncMultipleAgents({ botDeveloperNames: this.selectedBots });
            this.showToast('Success', `${this.selectedBots.length} agent(s) synced successfully`, 'success');
            this.showDiscoveryModal = false;
            this.selectedBots = [];
            await refreshApex(this._wiredAgents);
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to sync agents', 'error');
        } finally {
            this.isSyncing = false;
        }
    }

    async handleSyncSingleAgent(event) {
        const apiName = event.currentTarget.dataset.apiname;
        if (!apiName) return;
        this.isSyncing = true;
        try {
            await syncAgent({ botDeveloperName: apiName });
            this.showToast('Success', `Agent "${apiName}" synced successfully`, 'success');
            await refreshApex(this._wiredAgents);
            const result = await discoverOrgAgents();
            this.orgAgents = result || [];
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to sync agent', 'error');
        } finally {
            this.isSyncing = false;
        }
    }

    // --- Utilities ---

    formatRelativeTime(date) {
        const now = new Date();
        const diffMs = now - date;
        const diffMins = Math.floor(diffMs / 60000);
        if (diffMins < 1) return 'Just now';
        if (diffMins < 60) return `${diffMins}m ago`;
        const diffHours = Math.floor(diffMins / 60);
        if (diffHours < 24) return `${diffHours}h ago`;
        const diffDays = Math.floor(diffHours / 24);
        if (diffDays < 7) return `${diffDays}d ago`;
        return date.toLocaleDateString();
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
