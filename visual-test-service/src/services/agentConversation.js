/**
 * Heroku visual test execution - uses shared visualTestCore (same flow as local script).
 */
const { runVisualTestCore } = require('./visualTestCore');

async function executeVisualTestRun(channelUrl, testCases, options = {}) {
  const { onProgress } = options;

  return runVisualTestCore(channelUrl, testCases, {
    onProgress,
    screenshotMode: 'base64' // Heroku returns base64 in API response
  });
}

module.exports = { executeVisualTestRun };
