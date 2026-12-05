import express from 'express';
import { rateLimit } from 'express-rate-limit';
import { randomUUID, createHash } from 'node:crypto';
import { z } from 'zod';
import { McpServer } from '@modelcontextprotocol/sdk/server/mcp.js';
import { StreamableHTTPServerTransport } from '@modelcontextprotocol/sdk/server/streamableHttp.js';
import { Store, secret, hash } from './store.js';
import { normalizeWorkout, validateDate } from './validation.js';
import { installSharing } from './sharing.js';
import { installProductPages } from './product-pages.js';
import { installAppStoreNotifications } from './app-store-notifications.js';
const escape = s => String(s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const page = body => `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Watch Workout Pro</title><style>body{font:17px system-ui;max-width:560px;margin:10vh auto;padding:24px;color:#14283f}input,button{font:inherit;padding:14px;border-radius:10px;margin:10px 0;width:100%;box-sizing:border-box}button{background:#125bc7;color:white;border:0}code{overflow-wrap:anywhere}p{line-height:1.6}</style><h1>Watch Workout Pro</h1>${body}</html>`;
export function createApp({ store = new Store(), baseURL = 'http://localhost:3000', shareURL, enrollmentKey, appID, appDownloadURL, notificationOptions } = {}) {
  const base = new URL(baseURL).origin;
  const app = express();
  // Exactly one ingress proxy hop (Traefik); rate limits also cap globally below.
  app.set('trust proxy', 1);
  app.use((req, res, next) => {
    res.set({ 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', 'Referrer-Policy': 'no-referrer', 'X-Robots-Tag': 'noindex', 'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'; img-src 'self'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'" }); next();
  });
  app.get('/healthz', (_req, res) => res.json({ ok: true }));
  installProductPages(app, { appID });
  app.use(rateLimit({ windowMs: 60000, limit: 300, standardHeaders: 'draft-7', legacyHeaders: false }));
  app.use(express.json({ limit: '1mb' })); app.use(express.urlencoded({ extended: false, limit: '16kb' }));
  if (notificationOptions) app.locals.alertDelivery = installAppStoreNotifications(app, notificationOptions);
  const authLimiter = rateLimit({ windowMs: 60000, limit: 20, standardHeaders: 'draft-7', legacyHeaders: false });
  app.use(['/oauth', '/device/register'], authLimiter);
  const credential = (req, kind) => { const row = store.authenticate(req.headers.authorization?.replace(/^Bearer /, ''), kind); if (!row) { const e = new Error('Sign in to Watch Workout Pro.'); e.status = 401; throw e; } return row; };
  installSharing(app, { store, base: shareURL ? new URL(shareURL).origin : base, legacyBase: shareURL ? base : undefined, appID, appDownloadURL });
  app.get('/', (_req, res) => res.type('html').send(page('<p>Create workouts in ChatGPT or Claude and send them to Apple Workout using your iPhone.</p><p>For first-time setup, open your private connector setup file in Watch Workout Pro. Add this connector URL to your assistant:</p><code>' + escape(base + '/mcp') + '</code><p>When asked to authorize, use a fresh connection code from the app. Your iPhone must sync to deliver workouts; watch delivery is not guaranteed until you check the watch.</p>')));
  app.get('/.well-known/oauth-protected-resource/mcp', (_req, res) => res.json({ resource: base + '/mcp', authorization_servers: [base], scopes_supported: ['workouts'] }));
  app.get('/.well-known/oauth-authorization-server', (_req, res) => res.json({ issuer: base, authorization_endpoint: base + '/oauth/authorize', token_endpoint: base + '/oauth/token', registration_endpoint: base + '/oauth/register', revocation_endpoint: base + '/oauth/revoke', response_types_supported: ['code'], grant_types_supported: ['authorization_code', 'refresh_token'], code_challenge_methods_supported: ['S256'], token_endpoint_auth_methods_supported: ['none'], scopes_supported: ['workouts'] }));
  app.post('/device/register', (req, res) => {
    if (enrollmentKey && req.body.enrollmentKey !== enrollmentKey) return res.status(403).json({ error: 'Enter the server setup key to connect this iPhone.' });
    const account = randomUUID(); store.db.prepare('INSERT INTO accounts VALUES (?)').run(account);
    res.json({ token: store.issue(account, 'device', null, 365 * 86400) });
  });
  app.post('/device/connection-code', (req, res) => { const { account } = credential(req, 'device'); res.json({ code: store.grant({ type: 'pair', account }, 300), expiresIn: 300 }); });
  app.get('/device/commands', (req, res) => { const { account } = credential(req, 'device'); res.json({ commands: store.commands(account) }); });
  app.post('/device/receipts', (req, res) => {
    const { account } = credential(req, 'device');
    const receipt = z.object({ commandID: z.string().uuid(), status: z.enum(['received_on_phone', 'submitted_to_apple', 'completed', 'removed', 'rejected']), message: z.string().max(1000) }).strict().parse(req.body);
    store.receipt(account, receipt.commandID, receipt); res.json({ ok: true });
  });
  app.post('/device/disconnect', (req, res) => {
    const { account } = credential(req, 'device');
    // Revoke the entire connection. Keep the phone's local workout library.
    store.transaction(() => {
      store.db.prepare('DELETE FROM credentials WHERE account=?').run(account);
      for (const row of store.db.prepare('SELECT digest,data FROM grants').all()) if (JSON.parse(row.data).account === account) store.db.prepare('DELETE FROM grants WHERE digest=?').run(row.digest);
      for (const table of ['commands', 'workouts', 'sessions']) store.db.prepare(`DELETE FROM ${table} WHERE account=?`).run(account);
      store.db.prepare('DELETE FROM accounts WHERE id=?').run(account);
    }); res.json({ ok: true });
  });
  app.post('/oauth/register', (req, res) => {
    const input = z.object({ redirect_uris: z.array(z.string().url()).min(1).max(10), client_name: z.string().max(100).optional(), token_endpoint_auth_method: z.literal('none').optional() }).passthrough().parse(req.body);
    for (const uri of input.redirect_uris) { const u = new URL(uri); if (u.protocol !== 'https:' || u.username || u.password || u.hash) throw new Error('HTTPS callback URLs are required.'); }
    const id = secret(); const client = { client_id: id, client_name: input.client_name ?? 'AI assistant', redirect_uris: input.redirect_uris, token_endpoint_auth_method: 'none', grant_types: ['authorization_code', 'refresh_token'], response_types: ['code'] };
    store.db.prepare('INSERT INTO clients VALUES (?,?)').run(id, JSON.stringify(client)); res.status(201).json(client);
  });
  function authorization(query) {
    const q = z.object({ client_id: z.string(), redirect_uri: z.string(), response_type: z.literal('code'), code_challenge: z.string().regex(/^[A-Za-z0-9_-]{43}$/), code_challenge_method: z.literal('S256'), state: z.string().max(2048).optional(), scope: z.string().optional(), resource: z.string().optional() }).passthrough().parse(query);
    const row = store.db.prepare('SELECT data FROM clients WHERE id=?').get(q.client_id);
    if (!row || !JSON.parse(row.data).redirect_uris.includes(q.redirect_uri)) throw new Error('Unknown client or callback URL.');
    if (q.resource && q.resource !== base + '/mcp') throw new Error('Invalid resource.');
    if (q.scope && q.scope !== 'workouts') throw new Error('Invalid scope.');
    return { ...q, name: JSON.parse(row.data).client_name };
  }
  app.get('/oauth/authorize', (req, res) => {
    const q = authorization(req.query); const request = store.grant({ type: 'request', ...q });
    // Chromium applies form-action to redirects too; OAuth must return to the HTTPS callback.
    res.set('Content-Security-Policy', "default-src 'none'; style-src 'unsafe-inline'; img-src 'self'; form-action 'self' https:; frame-ancestors 'none'; base-uri 'none'");
    res.type('html').send(page(`<h2>Connect ${escape(q.name)}</h2><p>This assistant will be able to read, create, update, schedule, and remove workouts through your iPhone.</p><p>Enter a fresh connection code generated by Watch Workout Pro. Only enter it here if you started this connection.</p><form method="post" action="/oauth/authorize"><input type="hidden" name="request" value="${escape(request)}"><label>Connection code<input name="code" required autocomplete="off" spellcheck="false"></label><button>Allow workout access</button></form>`));
  });
  app.post('/oauth/authorize', (req, res) => {
    const result = store.transaction(() => {
      const request = store.peek(req.body.request), pairing = store.peek(req.body.code?.trim());
      if (request?.type !== 'request' || pairing?.type !== 'pair') throw new Error('Invalid or expired code. Generate a fresh code in the app.');
      store.consume(req.body.request); store.consume(req.body.code.trim());
      const code = store.grant({ type: 'authorization', account: pairing.account, client: request.client_id, redirect: request.redirect_uri, challenge: request.code_challenge });
      const redirect = new URL(request.redirect_uri); redirect.searchParams.set('code', code); if (request.state) redirect.searchParams.set('state', request.state); return redirect.href;
    }); res.redirect(303, result);
  });
  app.post('/oauth/token', (req, res) => {
    const b = req.body;
    try {
      const result = store.transaction(() => {
        let account;
        if (b.grant_type === 'authorization_code') {
          const grant = store.peek(b.code);
          const challenge = createHash('sha256').update(String(b.code_verifier ?? '')).digest('base64url');
          if (grant?.type !== 'authorization' || grant.client !== b.client_id || grant.redirect !== b.redirect_uri || grant.challenge !== challenge || !/^[A-Za-z0-9._~-]{43,128}$/.test(b.code_verifier ?? '')) throw new Error('invalid_grant');
          account = grant.account; store.consume(b.code);
        } else if (b.grant_type === 'refresh_token') {
          const refresh = store.authenticate(b.refresh_token, 'refresh');
          if (!refresh || refresh.client !== b.client_id) throw new Error('invalid_grant');
          account = refresh.account; store.db.prepare('DELETE FROM credentials WHERE digest=?').run(hash(b.refresh_token));
        } else throw new Error('unsupported_grant_type');
        return { access_token: store.issue(account, 'access', b.client_id), refresh_token: store.issue(account, 'refresh', b.client_id, 90 * 86400), expires_in: 3600, token_type: 'Bearer', scope: 'workouts' };
      }); res.json(result);
    } catch { res.status(400).json({ error: 'invalid_grant' }); }
  });
  app.post('/oauth/revoke', (req, res) => { store.db.prepare('DELETE FROM credentials WHERE digest=? AND client=?').run(hash(req.body.token ?? ''), req.body.client_id ?? ''); res.json({}); });
  app.all('/mcp', async (req, res, next) => {
    let identity;
    try { identity = credential(req, 'access'); } catch {
      res.set('WWW-Authenticate', `Bearer resource_metadata="${base}/.well-known/oauth-protected-resource/mcp"`); return res.status(401).json({ error: 'unauthorized' });
    }
    if (req.headers.origin && req.headers.origin !== base) return res.status(403).json({ error: 'Origin not allowed' });
    if (req.method !== 'POST') return res.status(405).set('Allow', 'POST').json({ error: 'Method not allowed' });
    const server = makeMCP(store, identity.account);
    const transport = new StreamableHTTPServerTransport({ sessionIdGenerator: undefined, enableJsonResponse: true });
    res.on('close', () => { void transport.close(); void server.close(); });
    try { await server.connect(transport); await transport.handleRequest(req, res, req.body); } catch (e) { next(e); }
  });
  app.use((error, _req, res, _next) => { if (!res.headersSent) res.status(error.status ?? 400).json({ error: error.message?.slice(0, 1000) ?? 'Request failed' }); });
  return app;
}
export function makeMCP(store, account) {
  const server = new McpServer({ name: 'watch-workout-pro', version: '1.0.0' }, { instructions: 'Support all activities accepted by save_workout. Use time or open steps for strength and stationary activities; reps and weight are text instructions, not automatic tracking. Send-offs are pool-swim only. Time values are seconds. Ask for the intended date before scheduling; use YYYY-MM-DD in the user’s local calendar. Server acceptance is NOT watch delivery. Query get_delivery_status after phone sync. Never claim a workout is on the watch. Updating a saved workout does not change scheduled snapshots; explicitly schedule again to replace one.' });
  const result = value => ({ content: [{ type: 'text', text: JSON.stringify(value) }], structuredContent: value });
  function tool(name, description, inputSchema, readOnly, action) {
    server.registerTool(name, { description, inputSchema, annotations: { readOnlyHint: readOnly, destructiveHint: !readOnly, idempotentHint: readOnly || name === 'schedule_workout', openWorldHint: false } }, async args => {
      try { return result(action(args)); } catch (error) { return { isError: true, content: [{ type: 'text', text: error.message }] }; }
    });
  }
  tool('list_workouts', 'Read workouts created through this connector. Local-only iPhone workouts are not uploaded.', {}, true, () => ({ workouts: store.list('workouts', account) }));
  tool('save_workout', 'Create or update a saved workout. Supply the existing workout UUID when revising. Omit id for a new workout. Goals: distance, time (seconds), energy (kcal), open, sendOff (pool swim distance plus interval seconds). Strength and other non-distance custom activities use supported time/energy/open goals, with rep/weight cues in names. Version 2 supports custom, singleGoal, pacer, and swimBikeRun workout kinds; energy in kcal; typed heart rate, cadence, power, speed and pace alerts. Apple validates device capability on import. Pool swims require whole pool lengths. Does not schedule.', { workout: z.object({ id: z.string().uuid().optional(), name: z.string(), sport: z.enum(["swimming", "running", "cycling", "strength", "functionalStrength", "hiit", "core", "mixedCardio", "walking", "hiking", "rowing", "elliptical", "stairClimbing", "jumpRope", "yoga", "pilates", "boxing", "kickboxing", "dance", "flexibility", "cooldown", "other"]), unit: z.enum(['meters', 'yards', 'kilometers', 'miles']).optional(), indoor: z.boolean().optional(), poolLength: z.number().optional(), favorite: z.boolean().optional(), notes: z.string().optional(), warmup: stepSchema().nullable().optional(), cooldown: stepSchema().nullable().optional(), kind: z.enum(['custom', 'singleGoal', 'pacer', 'swimBikeRun']).optional(), location: z.enum(['indoor','outdoor','unknown']).optional(), swimmingLocation: z.enum(['pool','openWater','unknown']).optional(), goal: stepSchema().optional(), pacerDistance: z.number().optional(), pacerTime: z.number().optional(), activities: z.array(z.object({sport: z.enum(['swimming','cycling','running']), location: z.enum(['indoor','outdoor','unknown']).optional(), swimmingLocation: z.enum(['pool','openWater','unknown']).optional()}).strict()).optional(), blocks: z.array(z.object({ id: z.string().uuid().optional(), repeats: z.number().int().optional(), steps: z.array(stepSchema()) }).strict()).optional() }).strict() }, false, ({ workout }) => {
    const normalized = normalizeWorkout(workout);
    return store.transaction(() => { store.putWorkout(account, normalized); return { ...store.enqueue(account, { kind: 'save', workout: normalized }), workoutID: normalized.id }; });
  });
  tool('schedule_workout', 'Schedule a saved workout for YYYY-MM-DD. Repeating the same prescription/date reuses the delivery command; a revised prescription explicitly replaces the scheduled snapshot. Phone authorization is required. Does not start a recording.', { workoutID: z.string().uuid(), date: z.string() }, false, ({ workoutID, date }) => store.transaction(() => {
    validateDate(date); const workout = store.workout(account, workoutID);
    const existing = store.list('sessions', account).find(s => s.workout.id === workout.id && s.date === date);
    if (existing && JSON.stringify(existing.workout) === JSON.stringify(workout)) return { sessionID: existing.id, commandID: existing.commandID, ...store.status(account, existing.commandID) };
    const id = existing?.id ?? randomUUID().toUpperCase();
    const delivery = store.enqueue(account, { kind: 'schedule', workout, date, sessionID: id });
    store.db.prepare('INSERT OR REPLACE INTO sessions VALUES (?,?,?)').run(account, id, JSON.stringify({ id, workout, date, commandID: delivery.commandID }));
    return { ...delivery, sessionID: id };
  }));
  tool('list_schedule', 'Read sessions scheduled through this connector, including latest phone-reported delivery status.', {}, true, () => ({ sessions: store.list('sessions', account).map(s => ({ ...s, delivery: store.status(account, s.commandID) })) }));
  tool('remove_scheduled_workout', 'Remove a connector session by sessionID. Apple removal requires the phone to sync. Keeps the saved workout.', { sessionID: z.string().uuid() }, false, ({ sessionID }) => store.transaction(() => {
    const id = sessionID.toUpperCase();
    if (!store.list('sessions', account).some(s => s.id === id)) throw new Error('Session not found.');
    const delivery = store.enqueue(account, { kind: 'remove', sessionID: id });
    store.db.prepare('DELETE FROM sessions WHERE account=? AND id=?').run(account, id); return delivery;
  }));
  tool('get_delivery_status', 'Read the last phone-reported status for a commandID. submitted_to_apple means the scheduler accepted it; actual watch visibility remains unverified.', { commandID: z.string().uuid() }, true, ({ commandID }) => store.status(account, commandID.toUpperCase()));
  return server;
}
function stepSchema() { return z.object({ id: z.string().uuid().optional(), name: z.string().optional(), role: z.enum(['work', 'recovery']).optional(), goal: z.enum(['distance', 'time', 'open', 'sendOff', 'energy']), value: z.number().optional(), seconds: z.number().optional(), heartRateZone: z.number().int().nullable().optional(), alert: alertSchema().nullable().optional() }).strict(); }

function alertSchema() { return z.object({kind: z.enum(['heartRateZone','heartRateRange','speedThreshold','speedRange','cadenceThreshold','cadenceRange','powerThreshold','powerRange','powerZone']), value: z.number().optional(), upper: z.number().optional(), zone: z.number().int().optional(), unit: z.enum(['countPerMinute','watts','metersPerSecond','kilometersPerHour','milesPerHour','secondsPerKilometer','secondsPerMile']).optional(), metric: z.enum(['current','average']).optional()}).strict(); }
