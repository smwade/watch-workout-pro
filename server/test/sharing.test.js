import test from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { createApp } from '../app.js';
import { Store } from '../store.js';
const workout = { name: 'Lunch with friends', sport: 'running', notes: 'Easy effort', favorite: true, blocks: [{ repeats: 4, steps: [{ name: 'Work', goal: 'time', value: 180 }, { name: 'Rest', role: 'recovery', goal: 'time', value: 60 }] }] };
async function fixture(t, appID = 'TEAM.com.ordinaryrocket.watchworkoutpro', appDownloadURL) {
  const store = new Store();
  const server = createApp({ store, baseURL: 'https://workouts.ordinaryrocket.com', shareURL: 'https://workouts.pulshealth.com', appID, appDownloadURL }).listen(0, '127.0.0.1');
  await once(server, 'listening');
  const base = `http://127.0.0.1:${server.address().port}`;
  t.after(async () => { await new Promise(resolve => server.close(resolve)); store.close(); });
  const publish = input => fetch(base + '/shares', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(input) });
  return { store, base, publish };
}
test('public shares are immutable independent snapshots, reusable and isolated from accounts', async t => {
  const f = await fixture(t);
  const input = { ...workout, id: '74D01BD9-8B94-4DAF-936A-EEECBF4FF0C0', blocks: [{ id: '74D01BD9-8B94-4DAF-936A-EEECBF4FF0C1', repeats: 4, steps: [{ id: '74D01BD9-8B94-4DAF-936A-EEECBF4FF0C2', name: 'Work', goal: 'time', value: 180 }] }] };
  const first = await (await f.publish(input)).json();
  assert.equal((await (await f.publish(input)).json()).url, first.url);
  assert.equal((await (await f.publish(Object.fromEntries(Object.entries(input).reverse()))).json()).url, first.url);
  assert.equal(new URL(first.url).origin, 'https://workouts.pulshealth.com');
  const discovery = await (await fetch(f.base + '/.well-known/oauth-authorization-server')).json();
  assert.equal(discovery.issuer, 'https://workouts.ordinaryrocket.com');
  const legacy = await (await fetch(f.base + '/shares', { method: 'POST', headers: { 'Content-Type': 'application/json', 'X-Forwarded-Host': 'workouts.ordinaryrocket.com' }, body: JSON.stringify(input) })).json();
  assert.equal(new URL(legacy.url).origin, 'https://workouts.ordinaryrocket.com');
  assert.equal(new URL(legacy.url).pathname, new URL(first.url).pathname);
  const path = new URL(first.url).pathname;
  const bundle = await (await fetch(f.base + path + '/workout.json')).json();
  assert.equal(bundle.schemaVersion, 2);
  assert.equal(bundle.workouts.length, 1);
  assert.notEqual(bundle.workouts[0].id, input.id);
  assert.equal(bundle.workouts[0].favorite, false);
  assert.equal(bundle.workouts[0].notes, input.notes);
  assert.equal(f.store.db.prepare('SELECT count(*) AS n FROM accounts').get().n, 0);
  assert.notEqual((await (await f.publish({ ...input, name: 'Changed later' })).json()).url, first.url);
  assert.equal((await (await fetch(f.base + path + '/workout.json')).json()).workouts[0].name, input.name);
});
test('landing page has safe previews and complete steps, with app fallback and PNG image', async t => {
  const f = await fixture(t);
  const shared = await (await f.publish({ ...workout, name: '<script>alert(1)</script>', notes: '<img src=x onerror=alert(1)>' })).json();
  const path = new URL(shared.url).pathname;
  const response = await fetch(f.base + path), html = await response.text();
  assert.equal(response.status, 200);
  assert.match(html, /og:title/); assert.match(html, /running · 16:00/);
  assert.match(html, /Set 1 · 4 repeats/); assert.match(html, /Rest/);
  assert.match(html, /watchworkoutpro:\/\/share\//);
  assert.ok(!html.includes('<script>')); assert.ok(!html.includes('<img src=x'));
  assert.ok(html.includes(`${shared.url}/preview-v2.png`));
  assert.match(html, /og:image:width" content="1200/);
  assert.match(html, /Workout structure: work and recovery/);
  const image = await fetch(f.base + path + '/preview-v2.png');
  assert.equal(image.headers.get('content-type'), 'image/png');
  const png = Buffer.from(await image.arrayBuffer());
  assert.equal(png.readUInt32BE(16), 1200);
  assert.equal(png.readUInt32BE(20), 630);
  assert.equal((await fetch(f.base + '/w/bad/preview-v2.png')).status, 404);
  const icon = await fetch(f.base + '/share-icon.png');
  assert.equal(icon.headers.get('content-type'), 'image/png');
  assert.equal(Buffer.from(await icon.arrayBuffer()).subarray(1, 4).toString(), 'PNG');
});
test('universal link association is scoped to workouts and uses configured signing identity', async t => {
  const f = await fixture(t);
  const association = await (await fetch(f.base + '/.well-known/apple-app-site-association')).json();
  assert.deepEqual(association.applinks.details, [{ appIDs: ['TEAM.com.ordinaryrocket.watchworkoutpro'], components: [{ '/': '/w/*/workout.json', exclude: true }, { '/': '/w/*' }] }]);
});
test('invalid links and prescriptions cannot read or create shares', async t => {
  const f = await fixture(t);
  for (const suffix of ['bad', 'A'.repeat(43)]) {
    assert.equal((await fetch(f.base + '/w/' + suffix)).status, 404);
    assert.equal((await fetch(f.base + '/w/' + suffix + '/workout.json')).status, 404);
  }
  assert.equal((await f.publish({ ...workout, blocks: [] })).status, 400);
  assert.equal((await f.publish({ ...workout, connector: { token: 'private' } })).status, 400);
  assert.equal((await f.publish({ ...workout, notes: 'x'.repeat(65000) })).status, 413);
  assert.equal(f.store.db.prepare('SELECT count(*) AS n FROM shares').get().n, 0);
});

test('unpublished app offers honest release status and a downloadable workout', async t => {
  const f = await fixture(t);
  const shared = await (await f.publish(workout)).json();
  const path = new URL(shared.url).pathname;
  const html = await (await fetch(f.base + path)).text();
  assert.match(html, /App download coming soon/);
  assert.match(html, /https:\/\/pulshealth.com/);
  assert.match(html, /Download workout file/);
  assert.ok(!html.includes('Download on the App Store'));
  const file = await fetch(f.base + path + '/download/workout.json');
  assert.equal(file.headers.get('content-disposition'), 'attachment; filename="workout.json"');
  assert.deepEqual(await file.json(), await (await fetch(f.base + path + '/workout.json')).json());
  assert.equal((await fetch(f.base + '/w/bad/download/workout.json')).status, 404);
});
test('published app adds download button and Smart App Banner for this exact workout', async t => {
  const f = await fixture(t, undefined, 'https://apps.apple.com/us/app/watch-workout-pro/id1234567890');
  const shared = await (await f.publish(workout)).json();
  const html = await (await fetch(f.base + new URL(shared.url).pathname)).text();
  assert.match(html, /Download on the App Store/);
  assert.ok(html.includes(`app-id=1234567890, app-argument=${shared.url}`));
  assert.ok(html.includes('href="https://apps.apple.com/us/app/watch-workout-pro/id1234567890"'));
  assert.match(html, /After installing, return to this link/);
  assert.ok(!html.includes('App download coming soon'));
});
test('TestFlight offers beta download without a fake App Store banner', async t => {
  const f = await fixture(t, undefined, 'https://testflight.apple.com/join/abcdefgh');
  const shared = await (await f.publish(workout)).json();
  const html = await (await fetch(f.base + new URL(shared.url).pathname)).text();
  assert.match(html, /Get the beta on TestFlight/);
  assert.ok(!html.includes('apple-itunes-app'));
});
test('download destinations must be trusted Apple HTTPS links', () => {
  for (const appDownloadURL of ['javascript:alert(1)', 'https://apps.apple.com.evil.example/app/id123', 'http://apps.apple.com/app/id123', 'https://user@apps.apple.com/app/id123']) {
    const store = new Store();
    try { assert.throws(() => createApp({ store, appDownloadURL }), /APP_DOWNLOAD_URL/); } finally { store.close(); }
  }
});

test('TestFlight placeholder explains that an invitation is still required', async t => {
  const f = await fixture(t, undefined, 'https://testflight.apple.com/');
  const shared = await (await f.publish(workout)).json();
  const html = await (await fetch(f.base + new URL(shared.url).pathname)).text();
  assert.match(html, />Get TestFlight</);
  assert.match(html, /A Watch Workout Pro beta invitation is required/);
  assert.ok(!html.includes('Get the beta on TestFlight'));
  assert.ok(!html.includes('apple-itunes-app'));
});
