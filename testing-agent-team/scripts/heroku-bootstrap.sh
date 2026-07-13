#!/usr/bin/env bash
# Run from repo root after: heroku login
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="${1:-}"
if [[ -z "$APP_NAME" ]]; then
  echo "Usage: $0 <unique-app-name>"
  echo "Example: $0 myco-agent-test-team"
  exit 1
fi

heroku apps:create "$APP_NAME" --manifest
heroku config:set PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 WEB_CONCURRENCY=1 -a "$APP_NAME" || true

git remote remove heroku 2>/dev/null || true
heroku git:remote -a "$APP_NAME"
git push heroku main
heroku ps:scale web=1 worker=1 -a "$APP_NAME"

echo "Done. Set config from .env.example (SF_*, ENCRYPTION_KEY, LLM keys, SF_CALLBACK_URL):"
echo "  heroku config:set -a $APP_NAME SF_CALLBACK_URL=https://$APP_NAME.herokuapp.com/auth/callback ..."
