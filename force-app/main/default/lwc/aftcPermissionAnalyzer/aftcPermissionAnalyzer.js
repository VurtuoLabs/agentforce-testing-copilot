import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import analyzeAgentPermissions from '@salesforce/apex/AftcController.analyzeAgentPermissions';
import resolveAgentUser from '@salesforce/apex/AftcController.resolveAgentUser';
import searchUsers from '@salesforce/apex/AftcController.searchUsers';
import updateAgentUser from '@salesforce/apex/AftcController.updateAgentUser';

export default class AftcPermissionAnalyzer extends LightningElement {
    @api agentId;

    isLoading = false;
    isSearching = false;
    isRefreshing = false;
    error;
    analysisResult;
    userSearchTerm = '';
    userSearchResults = [];
    showUserSearch = false;
    activeSection = 'findings'; // findings, actual, required
    _searchTimeout;

    // ── Computed properties ──

    get hasResult() {
        return !!this.analysisResult;
    }

    get hasUser() {
        return this.analysisResult?.agentUser?.isResolved;
    }

    get agentUser() {
        return this.analysisResult?.agentUser || {};
    }

    get summary() {
        return this.analysisResult?.summary || {};
    }

    get findings() {
        return (this.analysisResult?.findings || []).map((f, i) => ({
            ...f,
            key: `finding-${i}`,
            severityClass: `severity-badge severity-${(f.severity || '').toLowerCase()}`,
            typeLabel: this.formatFindingType(f.findingType)
        }));
    }

    get hasFindings() {
        return this.findings.length > 0;
    }

    get actualPermissions() {
        return (this.analysisResult?.actualPermissions || []).map((p, i) => ({
            ...p,
            key: `perm-${i}`,
            createIcon: p.allowCreate ? 'utility:check' : 'utility:close',
            readIcon: p.allowRead ? 'utility:check' : 'utility:close',
            editIcon: p.allowEdit ? 'utility:check' : 'utility:close',
            deleteIcon: p.allowDelete ? 'utility:check' : 'utility:close',
            viewAllIcon: p.viewAllRecords ? 'utility:check' : 'utility:close',
            modifyAllIcon: p.modifyAllRecords ? 'utility:check' : 'utility:close',
            createClass: p.allowCreate ? 'perm-yes' : 'perm-no',
            readClass: p.allowRead ? 'perm-yes' : 'perm-no',
            editClass: p.allowEdit ? 'perm-yes' : 'perm-no',
            deleteClass: p.allowDelete ? 'perm-yes' : 'perm-no',
            viewAllClass: p.viewAllRecords ? 'perm-yes' : 'perm-no',
            modifyAllClass: p.modifyAllRecords ? 'perm-yes' : 'perm-no'
        }));
    }

    get hasActualPermissions() {
        return this.actualPermissions.length > 0;
    }

    get requiredPermissions() {
        return (this.analysisResult?.requiredPermissions || []).map((r, i) => ({
            ...r,
            key: `req-${i}`,
            confidenceClass: `confidence-badge confidence-${(r.confidence || '').toLowerCase()}`
        }));
    }

    get hasRequiredPermissions() {
        return this.requiredPermissions.length > 0;
    }

    get permissionSources() {
        return (this.analysisResult?.permissionSources || []).map((s, i) => ({
            ...s,
            key: `src-${i}`,
            typeClass: `source-type source-type-${(s.sourceType || '').toLowerCase().replace(/\s/g, '')}`
        }));
    }

    get hasPermissionSources() {
        return this.permissionSources.length > 0;
    }

    get riskClass() {
        const level = (this.summary.riskLevel || '').toLowerCase();
        return `risk-badge risk-${level}`;
    }

    get isFindingsSection() { return this.activeSection === 'findings'; }
    get isActualSection() { return this.activeSection === 'actual'; }
    get isRequiredSection() { return this.activeSection === 'required'; }

    get sectionTabs() {
        return [
            { id: 'findings', label: `Findings (${this.findings.length})`, isActive: this.activeSection === 'findings', tabClass: this.activeSection === 'findings' ? 'section-tab active' : 'section-tab' },
            { id: 'actual', label: `Actual Permissions (${this.actualPermissions.length})`, isActive: this.activeSection === 'actual', tabClass: this.activeSection === 'actual' ? 'section-tab active' : 'section-tab' },
            { id: 'required', label: `Required Permissions (${this.requiredPermissions.length})`, isActive: this.activeSection === 'required', tabClass: this.activeSection === 'required' ? 'section-tab active' : 'section-tab' }
        ];
    }

