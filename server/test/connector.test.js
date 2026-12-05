import test from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { createHash, randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StreamableHTTPClientTransport } from '@modelcontextprotocol/sdk/client/streamableHttp.js';
import { createApp } from '../app.js';
import { Store } from '../store.js';
import { normalizeWorkout } from '../validation.js';
const example = JSON.parse(readFileSync(new URL('../../examples/lunch-break-swim.json', import.meta.url))).workouts[0];
async function fixture(t) {
  const store = new Store(); const app = createApp({ store, enrollmentKey: 'test-setup-key' });
  const server = app.listen(0, '127.0.0.1'); await once(server, 'listening');
  const base = `http://127.0.0.1:${server.address().port}`;
  t.after(async () => { await new Promise(resolve => server.close(resolve)); store.close(); });
  async function request(path, body, token) {
    const response = await fetch(base + path, { method: body ? 'POST' : 'GET', headers: { ...(body && { 'Content-Type': 'application/json' }), ...(token && { Authorization: `Bearer ${token}` }) }, ...(body && { body: JSON.stringify(body) }), redirect: 'manual' });
    const text = await response.text(); let data; try { data = JSON.parse(text); } catch { data = text; }
    return { status: response.status, data, response };
  }
  return { store, base, request };
}
async function oauth(f, device) {
  const client = (await f.request('/oauth/register', { redirect_uris: ['https://example.com/callback'], client_name: 'Test AI', token_endpoint_auth_method: 'none' })).data;
  const verifier = 'A'.repeat(43), challenge = createHash('sha256').update(verifier).digest('base64url');
  const query = new URLSearchParams({ client_id: client.client_id, redirect_uri: client.redirect_uris[0], response_type: 'code', code_challenge: challenge, code_challenge_method: 'S256', state: 'test-state' });
  const page = await f.request('/oauth/authorize?' + query);
  assert.ok(page.response.headers.get('content-security-policy').includes("form-action 'self' https:"), 'OAuth form redirects must be permitted by CSP');
  const pending = /name="request" value="([^"]+)"/.exec(page.data)[1];
  const pairing = (await f.request('/device/connection-code', {}, device)).data.code;
  const authorized = await f.request('/oauth/authorize', { request: pending, code: pairing });
  assert.equal(authorized.status, 303);
  const redirect = new URL(authorized.response.headers.get('location')); assert.equal(redirect.searchParams.get('state'), 'test-state');
  const params = { grant_type: 'authorization_code', client_id: client.client_id, redirect_uri: client.redirect_uris[0], code: redirect.searchParams.get('code'), code_verifier: verifier };
  const wrong = await f.request('/oauth/token', { ...params, code_verifier: 'B'.repeat(43) }); assert.equal(wrong.status, 400);
  const tokens = await f.request('/oauth/token', params); assert.equal(tokens.status, 200);
  assert.equal((await f.request('/oauth/token', params)).status, 400);
  assert.equal((await f.request('/oauth/authorize', { request: pending, code: pairing })).status, 400);
  return { ...tokens.data, client_id: client.client_id };
}
test('OAuth PKCE, MCP writes, isolation, delivery receipts, refresh rotation, and revocation', async t => {
  const f = await fixture(t);
  assert.equal((await f.request('/device/register', {})).status, 403);
  const device = (await f.request('/device/register', { enrollmentKey: 'test-setup-key' })).data.token;
  const other = (await f.request('/device/register', { enrollmentKey: 'test-setup-key' })).data.token;
  assert.equal((await f.request('/mcp')).status, 401);
  assert.equal((await f.request('/device/commands')).status, 401);
  const tokens = await oauth(f, device);
  assert.equal((await f.request('/device/commands', undefined, tokens.access_token)).status, 401);
  assert.equal((await f.request('/mcp', undefined, device)).status, 401);
  const client = new Client({ name: 'test', version: '1' });
  await client.connect(new StreamableHTTPClientTransport(new URL(f.base + '/mcp'), { requestInit: { headers: { Authorization: 'Bearer ' + tokens.access_token } } }));
  t.after(() => client.close());
  const tools = await client.listTools(); assert.equal(tools.tools.length, 6);
  const call = async (name, args = {}) => { const result = await client.callTool({ name, arguments: args }); assert.ok(!result.isError, result.content[0].text); return JSON.parse(result.content[0].text); };
  const saved = await call('save_workout', { workout: example });
  assert.equal(saved.status, 'waiting_for_phone');
  const scheduled = await call('schedule_workout', { workoutID: saved.workoutID, date: '2026-12-15' });
  const retry = await call('schedule_workout', { workoutID: saved.workoutID, date: '2026-12-15' }); assert.equal(retry.commandID, scheduled.commandID);
  assert.equal((await f.request('/device/commands', undefined, other)).data.commands.length, 0);
  const inbox = (await f.request('/device/commands', undefined, device)).data.commands; assert.equal(inbox.length, 2);
  const wrongAck = await f.request('/device/receipts', { commandID: scheduled.commandID, status: 'submitted_to_apple', message: 'bad' }, other); assert.equal(wrongAck.status, 400);
  assert.equal((await f.request('/device/receipts', { commandID: scheduled.commandID, status: 'submitted_to_apple', message: 'Apple scheduler confirmed, watch unverified' }, device)).status, 200);
  assert.equal((await call('get_delivery_status', { commandID: scheduled.commandID })).status, 'submitted_to_apple');
  const revised = structuredClone(example); revised.name = 'Revised swim';
  await call('save_workout', { workout: revised });
  const replacement = await call('schedule_workout', { workoutID: saved.workoutID, date: '2026-12-15' });
  assert.equal(replacement.sessionID, scheduled.sessionID); assert.notEqual(replacement.commandID, scheduled.commandID);
  const removed = await call('remove_scheduled_workout', { sessionID: scheduled.sessionID }); assert.equal(removed.status, 'waiting_for_phone');
  assert.equal((await call('list_schedule')).sessions.length, 0);
  const rotated = await f.request('/oauth/token', { grant_type: 'refresh_token', client_id: tokens.client_id, refresh_token: tokens.refresh_token }); assert.equal(rotated.status, 200);
  assert.equal((await f.request('/oauth/token', { grant_type: 'refresh_token', client_id: tokens.client_id, refresh_token: tokens.refresh_token })).status, 400);
  assert.equal((await f.request('/device/disconnect', {}, device)).status, 200);
  assert.equal((await f.request('/mcp', undefined, rotated.data.access_token)).status, 401);
  assert.equal((await f.request('/device/commands', undefined, device)).status, 401);
  assert.equal(f.store.db.prepare('SELECT count(*) AS n FROM commands').get().n, 0);
});
test('invalid workout prescriptions and unknown fields never reach the queue', () => {
  assert.throws(() => normalizeWorkout({ ...example, pace: 5 }));
  assert.throws(() => normalizeWorkout({ ...example, name: ' ' }));
  assert.throws(() => normalizeWorkout({ ...example, sport: 'running' }));
  const invalid = structuredClone(example); invalid.blocks[0].steps[0].value = 51;
  assert.throws(() => normalizeWorkout(invalid));
  const good = normalizeWorkout({ name: 'Easy run', sport: 'running', blocks: [{ steps: [{ goal: 'time', value: 300, seconds: 0 }] }] });
  assert.match(good.id, /^[A-F0-9-]{36}$/);
});
test('OAuth rejects redirect substitution and HTTP callbacks', async t => {
  const f = await fixture(t);
  assert.equal((await f.request('/oauth/register', { redirect_uris: ['http://evil.test/callback'] })).status, 400);
  const c = (await f.request('/oauth/register', { redirect_uris: ['https://example.com/callback'] })).data;
  const query = new URLSearchParams({ client_id: c.client_id, redirect_uri: 'https://evil.test', response_type: 'code', code_challenge: 'A'.repeat(43), code_challenge_method: 'S256' });
  assert.equal((await f.request('/oauth/authorize?' + query)).status, 400);
});
test('persistent queue survives reopening and failed transactions roll back', async t => {
  const { mkdtempSync, rmSync } = await import('node:fs'); const { tmpdir } = await import('node:os');
  const path = mkdtempSync(tmpdir() + '/watch-connector-'); t.after(() => rmSync(path, { recursive: true, force: true }));
  let store = new Store(path + '/data.sqlite'); const account = randomUUID(); const queued = store.enqueue(account, { kind: 'save', workout: example }); store.close();
  store = new Store(path + '/data.sqlite');
  assert.equal(store.commands(account)[0].id, queued.commandID);
  assert.throws(() => store.transaction(() => { store.putWorkout(account, example); throw new Error('rollback'); }));
  assert.equal(store.list('workouts', account).length, 0); store.close();
});
