const { getSalesforceAuth } = require('../auth/salesforceAuth');

async function pushResultsToSalesforce(callbackUrl, testRunId, results, batchContext = {}) {
  const auth = await getSalesforceAuth();

  const url = callbackUrl.startsWith('http')
    ? callbackUrl
    : `${auth.instanceUrl}${callbackUrl}`;

  const payload = {
    testRunId,
    status: 'completed',
    ...(batchContext.batchIndex != null && { batchIndex: batchContext.batchIndex }),
    ...(batchContext.totalBatches != null && { totalBatches: batchContext.totalBatches }),
    ...(batchContext.suiteId && { suiteId: batchContext.suiteId }),
    ...(batchContext.channelUrl && { channelUrl: batchContext.channelUrl }),
    results: results.map(r => ({
      testCaseId: r.testCaseId,
      responseText: r.responseText,
      passed: r.passed,
      failureReason: r.failureReason,
      latencyMs: r.latencyMs,
      screenshotBase64: r.screenshotBase64,
      visualStatus: r.visualStatus || 'Rendered',
      turnResults: r.turnResults ? r.turnResults.map(t => ({
        turnNumber: t.turnNumber,
        utterance: t.utterance,
        responseText: t.responseText,
        passed: t.passed,
        failureReason: t.failureReason,
        latencyMs: t.latencyMs,
        screenshotBase64: t.screenshotBase64
      })) : undefined
    }))
  };

  const response = await fetch(url, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'Authorization': `Bearer ${auth.accessToken}`
    },
    body: JSON.stringify(payload)
  });

  if (!response.ok) {
    const errorBody = await response.text();
    throw new Error(`Failed to push results to Salesforce: ${response.status} ${errorBody}`);
  }

  const result = await response.json();
  console.log(`Results pushed to Salesforce: ${result.processed || results.length} processed`);
  return result;
}

async function pushProgressToSalesforce(callbackUrl, testRunId, completedCases, passedCases, totalCases) {
  const auth = await getSalesforceAuth();

  const url = callbackUrl.startsWith('http')
    ? callbackUrl
    : `${auth.instanceUrl}${callbackUrl}`;

  const payload = {
    testRunId,
    status: 'progress',
    completedCases,
    passedCases,
    message: `Visual testing: ${completedCases}/${totalCases} completed (${passedCases} passed)`
  };

  const response = await fetch(url, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'Authorization': `Bearer ${auth.accessToken}`
    },
    body: JSON.stringify(payload)
  });

  if (!response.ok) {
    console.error(`Progress push failed: ${response.status}`);
  }
}

module.exports = { pushResultsToSalesforce, pushProgressToSalesforce };
