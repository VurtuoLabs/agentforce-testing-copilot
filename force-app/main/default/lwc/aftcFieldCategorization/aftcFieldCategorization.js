import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import loadFieldCategorization from '@salesforce/apex/AftcController.loadFieldCategorization';
import analyzeFieldCategorization from '@salesforce/apex/AftcController.analyzeFieldCategorization';
import getFieldCategorizationSuggestions from '@salesforce/apex/AftcController.getFieldCategorizationSuggestions';
import saveFieldCategorizationSuggestions from '@salesforce/apex/AftcController.saveFieldCategorizationSuggestions';
import getModelOptions from '@salesforce/apex/AftcController.getModelOptions';

export default class AftcFieldCategorization extends LightningElement {
    @api agentId;

    isLoading = false;
    isSuggesting = false;
    isRefreshing = false;
    error;
    result;
    suggestionsMap = {}; // key: objectName.fieldName
    modelOptions = [];
    _wiredLoadResult;

    @wire(getModelOptions)
    wiredModelOptions({ data }) {
        this.modelOptions = data || [];
    }

    @wire(loadFieldCategorization, { agentId: '$agentId' })
    wiredLoad(result) {
        this._wiredLoadResult = result;
        if (result.data) {
            this.result = result.data;
            this.suggestionsMap = {};
            if (result.data.storedSuggestions && result.data.storedSuggestions.length > 0) {
                result.data.storedSuggestions.forEach(s => {
                    this.suggestionsMap[`${s.objectName}.${s.fieldName}`] = s;
                });
            }
            this.error = undefined;
        } else if (result.error) {
            this.error = result.error.body?.message || 'Failed to load field categorization';
        } else if (result.data === null && !result.loading) {
            this.result = null;
            this.suggestionsMap = {};
            this.error = undefined;
        }
    }
    activeSection = 'fields'; // fields, sources, summary
    filterSensitiveOnly = false;
    selectedModel = 'sfdc_ai__DefaultGPT4Omni';

    get hasResult() {
        return !!this.result;
    }

    get summary() {
        return this.result?.summary || {};
    }

    get fieldRows() {
        const suggMap = this.suggestionsMap || {};
        let rows = (this.result?.fieldRows || []).map((r, i) => {
            const suggKey = `${r.objectName}.${r.fieldName}`;
            const sugg = suggMap[suggKey];
            return {
                ...r,
                key: `field-${i}`,
                sensitivityClass: this.getSensitivityClass(r.dataSensitivityLevel),
                complianceTags: (r.complianceCategories || []).map(c => ({
                    label: c,
                    class: this.getComplianceClass(c)
                })),
                suggestion: sugg,
                suggestedSensitivityClass: sugg ? this.getSensitivityClass(sugg.suggestedSensitivity) : '',
                suggestedComplianceTags: (sugg?.suggestedCompliance || []).map(c => ({
                    label: c,
                    class: this.getComplianceClass(c)
                })),
                reasoningText: sugg?.reasoning || ', '
            };
        });
        if (this.filterSensitiveOnly) {
            rows = rows.filter(r =>
                (r.dataSensitivityLevel && r.dataSensitivityLevel !== '--None--') ||
                (r.complianceCategories && r.complianceCategories.length > 0)
            );
        }
        return rows;
    }

    get actionSources() {
        return (this.result?.actionSources || []).map((s, i) => ({
            ...s,
            key: `src-${i}`
        }));
    }

    get hasFieldRows() {
        return this.fieldRows.length > 0;
    }

    get hasSuggestions() {
        return Object.keys(this.suggestionsMap || {}).length > 0;
    }


    get hasActionSources() {
        return this.actionSources.length > 0;
    }

    get isFieldsSection() { return this.activeSection === 'fields'; }
    get isSourcesSection() { return this.activeSection === 'sources'; }
    get isSummarySection() { return this.activeSection === 'summary'; }

    get sectionTabs() {
        return [
            { id: 'fields', label: `Fields (${this.fieldRows.length})`, isActive: this.activeSection === 'fields', tabClass: this.activeSection === 'fields' ? 'section-tab active' : 'section-tab' },
            { id: 'sources', label: `Action Sources (${this.actionSources.length})`, isActive: this.activeSection === 'sources', tabClass: this.activeSection === 'sources' ? 'section-tab active' : 'section-tab' },
            { id: 'summary', label: 'Summary', isActive: this.activeSection === 'summary', tabClass: this.activeSection === 'summary' ? 'section-tab active' : 'section-tab' }
        ];
    }

