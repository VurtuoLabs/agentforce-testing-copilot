const { Router } = require('express');
const path = require('path');
const fs = require('fs');
const { v4: uuidv4 } = require('uuid');
const { executeVisualTestRun } = require('../services/agentConversation');
const { pushResultsToSalesforce, pushProgressToSalesforce } = require('../services/salesforceCallback');

const visualRunRouter = Router();
const VIEWER_HTML = fs.readFileSync(
  path.join(__dirname, '../views/resultsViewer.html'),
  'utf8'
);

const activeRuns = new Map();

const RUN_TTL_MS = 30 * 60 * 1000;

function pruneOldRuns() {
  const now = Date.now();
  for (const [id, run] of activeRuns) {
    if (now - new Date(run.startedAt).getTime() > RUN_TTL_MS) {
      activeRuns.delete(id);
    }
  }
}

visualRunRouter.post('/visual-run', async (req, res) => {
  const { testRunId, channelUrl, testCases, callbackUrl, batchIndex, totalBatches, suiteId } = req.body;

  if (!testRunId || !channelUrl || !testCases || !testCases.length) {
    return res.status(400).json({ error: 'testRunId, channelUrl, and testCases are required' });
  }

  pruneOldRuns();

  const runId = uuidv4();
  activeRuns.set(runId, {
    status: 'running',
    startedAt: new Date(),
    testRunId,
    channelUrl,
    testCases,
    callbackUrl: callbackUrl || null,
    batchIndex: batchIndex != null ? batchIndex : null,
    totalBatches: totalBatches != null ? totalBatches : null,
    suiteId: suiteId || null,
    completedCases: 0,
    passedCases: 0,
    totalCases: testCases.length
  });

  res.status(202).json({ runId, status: 'accepted', testCases: testCases.length });

  const usePush = !!callbackUrl && (process.env.SF_CLIENT_ID || process.env.SF_USERNAME);

  try {
    const results = await executeVisualTestRun(channelUrl, testCases, {
      onProgress: async (completed, passed, total) => {
        const run = activeRuns.get(runId);
        if (run) {
          run.completedCases = completed;
          run.passedCases = passed;
          run.totalCases = total;
        }
        if (usePush) {
          try {
            await pushProgressToSalesforce(callbackUrl, testRunId, completed, passed, total);
          } catch (e) {
            console.error('Progress push failed:', e.message);
          }
        }
      }
    });

    activeRuns.set(runId, {
      ...activeRuns.get(runId),
      status: 'completed',
      completedAt: new Date(),
      results
    });

    if (usePush) {
      const run = activeRuns.get(runId);
      await pushResultsToSalesforce(callbackUrl, testRunId, results, {
        batchIndex: run?.batchIndex,
        totalBatches: run?.totalBatches,
        suiteId: run?.suiteId,
        channelUrl: run?.channelUrl
      });
    }
  } catch (err) {
    console.error(`Visual run ${runId} failed:`, err);
    const errorResults = [{
      testCaseId: testCases[0]?.id,
      responseText: '',
      passed: false,
      failureReason: `Visual test service error: ${err.message}`,
      visualStatus: 'Error'
    }];
    activeRuns.set(runId, {
      ...activeRuns.get(runId),
      status: 'failed',
      error: err.message,
      results: errorResults
    });

    if (usePush) {
      try {
        const run = activeRuns.get(runId);
        await pushResultsToSalesforce(callbackUrl, testRunId, errorResults, {
          batchIndex: run?.batchIndex,
          totalBatches: run?.totalBatches,
          suiteId: run?.suiteId,
          channelUrl: run?.channelUrl
        });
      } catch (e) {
        console.error('Failed to push error results to Salesforce:', e.message);
      }
    }
  }
});

visualRunRouter.get('/visual-run/:runId', (req, res) => {
  const run = activeRuns.get(req.params.runId);
  if (!run) return res.status(404).json({ error: 'Run not found' });
  const { results, ...summary } = run;
  res.json({ runId: req.params.runId, ...summary, resultCount: results ? results.length : 0 });
});

function serveResultsViewer(req, res, runId, run) {
  const payload = {
    runId,
    status: run.status,
    testRunId: run.testRunId,
    channelUrl: run.channelUrl || null,
    testCases: run.testCases || [],
    callbackUrl: run.callbackUrl || null,
    startedAt: run.startedAt ? run.startedAt.toISOString ? run.startedAt.toISOString() : String(run.startedAt) : null,
    completedAt: run.completedAt ? run.completedAt.toISOString ? run.completedAt.toISOString() : String(run.completedAt) : null,
    results: run.results || [],
    error: run.error
  };
  // Escape HTML/script-risky chars in JSON so embedded data doesn't break the page
  let dataStr = JSON.stringify(payload);
  dataStr = dataStr
    .replace(/</g, '\\u003c')   // < - prevents </script> and other tag injection
    .replace(/>/g, '\\u003e')   // > - prevents tag closure
    .replace(/&/g, '\\u0026');  // & - prevents HTML entity injection
  const html = VIEWER_HTML
    .replace('{{DATA}}', dataStr)
    .replace(/\{\{RUN_ID\}\}/g, runId);
  res.setHeader('Content-Type', 'text/html');
  res.send(html);
}

visualRunRouter.get('/visual-run/:runId/results', (req, res) => {
  const run = activeRuns.get(req.params.runId);
  if (!run) return res.status(404).json({ error: 'Run not found' });
  if (run.status === 'running') {
    const wantsHtml = req.accepts('html');
    if (wantsHtml) {
      return serveResultsViewer(req, res, req.params.runId, run);
    }
    return res.status(202).json({
      runId: req.params.runId,
      status: 'running',
      testRunId: run.testRunId,
      channelUrl: run.channelUrl || null,
      testCases: run.testCases || [],
      completedCases: run.completedCases,
      totalCases: run.totalCases
    });
  }
  const wantsHtml = req.accepts('html');
  if (wantsHtml) {
    return serveResultsViewer(req, res, req.params.runId, run);
  }
  res.json({
    runId: req.params.runId,
    status: run.status,
    testRunId: run.testRunId,
    channelUrl: run.channelUrl || null,
    testCases: run.testCases || [],
    callbackUrl: run.callbackUrl || null,
    results: run.results || [],
    error: run.error
  });
});

module.exports = { visualRunRouter };
