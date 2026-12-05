// Canonical product/legal content belongs to the dedicated PulsHealth section.
export function installProductPages(app, { appID = process.env.APPLE_APP_ID } = {}) {
  app.get('/.well-known/apple-app-site-association', (_req, res) => {
    if (!appID) return res.status(503).json({ error: 'APPLE_APP_ID is not configured.' });
    res.json({ applinks: { details: [{ appIDs: [appID], components: [{ '/': '/w/*/workout.json', exclude: true }, { '/': '/w/*' }] }] } });
  });
  app.get('/privacy', (_req, res) => res.redirect(302, 'https://pulshealth.com/watchworkoutpro/privacy/'));
  app.get('/support', (_req, res) => res.redirect(302, 'https://pulshealth.com/watchworkoutpro/support/'));
}