    getSensitivityClass(level) {
        if (!level || level === '--None--') return 'sensitivity-none';
        const l = (level || '').toLowerCase();
        if (l.includes('restricted') || l.includes('confidential')) return 'sensitivity-high';
        if (l.includes('internal')) return 'sensitivity-medium';
        return 'sensitivity-low';
    }

    getComplianceClass(cat) {
        if (!cat) return 'compliance-tag';
        const c = cat.toUpperCase();
        if (c.includes('PII')) return 'compliance-tag compliance-pii';
        if (c.includes('HIPAA')) return 'compliance-tag compliance-hipaa';
        if (c.includes('GDPR')) return 'compliance-tag compliance-gdpr';
        if (c.includes('PCI')) return 'compliance-tag compliance-pci';
        if (c.includes('COPPA')) return 'compliance-tag compliance-coppa';
        if (c.includes('CCPA')) return 'compliance-tag compliance-ccpa';
        return 'compliance-tag';
    }

    async handleRefresh() {
        if (!this._wiredLoadResult) return;
        this.isRefreshing = true;
        try {
            await refreshApex(this._wiredLoadResult);
        } catch (error) {
            this.showToast('Error', error.body?.message || 'Failed to refresh', 'error');
        } finally {
            this.isRefreshing = false;
        }
    }

    async handleRunAnalysis() {
        if (!this.agentId) return;
        this.isLoading = true;
        this.error = undefined;

        try {
            this.result = await analyzeFieldCategorization({ agentId: this.agentId });
            this.suggestionsMap = {}; // Clear previous suggestions on new analysis

            if (!this.result?.fieldRows?.length && !this.result?.actionSources?.length) {
                this.showToast('Info', 'No actions with flow targets found, or no fields returned. Sync the agent and ensure it has actions that invoke Flows.', 'info');
            } else {
                this.showToast('Success', 'Analysis complete. Results saved and linked to agent.', 'success');
            }
            if (this._wiredLoadResult) {
                await refreshApex(this._wiredLoadResult);
            }
        } catch (err) {
            this.error = err.body?.message || 'Failed to run field categorization analysis';
            this.showToast('Error', this.error, 'error');
        } finally {
            this.isLoading = false;
        }
    }

    handleSectionClick(event) {
        this.activeSection = event.currentTarget.dataset.section;
    }

    handleFilterToggle(event) {
        this.filterSensitiveOnly = event.target.checked;
    }

    handleModelChange(event) {
        this.selectedModel = event.detail.value || 'sfdc_ai__DefaultGPT4Omni';
    }

    async handleGetSuggestions() {
        const rows = this.result?.fieldRows || [];
        if (rows.length === 0) {
            this.showToast('Info', 'Run analysis first to get fields.', 'info');
            return;
        }
        this.isSuggesting = true;
        this.error = undefined;
        try {
            const fieldsInput = rows.map(r => ({
                objectName: r.objectName,
                fieldName: r.fieldName,
                fieldLabel: r.fieldLabel || r.fieldName
            }));
            const suggestions = await getFieldCategorizationSuggestions({
                fieldsJson: JSON.stringify(fieldsInput),
                modelApiName: this.selectedModel
            });
            const map = {};
            (suggestions || []).forEach(s => {
                map[`${s.objectName}.${s.fieldName}`] = s;
            });
            this.suggestionsMap = map;
            await saveFieldCategorizationSuggestions({
                agentId: this.agentId,
                suggestionsJson: JSON.stringify(suggestions)
            });
            this.showToast('Success', `Got and saved AI suggestions for ${Object.keys(map).length} field(s)`, 'success');
            if (this._wiredLoadResult) {
                await refreshApex(this._wiredLoadResult);
            }
        } catch (err) {
            this.error = err.body?.message || 'Failed to get AI suggestions';
            this.showToast('Error', this.error, 'error');
        } finally {
            this.isSuggesting = false;
        }
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
