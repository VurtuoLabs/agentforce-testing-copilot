import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import getPendingRecommendations from '@salesforce/apex/AftcController.getPendingRecommendations';
import getLatestScriptContent from '@salesforce/apex/AftcController.getLatestScriptContent';
import approveAndApply from '@salesforce/apex/AftcController.approveAndApply';
import applyAndRevalidate from '@salesforce/apex/AftcController.applyAndRevalidate';
import approveAndApplyBulk from '@salesforce/apex/AftcController.approveAndApplyBulk';
import applyAndRevalidateBulk from '@salesforce/apex/AftcController.applyAndRevalidateBulk';
import rejectRecommendation from '@salesforce/apex/AftcController.rejectRecommendation';
import rejectRecommendations from '@salesforce/apex/AftcController.rejectRecommendations';

const APPLY_MODE_REPLACE = 'ReplaceSection';
const APPLY_MODE_FULL_SCRIPT = 'DeployFullScript';

export default class AftcScriptRecommender extends LightningElement {
    @api recordId;
    @api agentId;

    recommendations = [];
    selectedIds = new Set();
    isLoading = true;
    isRefreshing = false;
    _wiredRecs;
    _wiredScript;
    latestScriptContent = '';
    applyMode = APPLY_MODE_REPLACE;

    get effectiveId() {
        return this.agentId || this.recordId;
    }

    @wire(getLatestScriptContent, { agentId: '$effectiveId' })
    wiredLatestScript(result) {
        this._wiredScript = result;
        if (result.data) {
            this.latestScriptContent = result.data || '';
        } else {
            this.latestScriptContent = '';
        }
    }

    @wire(getPendingRecommendations, { agentId: '$effectiveId' })
    wiredRecommendations(result) {
        this._wiredRecs = result;
        this.isLoading = false;
        if (result.data) {
            this.recommendations = result.data;
        } else if (result.error) {
            console.error('Failed to load recommendations', result.error);
            this.recommendations = [];
        }
        this.selectedIds = new Set();
    }

    get hasRecommendations() {
        return this.recommendations && this.recommendations.length > 0;
    }

    get pendingCount() {
        return this.recommendations.length;
    }

    get hasMultipleRecommendations() {
        return this.recommendations && this.recommendations.length > 1;
    }

    get selectedCount() {
        return this.selectedIds ? this.selectedIds.size : 0;
    }

    get noSelection() {
        return !this.selectedIds || this.selectedIds.size === 0;
    }

    get allSelected() {
        return this.recommendations && this.recommendations.length > 0 &&
            this.selectedIds && this.selectedIds.size === this.recommendations.length;
    }

    get applyModeOptions() {
        return [
            { label: 'Replace Section', value: APPLY_MODE_REPLACE },
            { label: 'Deploy Full Script', value: APPLY_MODE_FULL_SCRIPT }
        ];
    }

    async handleRefresh() {
        if (!this._wiredRecs && !this._wiredScript) return;
        this.isRefreshing = true;
        try {
            await Promise.all([
                refreshApex(this._wiredRecs),
                refreshApex(this._wiredScript)
            ]);
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to refresh', 'error');
        } finally {
            this.isRefreshing = false;
        }
    }

    handleApplyModeChange(event) {
        this.applyMode = event.detail.value || APPLY_MODE_REPLACE;
    }

    handleSelectAll(event) {
        const checked = event.target.checked;
        this.selectedIds = new Set(checked ? this.recommendations.map(r => r.Id) : []);
    }

    handleSelectOne(event) {
        const id = event.target.dataset.id;
        if (!id) return;
        this.selectedIds = new Set(this.selectedIds || []);
        if (event.target.checked) {
            this.selectedIds.add(id);
        } else {
            this.selectedIds.delete(id);
        }
        this.selectedIds = new Set(this.selectedIds);
    }

    async handleBulkApprove() {
        await this._bulkApply(false);
    }

    async handleBulkApplyAndRevalidate() {
        await this._bulkApply(true);
    }

    async _bulkApply(shouldRevalidate) {
        const ids = Array.from(this.selectedIds || []);
        if (ids.length === 0) return;
        try {
            const method = shouldRevalidate ? applyAndRevalidateBulk : approveAndApplyBulk;
            await method({ recommendationIds: ids, applyMode: this.applyMode });
            this.showToast('Success', `${ids.length} recommendation(s) applied`, 'success');
            this.selectedIds = new Set();
            await Promise.all([refreshApex(this._wiredRecs), refreshApex(this._wiredScript)]);
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to apply recommendations', 'error');
        }
    }

    async handleBulkReject() {
        const ids = Array.from(this.selectedIds || []);
        if (ids.length === 0) return;
        try {
            await rejectRecommendations({ recommendationIds: ids });
            this.showToast('Success', `${ids.length} recommendation(s) rejected`, 'success');
            this.selectedIds = new Set();
            await refreshApex(this._wiredRecs);
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to reject recommendations', 'error');
        }
    }

    get recommendationsList() {
        const currentFull = this.latestScriptContent || '';
        return this.recommendations.map(rec => {
            const hasFull = !!rec.FullRecommendedScript__c;
            const useFullDiff = hasFull && (currentFull || rec.FullRecommendedScript__c);
            return {
                id: rec.Id,
                selected: this.selectedIds && this.selectedIds.has(rec.Id),
                findingType: rec.Finding__r?.FindingType__c || 'Unknown',
                pattern: rec.Finding__r?.FailurePattern__c || '',
                riskLevel: rec.RiskLevel__c || 'Low',
                riskClass: `risk-${(rec.RiskLevel__c || 'low').toLowerCase()}`,
                expectedImprovement: rec.ExpectedImprovement__c || '',
                reasoning: rec.Reasoning__c || '',
                promptSent: rec.PromptSent__c || '',
                currentScript: useFullDiff ? currentFull : (rec.CurrentScript__c || ''),
                recommendedScript: useFullDiff ? (rec.FullRecommendedScript__c || '') : (rec.RecommendedScript__c || ''),
                diffTitle: useFullDiff ? 'Full Script with Fix' : 'Script Change (section)',
                statusBadge: 'pending',
                hasFullScript: hasFull
            };
        });
    }

    async handleApprove(event) {
        const recId = event.target.dataset.id;
        try {
            await approveAndApply({ recommendationId: recId, applyMode: this.applyMode });
            this.showToast('Success', 'Recommendation approved and applied', 'success');
            await Promise.all([refreshApex(this._wiredRecs), refreshApex(this._wiredScript)]);
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to approve recommendation', 'error');
        }
    }

    async handleApplyAndRevalidate(event) {
        const recId = event.target.dataset.id;
        try {
            await applyAndRevalidate({ recommendationId: recId, applyMode: this.applyMode });
            this.showToast('Success', 'Recommendation applied. Revalidation started.', 'success');
            await Promise.all([refreshApex(this._wiredRecs), refreshApex(this._wiredScript)]);
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to apply recommendation', 'error');
        }
    }

    async handleReject(event) {
        const recId = event.target.dataset.id;
        try {
            await rejectRecommendation({ recommendationId: recId });
            this.showToast('Success', 'Recommendation rejected', 'success');
            await refreshApex(this._wiredRecs);
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to reject recommendation', 'error');
        }
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
