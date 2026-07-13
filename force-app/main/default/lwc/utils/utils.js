/**
 * Reusable CSV export utility for LWC.
 * Based on: https://www.salesforcetroop.com/generate_csv_in_lwc
 *
 * Note: LWC runs in a sandboxed iframe. Chrome/Edge block link.click() downloads
 * ("allow-downloads" not set). Using window.open(dataUrl) opens a new tab that
 * isn't sandboxed, so the CSV can be viewed/saved.
 */

function escapeCsv(val) {
    const s = (val != null ? val : '').toString();
    return '"' + s.replace(/"/g, '""').replace(/\r/g, ' ').replace(/\n/g, ' ') + '"';
}

function buildCsv(columns, data) {
    const headerRow = columns.map(c => c.label).join(',');
    const rows = data.map(row => columns.map(c => escapeCsv(row[c.key] || '')).join(','));
    return [headerRow, ...rows].join('\r\n');
}

/**
 * Export data to CSV and trigger download.
 * Uses window.open(dataUrl) to bypass sandboxed iframe download restrictions in Chrome/Edge.
 * @param {Array} columns - [{key: 'fieldName', label: 'Column Label'}, ...]
 * @param {Array} data - Array of objects with keys matching column keys
 * @param {string} fileTitle - Filename without extension
 */
export function exportCSVFile(columns, data, fileTitle) {
    if (!data || !data.length) return null;
    const result = buildCsv(columns, data);
    const csvWithBom = '\uFEFF' + result;
    const dataUrl = 'data:text/csv;charset=utf-8,' + encodeURIComponent(csvWithBom);

    if (navigator.msSaveBlob) {
        const blob = new Blob([csvWithBom], { type: 'text/csv;charset=utf-8;' });
        navigator.msSaveBlob(blob, (fileTitle || 'export') + '.csv');
    } else {
        // window.open in new tab bypasses sandbox - user can Save (Ctrl+S/Cmd+S) or browser may auto-download
        window.open(dataUrl, '_blank', 'noopener,noreferrer');
    }
    return true;
}
