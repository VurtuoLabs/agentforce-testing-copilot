# Visual Test Service Troubleshooting

## Push vs Poll

The service **pushes results to Salesforce** when OAuth is configured (Client Credentials or Username-Password). Salesforce sends a `callbackUrl` with each request; when the visual test completes, Heroku POSTs results to that REST endpoint. The Apex handler publishes `AFTC_Progress__e` platform events for real-time UI updates.

- **Push (preferred)**: Requires `SF_CLIENT_ID` + `SF_CLIENT_SECRET` (and optionally `SF_USERNAME`/`SF_PASSWORD` for Dev Edition). No polling.
- **Poll (fallback)**: If OAuth is not configured, Salesforce polls the `/results` endpoint every 10 seconds until done.

## Test Results Summary

| Check | Status |
|-------|--------|
| Heroku health endpoint | ✅ **OK** – `https://aftc-visual-test-service-36469ae6d22e.herokuapp.com/health` returns 200 |
| Salesforce → Heroku callout | ✅ **OK** – Visual run is triggered (202 Accepted) |
| Heroku → Salesforce OAuth | ❌ **FAILING** – "request not supported on this domain" |

## The Problem

The Heroku app receives the visual test request from Salesforce and returns 202 Accepted. But when it tries to **push results back** to Salesforce, it must authenticate. Client Credentials flow is failing with:

```json
{"error":"invalid_grant","error_description":"request not supported on this domain"}
```

## Root Cause

**Client Credentials flow is not supported in Developer Edition orgs** (e.g. orgfarm-*.lightning.force.com). It only works in Enterprise Edition and above, or sandboxes.

## Fix: Enable Client Credentials Flow

### Step 1: Enable in Connected App

1. Go to **Setup** → **App Manager**
2. Find your Connected App (the one with the Consumer Key you're using)
3. Click the dropdown → **Edit**
4. Under **API (Enable OAuth Settings)**:
   - Check **Enable Client Credentials Flow**
   - Accept the security warning
5. **Save**

### Step 2: Assign "Run As" User

1. In **App Manager**, click the dropdown for your app → **Manage** (not Edit)
2. Click **Edit Policies**
3. Under **Client Credentials Flow**:
   - Set **Run As** to a user (e.g. an Integration user)
   - This user must have **API Only** permission
   - The user needs access to the REST endpoint that receives test results (`/services/apexrest/aftc/visual-test/results`)
4. **Save**

### Step 3: Use Correct Login URL

- **Production**: `https://login.salesforce.com`
- **Sandbox**: `https://test.salesforce.com`
- **My Domain**: `https://yourdomain.my.salesforce.com` (or `https://yourdomain--sandboxname.sandbox.my.salesforce.com`)

Set in Heroku:

```bash
heroku config:set SF_LOGIN_URL=https://login.salesforce.com   # or test.salesforce.com for sandbox
heroku config:set SF_CLIENT_ID=your-consumer-key
heroku config:set SF_CLIENT_SECRET=your-consumer-secret
```

### Step 4: Verify OAuth Locally

```bash
cd visual-test-service
SF_CLIENT_ID=your-consumer-key SF_CLIENT_SECRET=your-consumer-secret node scripts/test-salesforce-auth.js
```

If successful, you'll see `SUCCESS! Access token obtained.`

---

## Workaround: Username-Password Flow (Developer Edition)

If your org is **Developer Edition** or Client Credentials isn't supported, use the Username-Password flow fallback. The service will try Client Credentials first, then automatically fall back when it gets "request not supported".

**Set these Heroku config vars:**

```bash
heroku config:set SF_USERNAME=your-integration-user@yourorg.com
heroku config:set SF_PASSWORD=yourpassword
```

If your org has IP restrictions, append the security token to the password:
```bash
heroku config:set SF_PASSWORD=yourpasswordYourSecurityToken
```

The Connected App must allow the password flow (most do by default when OAuth is enabled). The user needs API access and permission to call the visual test results REST endpoint.

---

## Viewing Heroku Logs (Debugging Failures)

When something fails on the Heroku side, use these commands to inspect logs. Replace `aftc-visual-test-service` with your actual Heroku app name (e.g. `aftc-visual-test-service-36469ae6d22e` if you used an auto-generated name):

### Real-time logs (streaming)

```bash
heroku logs --tail -a aftc-visual-test-service
```

Shows live output from your app. Run a visual test from Salesforce while this is active to see requests, errors, and `console.log`/`console.error` output.

### Recent logs (last 1500 lines)

```bash
heroku logs -n 500 -a aftc-visual-test-service
```

### Filter by source

```bash
# App logs only (excludes router, buildpack)
heroku logs --tail -a aftc-visual-test-service --source app

# Errors only
heroku logs -a aftc-visual-test-service | grep -i error
```

### Heroku Dashboard

1. Go to [Heroku Dashboard](https://dashboard.heroku.com/)
2. Open your app (e.g. `aftc-visual-test-service`)
3. Click **More** (top right) → **View logs**

### What to look for

- **401 Unauthorized** – API key mismatch; check `API_KEY` config var vs Named Credential
- **OAuth errors** – `invalid_grant`, `request not supported` → see Client Credentials / Username-Password sections above
- **Playwright / browser errors** – Chromium launch failures, timeouts; check buildpack and `PLAYWRIGHT_BUILDPACK_BROWSERS`
- **Unhandled error:** – Caught by Express error handler; full stack trace appears in logs

---

## Security Note

**Rotate your credentials.** Consumer Key and Consumer Secret shared in chat should be regenerated:

1. Setup → App Manager → [Your App] → Manage
2. Regenerate Consumer Secret
3. Update Heroku config: `heroku config:set SF_CLIENT_SECRET=new-secret`
