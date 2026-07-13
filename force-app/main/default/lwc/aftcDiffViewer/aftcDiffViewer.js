import { LightningElement, api } from 'lwc';

const VIEW_INLINE = 'inline';
const VIEW_SIDE_BY_SIDE = 'side-by-side';

export default class AftcDiffViewer extends LightningElement {
    @api title = 'Script Diff';
    @api currentScript = '';
    @api recommendedScript = '';

    viewMode = VIEW_INLINE;

    get isInline() {
        return this.viewMode === VIEW_INLINE;
    }

    get isSideBySide() {
        return this.viewMode === VIEW_SIDE_BY_SIDE;
    }

    get inlineButtonVariant() {
        return this.viewMode === VIEW_INLINE ? 'brand' : 'neutral';
    }

    get sideBySideButtonVariant() {
        return this.viewMode === VIEW_SIDE_BY_SIDE ? 'brand' : 'neutral';
    }

    handleViewModeClick(event) {
        const val = event.target.dataset?.value;
        if (val === VIEW_INLINE || val === VIEW_SIDE_BY_SIDE) {
            this.viewMode = val;
        }
    }

    get diffLines() {
        const lines = [];
        const currentLines = (this.currentScript || '').split('\n');
        const recommendedLines = (this.recommendedScript || '').split('\n');
        const maxLen = Math.max(currentLines.length, recommendedLines.length);

        let lineNum = 1;
        for (let i = 0; i < maxLen; i++) {
            const curr = i < currentLines.length ? currentLines[i] : '';
            const rec = i < recommendedLines.length ? recommendedLines[i] : '';

            if (curr === rec) {
                lines.push({
                    key: 'ctx-' + i,
                    className: 'diff-line context',
                    prefix: ' ',
                    text: curr,
                    lineNum: lineNum++
                });
            } else {
                if (curr) {
                    lines.push({
                        key: 'rem-' + i,
                        className: 'diff-line removed',
                        prefix: '-',
                        text: curr,
                        lineNum: lineNum++
                    });
                }
                if (rec) {
                    lines.push({
                        key: 'add-' + i,
                        className: 'diff-line added',
                        prefix: '+',
                        text: rec,
                        lineNum: lineNum++
                    });
                }
            }
        }
        return lines;
    }

    get diffPairs() {
        const pairs = [];
        const currentLines = (this.currentScript || '').split('\n');
        const recommendedLines = (this.recommendedScript || '').split('\n');
        const maxLen = Math.max(currentLines.length, recommendedLines.length);

        for (let i = 0; i < maxLen; i++) {
            const curr = i < currentLines.length ? currentLines[i] : '';
            const rec = i < recommendedLines.length ? recommendedLines[i] : '';
            const lineNum = i + 1;

            if (curr === rec) {
                pairs.push({
                    key: 'pair-' + i,
                    leftKey: 'left-' + i,
                    rightKey: 'right-' + i,
                    lineNum,
                    leftText: curr,
                    rightText: rec,
                    leftClass: 'diff-cell context',
                    rightClass: 'diff-cell context'
                });
            } else {
                pairs.push({
                    key: 'pair-' + i,
                    leftKey: 'left-' + i,
                    rightKey: 'right-' + i,
                    lineNum,
                    leftText: curr,
                    rightText: rec,
                    leftClass: curr ? 'diff-cell removed' : 'diff-cell empty',
                    rightClass: rec ? 'diff-cell added' : 'diff-cell empty'
                });
            }
        }
        return pairs;
    }
}
