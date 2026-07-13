const express = require('express');
const { visualRunRouter } = require('./src/routes/visualRun');
const { healthRouter } = require('./src/routes/health');

if (process.env.NODE_ENV !== 'production') {
  require('dotenv').config();
}

const app = express();
const PORT = process.env.PORT || 3000;

app.use(express.json({ limit: '50mb' }));

app.use((req, res, next) => {
  const apiKey = req.headers['x-api-key'];
  if (req.path === '/' || req.path === '/health') return next();
  // Allow GET to visual-run results (for browser UI) - runId acts as secret
  if (req.method === 'GET' && /^\/api\/visual-run\/[^/]+\/results$/.test(req.path)) return next();
  if (!process.env.API_KEY || apiKey === process.env.API_KEY) return next();
  return res.status(401).json({ error: 'Unauthorized' });
});

app.get('/', (_req, res) => {
  res.json({
    service: 'AFTC Visual Test Service',
    status: 'running',
    endpoints: {
      health: '/health',
      visualRun: '/api/visual-run',
      resultsViewer: '/api/visual-run/:runId/results (HTML in browser, JSON with Accept: application/json)'
    }
  });
});

app.use('/health', healthRouter);
app.use('/api', visualRunRouter);

app.use((err, _req, res, _next) => {
  console.error('Unhandled error:', err);
  res.status(500).json({ error: err.message });
});

app.listen(PORT, () => {
  console.log(`AFTC Visual Test Service running on port ${PORT}`);
});
