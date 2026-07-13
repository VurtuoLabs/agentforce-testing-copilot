import { LightningElement, api } from 'lwc';

export default class AftcStatusBadge extends LightningElement {
    @api status = 'pending'; // pass, fail, running, pending, warn

    get badgeClass() {
        return 'status-badge status-' + this.status;
    }

    get label() {
        const labels = {
            pass: 'Passed', fail: 'Failed', running: 'Running',
            pending: 'Pending', warn: 'Warning', error: 'Error',
            completed: 'Completed'
        };
        return labels[this.status] || this.status;
    }
}
