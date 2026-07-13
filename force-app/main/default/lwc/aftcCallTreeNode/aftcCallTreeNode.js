import { LightningElement, api, track } from 'lwc';

export default class AftcCallTreeNode extends LightningElement {
    @api node;
    @api depth = 0;

    @track _expanded = true;

    get nodeKey() {
        return this.node?.name + '-' + this.depth + '-' + Math.random().toString(36).slice(2);
    }

    get nodeName() {
        return this.node?.name || '';
    }

    get nodeTimestamp() {
        return this.node?.timestamp || '';
    }

    get nodeDuration() {
        return this.node?.duration || '';
    }

    get nodeLineNumber() {
        return this.node?.lineNumber || '';
    }

    get nodeDetail() {
        const d = this.node?.detail;
        if (!d) return '';
        return d.length > 60 ? d.substring(0, 57) + '...' : d;
    }

    get hasDuration() {
        return !!this.node?.duration;
    }

    get hasLineNumber() {
        return !!this.node?.lineNumber;
    }

    get hasDetail() {
        return !!this.node?.detail;
    }

    get hasEventType() {
        return !!this.node?.eventType;
    }

    get eventTypeLabel() {
        const t = this.node?.eventType || '';
        const labels = { method: 'M', system: 'SYS', code_unit: 'UNIT', soql: 'SOQL', callout: 'HTTP', dml: 'DML', error: 'ERR' };
        return labels[t] || t.toUpperCase().slice(0, 4);
    }

    get eventTypeBadgeClass() {
        const t = this.node?.eventType || '';
        return `event-badge event-${t}`;
    }

    get hasChildren() {
        const c = this.node?.children;
        return Array.isArray(c) && c.length > 0;
    }

    get nodeChildren() {
        const c = this.node?.children || [];
        return c.map((child, i) => ({
            ...child,
            key: `child-${this.depth}-${i}-${child.name}`
        }));
    }

    get childDepth() {
        return this.depth + 1;
    }

    get isExpanded() {
        return this._expanded;
    }

    get toggleIcon() {
        return this._expanded ? '▼' : '▶';
    }

    handleToggle() {
        if (this.hasChildren) {
            this._expanded = !this._expanded;
        }
    }
}