    get hasSearchResults() {
        return this.userSearchResults.length > 0;
    }

    // ── Event handlers ──

    async connectedCallback() {
        if (this.agentId) {
            await this.tryResolveUser();
        }
    }

    async tryResolveUser() {
        try {
            const userInfo = await resolveAgentUser({ agentId: this.agentId });
            if (userInfo?.isResolved) {
                this.analysisResult = { agentUser: userInfo, findings: [], actualPermissions: [], requiredPermissions: [], permissionSources: [], summary: {} };
            }
        } catch (e) {
            // Silently handle - user can manually set
        }
    }

    async handleRefresh() {
        if (!this.agentId || !this.analysisResult) return;
        this.isRefreshing = true;
        this.error = undefined;
        try {
            this.analysisResult = await analyzeAgentPermissions({
                agentId: this.agentId,
                overrideUsername: null
            });
        } catch (error) {
            this.error = error.body?.message || 'Failed to refresh';
            this.showToast('Error', this.error, 'error');
        } finally {
            this.isRefreshing = false;
        }
    }

    async handleRunAnalysis() {
        if (!this.agentId) return;
        this.isLoading = true;
        this.error = undefined;

        try {
            const overrideUser = this.hasUser ? null : null;
            this.analysisResult = await analyzeAgentPermissions({
                agentId: this.agentId,
                overrideUsername: overrideUser
            });

            if (!this.analysisResult?.agentUser?.isResolved) {
                this.showToast('Info', 'Agent user not found. Please set the agent user manually using the search below.', 'info');
            }
        } catch (error) {
            this.error = error.body?.message || 'Failed to run permission analysis';
            this.showToast('Error', this.error, 'error');
        } finally {
            this.isLoading = false;
        }
    }

    handleSectionClick(event) {
        this.activeSection = event.currentTarget.dataset.section;
    }

    handleToggleUserSearch() {
        this.showUserSearch = !this.showUserSearch;
        this.userSearchResults = [];
        this.userSearchTerm = '';
    }

    handleUserSearchInput(event) {
        this.userSearchTerm = event.detail.value;
        clearTimeout(this._searchTimeout);

        if (this.userSearchTerm.length < 2) {
            this.userSearchResults = [];
            return;
        }

        this._searchTimeout = setTimeout(() => {
            this.doUserSearch();
        }, 300);
    }

    async doUserSearch() {
        if (this.userSearchTerm.length < 2) return;
        this.isSearching = true;
        try {
            const results = await searchUsers({ searchTerm: this.userSearchTerm });
            this.userSearchResults = (results || []).map(u => ({
                ...u,
                label: `${u.name} (${u.username})`,
                sublabel: u.profileName
            }));
        } catch (e) {
            this.userSearchResults = [];
        } finally {
            this.isSearching = false;
        }
    }

    async handleSelectUser(event) {
        const username = event.currentTarget.dataset.username;
        if (!username || !this.agentId) return;

        try {
            await updateAgentUser({ agentId: this.agentId, username });
            this.showUserSearch = false;
            this.userSearchResults = [];
            this.showToast('Success', 'Agent user updated. Running analysis...', 'success');

            this.isLoading = true;
            this.analysisResult = await analyzeAgentPermissions({
                agentId: this.agentId,
                overrideUsername: username
            });
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to update agent user', 'error');
        } finally {
            this.isLoading = false;
        }
    }

    formatFindingType(type) {
        const labels = {
            'UnusedObject': 'Unused Object',
            'ExcessiveCRUD': 'Excessive CRUD',
            'ElevatedPrivilege': 'Elevated Privilege',
            'SensitivePermission': 'Sensitive Permission',
            'MissingPermission': 'Missing Permission',
            'MissingFieldPermission': 'Missing Field Permission',
            'RedundantPermission': 'Redundant Permission',
            'RecordTypeInfo': 'Record Type Access',
            'MissingApexAccess': 'Missing Apex Access'
        };
        return labels[type] || type;
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
