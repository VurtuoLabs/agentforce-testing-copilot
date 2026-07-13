const { Router } = require('express');
const healthRouter = Router();

healthRouter.get('/', (_req, res) => {
  res.json({ status: 'ok', service: 'aftc-visual-test-service', timestamp: new Date().toISOString() });
});

module.exports = { healthRouter };
