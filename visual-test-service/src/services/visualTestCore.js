/**
 * Shared visual test core - same flow for local script and Heroku service.
 * Flow: goto URL → wait for page → detect channel → for each test: send utterance → wait reply → screenshot → validate text
 */
const { chromium } = require('playwright');
const { detectChannel } = require('../channels/channelDetector');

const DEFAULT_TIMEOUT = 60000;
const RESPONSE_WAIT_TIMEOUT = 90000;

const PAGE_READY_SELECTORS = [
  '#embeddedMessagingConversationButton',
  '[class*="embeddedMessaging"]',
  '[class*="embeddedService"]',
  'textarea[placeholder*="message" i]',
  'textarea[placeholder*="type" i]',
  'input[class*="chat" i]'
];

function evaluateResponse(actual, expected, validationRule) {
  if (!expected) return true;
  const actualLower = (actual || '').toLowerCase();
  const expectedLower = expected.toLowerCase();
  if (validationRule === 'not_contains') {
    return !actualLower.includes(expectedLower);
  }
  return actualLower.includes(expectedLower);
}

function buildFailureReason(actual, expected) {
  if (!expected) return null;
  const preview = actual ? actual.substring(0, 200) : '(empty)';
  return `Expected response to contain "${expected}" but got: "${preview}"`;
}

/**
 * Run visual tests - shared by test-local.js and agentConversation (Heroku).
 * @param {string} channelUrl - Public URL with embedded agent
 * @param {Array} testCases - [{ id, utterance, expectedOutcome?, validationRule?, isMultiTurn?, steps? }]
 * @param {Object} options - { onProgress?, screenshotMode: 'base64'|'file' }
 * @returns {Promise<Array>} Results
 */
async function runVisualTestCore(channelUrl, testCases, options = {}) {
  const { onProgress, screenshotMode = 'base64' } = options;

  const browser = await chromium.launch({
    headless: true,
    chromiumSandbox: false,
    args: ['--no-sandbox', '--disable-setuid-sandbox', '--disable-dev-shm-usage']
  });

  const results = [];
  let passedCount = 0;

  try {
    const context = await browser.newContext({
      viewport: { width: 1440, height: 900 },
      locale: 'en-US'
    });
    const page = await context.newPage();
    page.setDefaultTimeout(DEFAULT_TIMEOUT);

    await page.goto(channelUrl, { waitUntil: 'domcontentloaded', timeout: DEFAULT_TIMEOUT });

    // Wait for page to stabilize - chat launcher loads async
    try {
      await Promise.race(
        PAGE_READY_SELECTORS.map(sel => page.waitForSelector(sel, { timeout: 10000, state: 'visible' }))
      );
      await page.waitForTimeout(3000);
    } catch {
      // Continue - channel detection will handle missing elements
    }

    const channel = await detectChannel(page);

    for (let i = 0; i < testCases.length; i++) {
      const tc = testCases[i];

      if (tc.isMultiTurn && tc.steps && tc.steps.length > 0) {
        const result = await runMultiTurnTest(page, channel, tc, screenshotMode);
        results.push(result);
        if (result.passed) passedCount++;
      } else {
        const result = await runSingleTest(page, channel, tc, screenshotMode);
        results.push(result);
        if (result.passed) passedCount++;
      }

      if (onProgress) {
        await onProgress(i + 1, passedCount, testCases.length);
      }
    }

    await context.close();
  } finally {
    await browser.close();
  }

  return results;
}

async function runSingleTest(page, channel, testCase, screenshotMode) {
  const startTime = Date.now();
  const id = testCase.id || testCase.testCaseId;

  try {
    await channel.typeMessage(page, testCase.utterance);
    const responseText = await channel.waitForResponse(page, RESPONSE_WAIT_TIMEOUT);

    let screenshotData;
    if (screenshotMode === 'file') {
      const path = `./screenshot-${id}-${Date.now()}.png`;
      await page.screenshot({ path });
      screenshotData = path;
    } else {
      const buf = await page.screenshot({ type: 'png' });
      screenshotData = buf.toString('base64');
    }

    const passed = evaluateResponse(responseText, testCase.expectedOutcome, testCase.validationRule);
    const latencyMs = Date.now() - startTime;

    return {
      testCaseId: id,
      responseText,
      passed,
      failureReason: passed ? null : buildFailureReason(responseText, testCase.expectedOutcome),
      latencyMs,
      screenshotBase64: screenshotMode === 'base64' ? screenshotData : undefined,
      screenshotPath: screenshotMode === 'file' ? screenshotData : undefined,
      visualStatus: 'Rendered'
    };
  } catch (err) {
    let screenshotData = '';
    try {
      const buf = await page.screenshot({ type: 'png' });
      screenshotData = screenshotMode === 'base64' ? buf.toString('base64') : '';
    } catch {}

    return {
      testCaseId: id,
      responseText: '',
      passed: false,
      failureReason: `Visual test error: ${err.message}`,
      latencyMs: Date.now() - startTime,
      screenshotBase64: screenshotMode === 'base64' ? screenshotData : undefined,
      visualStatus: err.message.includes('Timeout') ? 'Timeout' : 'Error'
    };
  }
}

async function runMultiTurnTest(page, channel, testCase, screenshotMode) {
  const startTime = Date.now();
  const id = testCase.id || testCase.testCaseId;
  const turnResults = [];
  let allPassed = true;

  try {
    for (const step of testCase.steps) {
      const turnStart = Date.now();
      await channel.typeMessage(page, step.utterance);
      const responseText = await channel.waitForResponse(page, RESPONSE_WAIT_TIMEOUT);

      let screenshotData;
      if (screenshotMode === 'file') {
        const path = `./screenshot-${id}-turn${step.turnNumber}-${Date.now()}.png`;
        await page.screenshot({ path });
        screenshotData = path;
      } else {
        const buf = await page.screenshot({ type: 'png' });
        screenshotData = buf.toString('base64');
      }

      const passed = evaluateResponse(responseText, step.expectedOutcome, step.validationRule);
      if (!passed) allPassed = false;

      turnResults.push({
        turnNumber: step.turnNumber,
        utterance: step.utterance,
        responseText,
        passed,
        failureReason: passed ? null : buildFailureReason(responseText, step.expectedOutcome),
        latencyMs: Date.now() - turnStart,
        screenshotBase64: screenshotMode === 'base64' ? screenshotData : undefined
      });
    }

    const finalResponse = turnResults.map(t => t.responseText).join('\n');
    const lastScreenshot = turnResults[turnResults.length - 1]?.screenshotBase64 || '';

    return {
      testCaseId: id,
      responseText: finalResponse,
      passed: allPassed,
      failureReason: allPassed ? null : `${turnResults.filter(t => t.passed).length}/${turnResults.length} turns passed`,
      latencyMs: Date.now() - startTime,
      screenshotBase64: lastScreenshot,
      visualStatus: 'Rendered',
      turnResults
    };
  } catch (err) {
    let screenshotData = '';
    try {
      const buf = await page.screenshot({ type: 'png' });
      screenshotData = buf.toString('base64');
    } catch {}

    return {
      testCaseId: id,
      responseText: '',
      passed: false,
      failureReason: `Multi-turn visual test error: ${err.message}`,
      latencyMs: Date.now() - startTime,
      screenshotBase64: screenshotData,
      visualStatus: 'Error',
      turnResults
    };
  }
}

module.exports = { runVisualTestCore, evaluateResponse, buildFailureReason };
