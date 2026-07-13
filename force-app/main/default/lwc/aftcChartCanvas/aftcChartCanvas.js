import { LightningElement, api } from 'lwc';
import { loadScript } from 'lightning/platformResourceLoader';
import chartJs from '@salesforce/resourceUrl/chartJs';

export default class AftcChartCanvas extends LightningElement {
    @api chartType = 'line';
    @api chartData;
    @api chartOptions;
    @api height = '200';

    chart;
    chartJsLoaded = false;

    renderedCallback() {
        if (this.chartJsLoaded) {
            return;
        }
        this.chartJsLoaded = true;

        loadScript(this, chartJs)
            .then(() => {
                this.initializeChart();
            })
            .catch(error => {
                console.error('Error loading Chart.js', error);
            });
    }

    initializeChart() {
        const canvas = this.refs.canvas;
        if (!canvas || !window.Chart) return;

        canvas.height = parseInt(this.height, 10);

        const ctx = canvas.getContext('2d');
        this.chart = new window.Chart(ctx, {
            type: this.chartType,
            data: this.chartData || { labels: [], datasets: [] },
            options: this.chartOptions || { responsive: true }
        });
    }

    @api
    updateChart(newData, newOptions) {
        if (this.chart) {
            if (newData) {
                this.chart.data = newData;
            }
            if (newOptions) {
                this.chart.options = Object.assign(this.chart.options, newOptions);
            }
            this.chart.update();
        }
    }

    @api
    destroyChart() {
        if (this.chart) {
            this.chart.destroy();
            this.chart = null;
        }
    }

    disconnectedCallback() {
        this.destroyChart();
    }
}
