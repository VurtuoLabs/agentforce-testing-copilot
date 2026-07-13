/**
 * STDIN: JSON { channelUrl: string, testCases: [{ id, utterance, expectedOutcome?, validationRule?, ... }] }
 * STDOUT: JSON array of result objects (visualTestCore shape).
 */
const { executeVisualTestRun } = require('./src/services/agentConversation');

function readStdin() {
  return new Promise((resolve, reject) => {
    const chunks = [];
    process.stdin.on('data', (c) => chunks.push(c));
    process.stdin.on('end', () => resolve(Buffer.concat(chunks).toString('utf8')));
    process.stdin.on('error', reject);
  });
}

async function main() {
  const input = await readStdin();
  let body;
  try {
    body = JSON.parse(input);
  } catch (e) {
    process.stdout.write(
      JSON.stringify([
        {
          testCaseId: null,
          responseText: '',
          passed: false,
          failureReason: `Invalid JSON on stdin: ${e.message}`,
          visualStatus: 'Error',
        },
      ])
    );
    process.exit(1);
    return;
  }

  const { channelUrl, testCases } = body;
  if (!channelUrl || !Array.isArray(testCases) || testCases.length === 0) {
    process.stdout.write(
      JSON.stringify([
        {
          testCaseId: testCases?.[0]?.id ?? null,
          responseText: '',
          passed: false,
          failureReason: 'channelUrl and a non-empty testCases array are required',
          visualStatus: 'Error',
        },
      ])
    );
    process.exit(1);
    return;
  }

  try {
    const results = await executeVisualTestRun(channelUrl, testCases, {
      onProgress: () => {},
    });
    process.stdout.write(JSON.stringify(results));
  } catch (err) {
    process.stdout.write(
      JSON.stringify([
        {
          testCaseId: testCases[0]?.id,
          responseText: '',
          passed: false,
          failureReason: `Visual test error: ${err.message}`,
          visualStatus: 'Error',
        },
      ])
    );
    process.exit(1);
  }
}

main();
