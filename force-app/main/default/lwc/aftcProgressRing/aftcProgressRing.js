import { LightningElement, api } from 'lwc';

export default class AftcProgressRing extends LightningElement {
    @api value = 0;
    @api label = '';
    @api variant = 'purple';
    @api size = 100;

    get circumference() {
        return 2 * Math.PI * 42;
    }

    get dashOffset() {
        const pct = Math.min(Math.max(this.value, 0), 100);
        return this.circumference * (1 - pct / 100);
    }

    get displayValue() {
        return Math.round(this.value) + '%';
    }
}
