import { LightningElement, api } from 'lwc';

export default class AftcStatCard extends LightningElement {
    @api value = '0';
    @api label = '';
    @api iconName = 'utility:chart';
    @api variant = 'purple'; // purple, cyan, green, orange, red, blue
    @api trend = '';
    @api trendDirection = 'up'; // up, down

    get cardClass() {
        return 'stat-card ' + this.variant;
    }

    get topBarClass() {
        return 'top-bar ' + this.variant;
    }

    get iconClass() {
        return 'stat-icon ' + this.variant;
    }

    get trendClass() {
        return 'stat-trend ' + this.trendDirection;
    }

    get trendIcon() {
        return this.trendDirection === 'up' ? 'utility:arrowup' : 'utility:arrowdown';
    }
}
