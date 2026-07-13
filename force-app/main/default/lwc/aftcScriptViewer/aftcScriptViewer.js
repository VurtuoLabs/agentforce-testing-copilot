import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import getAgentDetail from '@salesforce/apex/AftcController.getAgentDetail';
import getScriptSnapshots from '@salesforce/apex/AftcController.getScriptSnapshots';
import syncAgent from '@salesforce/apex/AftcController.syncAgent';

export default class AftcScriptViewer extends LightningElement {
    @api recordId;

    agentData;
    snapshots = [];
    selectedSnapshotId = '';
    showDiff = false;
    diffCurrent = '';
    diffNew = '';
    isSyncing = false;
    isLoading = true;

    _wiredAgent;
    _wiredSnapshots;

    @wire(getAgentDetail, { agentId: '$recordId' })
    wiredAgent(result) {
        this._wiredAgent = result;
        this.isLoading = false;
        if (result.data) {
            this.agentData = result.data;
        } else if (result.error) {
            console.error('Failed to load agent', result.error);
        }
    }

    @wire(getScriptSnapshots, { agentId: '$recordId' })
    wiredSnapshots(result) {
        this._wiredSnapshots = result;
        if (result.data) {
            this.snapshots = result.data;
        } else if (result.error) {
            this.snapshots = [];
        }
    }

    get hasData() {
        return !!this.agentData;
    }

    get currentScript() {
        if (!this.agentData?.MetadataJSON__c) return '';
        try {
            const meta = JSON.parse(this.agentData.MetadataJSON__c);
            return meta.scriptContent || '';
        } catch (e) {
            return '';
        }
    }

    get hasScript() {
        return !!this.currentScript;
    }

    get currentVersion() {
        return this.snapshots.length > 0 ? String(this.snapshots.length) : '0';
    }

    get hasSnapshots() {
        return this.snapshots && this.snapshots.length > 0;
    }

    get snapshotsList() {
        return this.snapshots.map(s => ({
            id: s.Id,
            version: s.Name,
            type: s.SnapshotType__c || 'Sync',
            date: s.CreatedDate ? new Date(s.CreatedDate).toLocaleDateString() : '',
            hash: s.Hash__c || '',
            className: s.Id === this.selectedSnapshotId ? 'snapshot-item selected' : 'snapshot-item'
        }));
    }

    handleSelectSnapshot(event) {
        const snapId = event.currentTarget.dataset.id;
        this.selectedSnapshotId = snapId;

        const currentSnap = this.snapshots.find(s => s.Id === snapId);
        if (currentSnap && this.snapshots.length > 0) {
            const latestSnap = this.snapshots[0];
            if (currentSnap.Id !== latestSnap.Id) {
                this.showDiff = true;
                this.diffCurrent = `Hash: ${currentSnap.Hash__c || 'unknown'}\nType: ${currentSnap.SnapshotType__c || 'Unknown'}`;
                this.diffNew = `Hash: ${latestSnap.Hash__c || 'unknown'}\nType: ${latestSnap.SnapshotType__c || 'Unknown'}`;
            } else {
                this.showDiff = false;
            }
        }
    }

    async handleSync() {
        if (!this.agentData?.ApiName__c) {
            this.showToast('Error', 'No API name available', 'error');
            return;
        }
        this.isSyncing = true;
        try {
            await syncAgent({ botDeveloperName: this.agentData.ApiName__c });
            this.showToast('Success', 'Agent script synced and snapshot created', 'success');
            await refreshApex(this._wiredAgent);
            await refreshApex(this._wiredSnapshots);
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to sync agent', 'error');
        } finally {
            this.isSyncing = false;
        }
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
