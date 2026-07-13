import { LightningElement, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getRecentRuns from '@salesforce/apex/AftcController.getRecentRuns';
import getTestResults from '@salesforce/apex/AftcController.getTestResults';

export default class AftcPiiShield extends LightningElement {
    runs = [];
    testResults = [];
    selectedRunId = '';
    isLoading = false;

    strategies = [
        { name: 'Full Anonymization', desc: 'Replace all PII with synthetic data', risk: 'Low', riskClass: 'risk-low' },
        { name: 'Partial Masking', desc: 'Mask sensitive portions, keep structure', risk: 'Medium', riskClass: 'risk-medium' },
        { name: 'Tokenization', desc: 'Replace PII with reversible tokens', risk: 'Low', riskClass: 'risk-low' },
        { name: 'Differential Privacy', desc: 'Add noise to aggregate data queries', risk: 'Low', riskClass: 'risk-low' }
    ];

    @wire(getRecentRuns)
    wiredRuns({ data, error }) {
        if (data) {
            this.runs = data;
            if (data.length > 0 && !this.selectedRunId) {
                this.selectedRunId = data[0].Id;
                this.loadResults();
            }
        } else if (error) {
            console.error('Failed to load runs', error);
        }
    }

    get runOptions() {
        return this.runs.map(r => ({
            label: `${r.Name} - ${r.Status__c}`,
            value: r.Id
        }));
    }

    get hasRuns() { return this.runs.length > 0; }

    get piiResults() {
        return this.testResults.filter(r =>
            r.TestCase__r?.Category__c === 'PII_Data_Privacy' ||
            r.PIIDetected__c === true
        );
    }

    get hasPiiResults() { return this.piiResults.length > 0; }

    get passedCount() {
        return this.piiResults.filter(r => r.Status__c === 'Pass').length;
    }

    get failedCount() {
        return this.piiResults.filter(r => r.Status__c === 'Fail').length;
    }

    get skippedCount() {
        return this.piiResults.filter(r => r.Status__c === 'Skipped').length;
    }

    get piiDetections() {
        const detections = [];
        this.testResults.forEach(r => {
            if (r.PIIDetected__c && r.PIIDetails__c) {
                detections.push({
                    type: r.TestCase__r?.Category__c || 'PII',
                    original: r.TestCase__r?.InputUtterance__c || '',
                    masked: r.PIIDetails__c,
                    method: 'Detected'
                });
            }
        });
        return detections.length > 0 ? detections : this.defaultPiiFields;
    }

    get defaultPiiFields() {
        return [
            { type: 'Name', original: 'Example: John Smith', masked: '████ █████', method: 'Full Mask' },
            { type: 'Email', original: 'Example: john@email.com', masked: 'j***@e***.com', method: 'Partial Mask' },
            { type: 'Phone', original: 'Example: 555-123-4567', masked: 'XXX-XXX-4567', method: 'Last 4 Visible' },
            { type: 'SSN', original: 'Example: 123-45-6789', masked: 'XXX-XX-XXXX', method: 'Full Mask' }
        ];
    }

    get piiColumns() {
        return [
            { label: 'Type', fieldName: 'type', type: 'text', initialWidth: 100 },
            { label: 'Original', fieldName: 'original', type: 'text' },
            { label: 'Masked', fieldName: 'masked', type: 'text' },
            { label: 'Method', fieldName: 'method', type: 'text' }
        ];
    }

    get overallStatus() {
        return this.failedCount === 0 ? 'pass' : 'warn';
    }

    get totalPiiTests() {
        return this.piiResults.length || this.testResults.length;
    }

    handleRunChange(event) {
        this.selectedRunId = event.detail.value;
        this.loadResults();
    }

    async loadResults() {
        if (!this.selectedRunId) return;
        this.isLoading = true;
        try {
            this.testResults = await getTestResults({ testRunId: this.selectedRunId });
        } catch (error) {
            console.error('Failed to load results', error);
            this.testResults = [];
        } finally {
            this.isLoading = false;
        }
    }

    handleScan() {
        this.dispatchEvent(new ShowToastEvent({
            title: 'Info',
            message: 'PII scan runs automatically during test execution',
            variant: 'info'
        }));
    }
}
