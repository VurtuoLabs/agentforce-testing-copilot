import { LightningElement, api } from 'lwc';

/**
 * Lightweight markdown renderer for LLM-generated content.
 * Parses ###, ####, **bold**, numbered/bullet lists, and paragraphs.
 * Renders without innerHTML for security; uses structured blocks.
 */
export default class AftcMarkdownDisplay extends LightningElement {
    @api content = '';

    get blocks() {
        const text = this.content || '';
        if (!text.trim()) return [];

        const lines = text.split(/\r?\n/);
        const result = [];
        let listItems = [];
        let paragraphLines = [];

        const flushList = () => {
            if (listItems.length > 0) {
                result.push({ type: 'list', items: [...listItems] });
                listItems = [];
            }
        };

        const flushParagraph = () => {
            if (paragraphLines.length > 0) {
                const text = paragraphLines.join(' ').trim();
                if (text) result.push({ type: 'paragraph', text });
                paragraphLines = [];
            }
        };

        for (let i = 0; i < lines.length; i++) {
            const line = lines[i];
            const trimmed = line.trim();

            if (trimmed.match(/^####\s+/)) {
                flushList();
                flushParagraph();
                result.push({ type: 'heading', level: 5, text: trimmed.replace(/^####\s+/, '') });
            } else if (trimmed.match(/^###\s+/)) {
                flushList();
                flushParagraph();
                result.push({ type: 'heading', level: 4, text: trimmed.replace(/^###\s+/, '') });
            } else if (trimmed.match(/^##\s+/)) {
                flushList();
                flushParagraph();
                result.push({ type: 'heading', level: 4, text: trimmed.replace(/^##\s+/, '') });
            } else if (trimmed.match(/^#\s+/)) {
                flushList();
                flushParagraph();
                result.push({ type: 'heading', level: 4, text: trimmed.replace(/^#\s+/, '') });
            } else if (trimmed.match(/^[\d]+\.\s+/) || trimmed.match(/^[-*]\s+/)) {
                flushParagraph();
                const itemText = trimmed.replace(/^[\d]+\.\s+/, '').replace(/^[-*]\s+/, '');
                listItems.push(itemText);
            } else if (trimmed === '') {
                flushList();
                flushParagraph();
            } else {
                flushList();
                paragraphLines.push(trimmed);
            }
        }
        flushList();
        flushParagraph();
        return result.map((b, idx) => ({
            ...b,
            key: `block-${idx}`,
            isHeading: b.type === 'heading' && b.level === 4,
            isHeading5: b.type === 'heading' && b.level === 5,
            isParagraph: b.type === 'paragraph',
            isList: b.type === 'list',
            segments: b.type === 'paragraph' ? this.parseBold(b.text) : null,
            items: b.type === 'list' ? b.items.map((t, i) => ({
                key: `item-${idx}-${i}`,
                segments: this.parseBold(t)
            })) : []
        }));
    }

    parseBold(text) {
        if (!text || typeof text !== 'string') return [{ key: '0', content: '', isBold: false }];
        const parts = text.split(/\*\*(.+?)\*\*/g);
        return parts.map((p, i) => ({
            key: `seg-${i}`,
            content: p,
            isBold: i % 2 === 1
        }));
    }

    get hasContent() {
        return (this.content || '').trim().length > 0;
    }
}
