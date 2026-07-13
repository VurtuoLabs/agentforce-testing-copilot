let cachedAuth = null;
let authExpiry = 0;

async function getSalesforceAuth() {
  if (cachedAuth && Date.now() < authExpiry) {
    return cachedAuth;
  }

  const loginUrl = process.env.SF_LOGIN_URL || 'https://login.salesforce.com';
  const clientId = process.env.SF_CLIENT_ID;
  const clientSecret = process.env.SF_CLIENT_SECRET;
  const username = process.env.SF_USERNAME;
  const password = process.env.SF_PASSWORD;

  // Try Client Credentials first (supported in Enterprise+ and sandboxes)
  let params = new URLSearchParams({
    grant_type: 'client_credentials',
    client_id: clientId,
    client_secret: clientSecret
  });

  let response = await fetch(`${loginUrl}/services/oauth2/token`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: params.toString()
  });

  const body = await response.text();
  let data;
  try {
    data = JSON.parse(body);
  } catch {
    data = {};
  }

  const shouldFallback = !response.ok && username && password && (
    data.error === 'invalid_grant' ||
    data.error_description?.includes('request not supported') ||
    data.error_description?.includes('authentication failure')
  );

  // Fallback: Username-Password flow (works when Client Credentials fails, e.g. IP restrictions on Run As user)
  if (shouldFallback) {
    params = new URLSearchParams({
      grant_type: 'password',
      client_id: clientId,
      client_secret: clientSecret,
      username,
      password
    });
    response = await fetch(`${loginUrl}/services/oauth2/token`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: params.toString()
    });
    const fallbackBody = await response.text();
    try {
      data = JSON.parse(fallbackBody);
    } catch {
      throw new Error(`Salesforce auth failed: ${response.status} ${fallbackBody}`);
    }
  }

  if (!response.ok) {
    throw new Error(`Salesforce auth failed: ${response.status} ${body}`);
  }

  cachedAuth = {
    accessToken: data.access_token,
    instanceUrl: data.instance_url
  };
  // Cache for 1 hour
  authExpiry = Date.now() + 3600000;

  return cachedAuth;
}

module.exports = { getSalesforceAuth };
