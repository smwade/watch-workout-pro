import { previewPNG, profileSVG, activityColor } from './share-preview.js';
import { randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { rateLimit } from 'express-rate-limit';
import { hash, secret } from './store.js';
import { normalizeWorkout } from './validation.js';
const escape = value => String(value).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const clock = value => { const seconds = Math.round(value); return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`; };
const canonical = value => Array.isArray(value) ? value.map(canonical) : value && typeof value === 'object' ? Object.fromEntries(Object.keys(value).sort().map(key => [key, canonical(value[key])])) : value;
const units = { meters: 'm', yards: 'yd', kilometers: 'km', miles: 'mi' };
function goal(step, unit) {
  const distance = `${step.value} ${units[unit]}`;
  return step.goal === 'open' ? 'Open · advance manually' : step.goal === 'energy' ? `${step.value} kcal` : step.goal === 'time' ? clock(step.value) : step.goal === 'sendOff' ? `${distance} on ${clock(step.seconds)}` : distance;
}
export function shareSummary(workout) {
  if (workout.kind === 'singleGoal') return `${workout.sport} · ${goal(workout.goal, workout.unit)}`;
  if (workout.kind === 'pacer') return `${workout.sport} · ${workout.pacerDistance} ${units[workout.unit]} in ${clock(workout.pacerTime)}`;
  if (workout.kind === 'swimBikeRun') return workout.activities.map(leg => `${leg.sport} (${leg.sport === 'swimming' ? leg.swimmingLocation ?? 'openWater' : leg.location ?? 'outdoor'})`).join(' → ');
  let distance = 0, seconds = 0, energy = 0, open = false;
  function add(step, repeats = 1) {
    if (!step) return;
    if (['distance', 'sendOff'].includes(step.goal)) distance += step.value * repeats;
    if (step.goal === 'energy') energy += step.value * repeats;
    if (step.goal === 'time') seconds += step.value * repeats;
    if (step.goal === 'sendOff') seconds += step.seconds * repeats;
    if (step.goal === 'open') open = true;
  }
  add(workout.warmup); add(workout.cooldown);
  for (const block of workout.blocks) for (const step of block.steps) add(step, block.repeats);
  return [workout.sport.replace(/([A-Z])/g, ' $1'), distance ? `${distance.toLocaleString('en-US', { maximumFractionDigits: 2 })} ${units[workout.unit]}` : seconds ? `${clock(seconds)}${open ? ' + open steps' : ''}` : energy ? `${energy} kcal${open ? ' + open steps' : ''}` : 'Open workout'].join(' · ');
}
export function installSharing(app, { store, base, legacyBase, appID, appDownloadURL }) {
  let downloadURL;
  if (appDownloadURL) {
    downloadURL = new URL(appDownloadURL);
    if (downloadURL.protocol !== 'https:' || !['apps.apple.com', 'testflight.apple.com'].includes(downloadURL.hostname) || downloadURL.username || downloadURL.password || downloadURL.port) {
      throw new Error('APP_DOWNLOAD_URL must be an HTTPS App Store or TestFlight URL.');
    }
  }
  const testFlightPlaceholder = downloadURL?.hostname === 'testflight.apple.com' && !downloadURL.pathname.startsWith('/join/');
  const storeID = downloadURL?.hostname === 'apps.apple.com' ? /\/id(\d+)(?:\/|$)/.exec(downloadURL.pathname)?.[1] : undefined;
  store.db.exec('CREATE TABLE IF NOT EXISTS shares (token TEXT PRIMARY KEY, digest TEXT UNIQUE NOT NULL, data TEXT NOT NULL)');
  app.post('/shares', rateLimit({ windowMs: 3600000, limit: 20, standardHeaders: 'draft-7', legacyHeaders: false }), (req, res) => {
    if (Buffer.byteLength(JSON.stringify(req.body)) > 64000) return res.status(413).json({ error: 'Shared workouts must be under 64 KB.' });
    const workout = normalizeWorkout(req.body);
    workout.favorite = false;
    const digest = hash(JSON.stringify(canonical(workout)));
    let row = store.db.prepare('SELECT token,data FROM shares WHERE digest=?').get(digest);
    if (!row) {
      workout.id = randomUUID().toUpperCase();
      row = { token: secret(), data: JSON.stringify(workout) };
      store.db.prepare('INSERT INTO shares VALUES (?,?,?)').run(row.token, digest, row.data);
    }
    // Older installed apps only trust their original hostname. New builds publish to SHARE_URL.
    const responseBase = req.hostname === "wwp.pulshealth.com" ? "https://wwp.pulshealth.com" : legacyBase && req.hostname === new URL(legacyBase).hostname ? legacyBase : base;
    res.status(201).json({ url: `${responseBase}/w/${row.token}` });
  });
  const shared = token => /^[A-Za-z0-9_-]{43}$/.test(token) ? store.db.prepare('SELECT data FROM shares WHERE token=?').get(token) : undefined;
  app.get('/w/:token/workout.json', (req, res) => {
    const row = shared(req.params.token);
    if (!row) return res.status(404).json({ error: 'This workout link is unavailable.' });
    res.json({ schemaVersion: 2, workouts: [JSON.parse(row.data)] });
  });
  app.get('/w/:token/download/workout.json', (req, res) => {
    const row = shared(req.params.token);
    if (!row) return res.status(404).json({ error: 'This workout link is unavailable.' });
    res.set('Content-Disposition', 'attachment; filename="workout.json"');
    res.json({ schemaVersion: 2, workouts: [JSON.parse(row.data)] });
  });
  app.get('/w/:token/preview-v2.png', (req, res) => {
    const row = shared(req.params.token);
    if (!row) return res.sendStatus(404);
    const workout = JSON.parse(row.data);
    res.set('Cache-Control', 'public, max-age=86400').type('png').send(Buffer.from(previewPNG(workout, shareSummary(workout))));
  });
  app.get('/share-logo.png', (_req, res) => {
    res.type('png').send(readFileSync(new URL('../App/Assets.xcassets/ShareLogo.imageset/ShareLogo.png', import.meta.url)));
  });
  app.get('/share-icon.png', (_req, res) => {
    res.type('png').send(readFileSync(new URL('../App/Assets.xcassets/AppIcon.appiconset/AppIcon.png', import.meta.url)));
  });
  app.get('/w/:token', (req, res) => {
    const row = shared(req.params.token);
    if (!row) return res.status(404).type('html').send('<h1>Workout unavailable</h1><p>Ask your friend for a new workout link.</p>');
    const workout = JSON.parse(row.data), url = `${req.hostname === "wwp.pulshealth.com" ? "https://wwp.pulshealth.com" : base}/w/${req.params.token}`, summary = shareSummary(workout);
    const banner = storeID ? `<meta name="apple-itunes-app" content="app-id=${storeID}, app-argument=${escape(url)}">` : '';
    const install = downloadURL
      ? `<a class="button secondary" href="${escape(downloadURL.href)}">${testFlightPlaceholder ? 'Get TestFlight' : downloadURL.hostname === 'testflight.apple.com' ? 'Get the beta on TestFlight' : 'Download on the App Store'}</a><p class="hint">${testFlightPlaceholder ? 'A Watch Workout Pro beta invitation is required. ' : ''}After installing, return to this link and tap Open in Watch Workout Pro to save this session.</p>`
      : '<p class="hint">App download coming soon. Watch Workout Pro is a side project from <a href="https://pulshealth.com">PulsHealth</a>.</p>';
    const stepRow = step => `<li><div><strong>${escape(step.name || (step.role === 'recovery' ? 'Recovery' : 'Work'))}</strong>${step.alert ? `<small>${escape(alertSummary(step.alert))}</small>` : ''}${step.heartRateZone ? `<small>Heart rate zone ${step.heartRateZone}</small>` : ''}</div><span>${escape(goal(step, workout.unit))}</span></li>`;
    const section = (title, steps) => `<section><h2>${escape(title)}</h2><ul>${steps.map(stepRow).join('')}</ul></section>`;
    res.type('html').send(`<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${escape(workout.name)} · Watch Workout Pro</title><meta property="og:title" content="${escape(workout.name)}"><meta property="og:description" content="${escape(summary)} · View the steps and save your own copy in Watch Workout Pro."><meta property="og:type" content="website"><meta property="og:url" content="${escape(url)}"><meta property="og:image" content="${escape(url)}/preview-v2.png"><meta property="og:image:width" content="1200"><meta property="og:image:height" content="630"><meta property="og:image:type" content="image/png"><meta property="og:image:alt" content="${escape(workout.name)} workout interval profile"><meta name="twitter:card" content="summary_large_image"><meta name="description" content="${escape(summary)}">${banner}<style>.brand{display:flex;align-items:center;gap:10px}.brand img{border-radius:7px}body{font:17px system-ui;color:#182a3c;background:#f4f6f8;margin:0;line-height:1.5}main{max-width:620px;margin:0 auto;padding:32px 20px 60px}.brand{font-size:14px;color:#52677c}header,section{background:white;border-radius:22px;padding:24px;margin-top:18px}h1{font-size:36px;line-height:1.15;margin:14px 0;overflow-wrap:anywhere}h2{font-size:17px;margin:0 0 12px}.metric{font-size:20px;color:#52677c}.button{display:block;background:#125bc7;color:white;text-align:center;text-decoration:none;padding:16px;border-radius:14px;font-weight:600;margin-top:24px}.button.secondary{background:white;color:#125bc7;border:1px solid #cad7e8;margin-top:12px}.file-download{display:inline-block;margin-top:8px;color:#125bc7}ul{list-style:none;padding:0;margin:0}li{display:flex;justify-content:space-between;gap:16px;padding:14px 0;border-bottom:1px solid #edf0f3}li:last-child{border:0}li div{min-width:0;overflow-wrap:anywhere}li span{text-align:right}small{display:block;color:#52677c}.notes{white-space:pre-wrap;overflow-wrap:anywhere}.hint{font-size:14px;color:#52677c}@media(max-width:380px){li{flex-direction:column;gap:4px}li span{text-align:left}}body{background:#14161b;color:#f5f6fa}.brand{color:#b9a2ff}header,section{background:#22252c}header{border-top:4px solid ${activityColor(workout.sport)}}.metric{color:${activityColor(workout.sport)}}h1{font-size:clamp(30px,7vw,44px)}.profile{display:block;width:100%;height:auto;margin:28px 0}.button{background:#b9a2ff;color:#17121f}.button.secondary{background:#30343e;color:#d6c8ff;border-color:#444957}.file-download,a{color:#c8b6ff}.hint,small{color:#b6bbc6}li{border-color:#343842}@media(prefers-color-scheme:light){body{background:#f3f5f8;color:#182a3c}header,section{background:#fff}.brand,.file-download,a{color:#0068e8}.hint,small{color:#52677c}.metric{color:#267268}.button{background:#0068e8;color:white}.button.secondary{background:#e9edf3;color:#0068e8;border-color:#cad7e8}li{border-color:#e4e8ef}}a:focus-visible{outline:3px solid #78b1ff;outline-offset:4px}</style></head><body><main><p class="brand"><img src="/share-logo.png" width="28" height="28" alt="">Watch Workout Pro · Shared workout</p><header><h1>${escape(workout.name)}</h1><p class="metric">${escape(summary)}</p><svg class="profile" viewBox="0 0 1040 140" role="img" aria-label="Workout structure: work and recovery intervals">${profileSVG(workout)}</svg>${workout.sport === 'swimming' && (workout.swimmingLocation ?? 'pool') === 'pool' && workout.kind !== 'swimBikeRun' ? `<p>${escape(workout.poolLength)} ${escape(units[workout.unit])} pool</p>` : ''}<a class="button" href="watchworkoutpro://share/${req.params.token}">Open in Watch Workout Pro</a><p class="hint">Have the app? Open this session and tap Save to my workouts to make it yours.</p>${install}<a class="file-download" href="${escape(url)}/download/workout.json" download="workout.json">Download workout file</a><p class="hint">Read the steps below, or keep the file and open it in Watch Workout Pro later.</p></header>${workout.goal ? section('Goal', [workout.goal]) : ''}${['pacer','swimBikeRun'].includes(workout.kind) ? `<section><h2>${workout.kind === 'pacer' ? 'Finish target' : 'Activities in order'}</h2><p>${escape(summary)}</p></section>` : ''}${workout.warmup ? section('Warmup', [workout.warmup]) : ''}${workout.blocks.map((block, index) => section(`Set ${index + 1}${block.repeats > 1 ? ` · ${block.repeats} repeats` : ''}`, block.steps)).join('')}${workout.cooldown ? section('Cooldown', [workout.cooldown]) : ''}${workout.notes ? `<section><h2>About this workout</h2><p class="notes">${escape(workout.notes)}</p></section>` : ''}<p class="hint">Saving creates your own copy. Nothing is scheduled or sent to your watch until you choose to use it.</p></main></body></html>`);
  });
}

function alertSummary(alert) {
  const name = alert.kind.replace(/([A-Z])/g, ' $1');
  return alert.zone != null ? `${name} ${alert.zone}` : `${name}: ${alert.value}${alert.upper != null ? `–${alert.upper}` : ''} ${alert.unit} (${alert.metric ?? 'current'})`;
}
