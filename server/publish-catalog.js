// Trusted local publishing tool. The web service exposes only its generated output.
import { readFileSync, writeFileSync, mkdirSync, chmodSync, renameSync, mkdtempSync, rmSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { createHash, randomUUID } from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { normalizeWorkout } from './validation.js';
import { z } from 'zod';

const id = z.string().uuid().transform(value => value.toUpperCase());
const slot = z.object({ id, workoutID: id, week: z.number().int().min(1).max(52), weekday: z.number().int().min(1).max(7).optional() }).strict();
const pack = z.object({ id, kind: z.enum(['collection','program']), name: z.string().trim().min(1).max(80),
  author: z.string().trim().min(1).max(80), summary: z.string().max(1000), slots: z.array(slot).min(1).max(100) }).strict();
function unique(ids) {
  if (new Set(ids).size !== ids.length) throw new Error('Duplicate IDs in catalog.');
}
export function prepare(input) {
  const catalog = z.object({ schemaVersion: z.union([z.literal(1), z.literal(2)]), workouts: z.array(z.object({id}).passthrough()).max(1000), packs: z.array(pack).max(200) }).strict().parse(input);
  catalog.workouts = catalog.workouts.map(normalizeWorkout);
  unique(catalog.workouts.map(w => w.id));
  unique(catalog.packs.map(p => p.id));
  const ids = new Set(catalog.workouts.map(w => w.id));
  for (const item of catalog.packs) {
    unique(item.slots.map(s => s.id));
    for (const s of item.slots) {
      if (!ids.has(s.workoutID)) throw new Error('Missing workout in ' + item.name);
      if (item.kind === 'collection' && (s.week !== 1 || s.weekday)) throw new Error('Only programs can assign weeks or days.');
    }
  }
  return catalog;
}
const escape = value => String(value).replace(/[<>&"']/g,c=>({'<':'&lt;','>':'&gt;','&':'&amp;','"':'&quot;',"'":'&#39;'}[c]));
function page(p, catalog) {
  const rows = p.slots.map(s => {
    const w = catalog.workouts.find(w => w.id === s.workoutID);
    const day = ['Any day','Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'][s.weekday ?? 0];
    return '<li><strong>'+escape(w.name)+'</strong>'+ (p.kind === 'program' ? ' · Week '+s.week+' · '+day : '')+'<p>'+escape(w.notes ?? '')+'</p></li>';
  }).join('');
  return '<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>'+escape(p.name)+' · Watch Workout Pro</title><meta property="og:title" content="'+escape(p.name)+'"><meta property="og:description" content="'+escape(p.summary)+'"><style>body{max-width:42rem;margin:3rem auto;padding:1rem;font:17px/1.55 system-ui;color:#26223a}li{padding:.6rem}a{color:#52418b}</style><main><small>Watch Workout Pro · '+p.kind+'</small><h1>'+escape(p.name)+'</h1><p>By '+escape(p.author)+'</p><p>'+escape(p.summary)+'</p><a href="watchworkoutpro://catalog/'+p.id+'">Open in Watch Workout Pro</a><ol>'+rows+'</ol></main></html>';
}
function atomic(path, bytes) {
  const tmp = path+'.'+randomUUID()+'.tmp';
  writeFileSync(tmp,bytes); renameSync(tmp,path);
}
export function publish(input, output, bundle) {
  const catalog = prepare(input);
  const bytes = JSON.stringify(catalog);
  if (Buffer.byteLength(bytes)>4_000_000) throw new Error('Catalog exceeds 4 MB.');
  const revision = createHash('sha256').update(bytes).digest('hex');
  mkdirSync(output,{recursive:true});
  // Build a complete edition before switching the one mutable pointer.
  const tmp = mkdtempSync(join(output,'.edition-'));
  try {
    writeFileSync(join(tmp,'catalog.json'),bytes);
    for(const p of catalog.packs) writeFileSync(join(tmp,p.id+'.html'),page(p,catalog));
    chmodSync(tmp,0o755);
    try { renameSync(tmp,join(output,revision)); }
    catch(e) { if (!['ENOTEMPTY','EEXIST'].includes(e.code)) throw e; }
    if(bundle) atomic(bundle,bytes);
    atomic(join(output,'index.json'),JSON.stringify({revision}));
  } finally { rmSync(tmp,{recursive:true,force:true}); }
  return revision;
}
if(process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [source, output, bundle] = process.argv.slice(2);
  if(!source || !output) throw new Error('Usage: node server/publish-catalog.js EDITORIAL.json OUTPUT_DIR [BUNDLED.json]');
  console.log(publish(JSON.parse(readFileSync(source)),output,bundle));
}
