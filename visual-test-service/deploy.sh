#!/bin/bash
# Deploy AFTC Visual Test Service to Heroku
# Run: ./deploy.sh

set -e

echo "=== AFTC Visual Test Service - Heroku Deploy ==="

# Check Heroku CLI
if ! command -v heroku &> /dev/null; then
  echo "Heroku CLI not found. Install with: brew install heroku"
  exit 1
fi

# Login (opens browser if needed)
echo "Checking Heroku login..."
heroku auth:whoami 2>/dev/null || heroku login

# Create app and add remote if needed
APP_NAME="aftc-visual-test-service"

# Playwright buildpack requires heroku-22 (not heroku-24)
echo "Setting stack to heroku-22 (required by Playwright buildpack)..."
heroku stack:set heroku-22 -a $APP_NAME 2>/dev/null || true

if ! heroku apps:info -a $APP_NAME &>/dev/null; then
  echo "Creating Heroku app..."
  heroku create $APP_NAME
else
  echo "App exists. Adding heroku remote if missing..."
  git remote add heroku https://git.heroku.com/$APP_NAME.git 2>/dev/null || true
fi

# Set buildpacks (Playwright first, then Node.js)
echo "Configuring buildpacks..."
heroku buildpacks:clear -a $APP_NAME
heroku buildpacks:add -i 1 https://github.com/playwright-community/heroku-playwright-buildpack -a $APP_NAME
heroku buildpacks:add -i 2 heroku/nodejs -a $APP_NAME

# Optional: Chromium only (smaller slug)
heroku config:set PLAYWRIGHT_BUILDPACK_BROWSERS=chromium -a $APP_NAME 2>/dev/null || true

echo ""
echo "IMPORTANT: Set these config vars before first run:"
echo "  heroku config:set API_KEY=your-api-key -a $APP_NAME"
echo "  heroku config:set SF_CLIENT_ID=... -a $APP_NAME"
echo "  heroku config:set SF_CLIENT_SECRET=... -a $APP_NAME"
echo ""
read -p "Press Enter to deploy (or Ctrl+C to set config first)..."

# Deploy
echo "Deploying..."
git push heroku main

echo ""
echo "=== Deploy complete! ==="
heroku open -a $APP_NAME
echo "App URL: https://$APP_NAME.herokuapp.com"
echo "Health check: curl https://$APP_NAME.herokuapp.com/health"
