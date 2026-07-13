#!/usr/bin/env node
/**
 * Test Salesforce OAuth 2.0 Client Credentials flow.
 * Run: SF_CLIENT_ID=<consumer_key> SF_CLIENT_SECRET=<consumer_secret> SF_LOGIN_URL=<optional> node scripts/test-salesforce-auth.js
 *
 * If your org is a sandbox, use: SF_LOGIN_URL=https://test.salesforce.com
 * If your org uses My Domain: SF_LOGIN_URL=https://yourdomain.my.salesforce.com
 */

const loginUrl = process.env.SF_LOGIN_URL || 'https://login.salesforce.com';
const clientId = process.env.SF_CLIENT_ID;
const clientSecret = process.env.SF_CLIENT_SECRET;

if (!clientId || !clientSecret) {
  console.error('Usage: SF_CLIENT_ID=<key> SF_CLIENT_SECRET=<secret> [SF_LOGIN_URL=<url>] node scripts/test-salesforce-auth.js');
  process.exit(1);
}

async function test() {
  console.log('Testing OAuth Client Credentials flow...');
  console.log('Login URL:', loginUrl);
  console.log('Client ID:', clientId.substring(0, 20) + '...');
  console.log('');

  const params = new URLSearchParams({
    grant_type: 'client_credentials',
    client_id: clientId,
    client_secret: clientSecret
  });

  const response = await fetch(`${loginUrl}/services/oauth2/token`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: params.toString()
  });

  const body = await response.text();
  let json;
  try {
    json = JSON.parse(body);
  } catch {
    json = { raw: body };
  }

  if (!response.ok) {
    console.error('FAILED:', response.status, response.statusText);
    console.error(JSON.stringify(json, null, 2));
    if (json.error === 'invalid_grant' && json.error_description?.includes('request not supported')) {
      console.error('\n--- TROUBLESHOOTING ---');
      console.error('This error usually means:');
      console.error('1. Client Credentials flow is NOT enabled on your Connected App');
      console.error('   → Setup → App Manager → [Your App] → Edit → Enable "Client Credentials Flow"');
      console.error('2. No "Run As" user is assigned');
      console.error('   → App Manager → [Your App] → Manage → Edit Policies → Client Credentials Flow → Run As');
      console.error('3. Wrong login URL (sandbox vs production)');
      console.error('   → Try SF_LOGIN_URL=https://test.salesforce.com for sandboxes');
      console.error('   → Or your My Domain: SF_LOGIN_URL=https://yourdomain.my.salesforce.com');
    }
    process.exit(1);
  }

  console.log('SUCCESS! Access token obtained.');
  console.log('Instance URL:', json.instance_url);
  console.log('Token (first 30 chars):', json.access_token?.substring(0, 30) + '...');
  console.log('\nHeroku config vars should be:');
  console.log('  SF_LOGIN_URL=' + loginUrl);
  console.log('  SF_CLIENT_ID=' + clientId);
  console.log('  SF_CLIENT_SECRET=<your-secret>');
}

test().catch(err => {
  console.error(err);
  process.exit(1);
});
