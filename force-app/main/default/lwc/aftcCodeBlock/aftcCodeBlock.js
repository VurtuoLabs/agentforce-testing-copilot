import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

export default class AftcCodeBlock extends LightningElement {
    @api code = '';
    @api language = '';
    @api maxHeight = '400px';

    handleCopy() {
        if (navigator.clipboard) {
            navigator.clipboard.writeText(this.code).then(() => {
                this.dispatchEvent(new ShowToastEvent({
                    title: 'Copied',
                    message: 'Code copied to clipboard',
                    variant: 'success'
                }));
            });
        }
    }
}
