import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { once } from 'node:events';
import express from 'express';
import { publish, prepare } from '../publish-catalog.js';
import { installCatalog } from '../catalog.js';

test('public editions are repeatable, a failed publish keeps the previous edition, withdrawal removes the page',async t=>{
  const draft=JSON.parse(readFileSync(new URL('../../catalog/editorial.json',import.meta.url)));
  const dir=mkdtempSync(join(tmpdir(),'catalog-'));
  process.env.CATALOG_DIR=dir;
  t.after(()=>{delete process.env.CATALOG_DIR;rmSync(dir,{recursive:true,force:true});});
  const version=publish(draft,dir);
  assert.equal(publish(draft,dir),version);
  const app=express();installCatalog(app);
  const server=app.listen(0,'127.0.0.1');await once(server,'listening');
  t.after(()=>new Promise(r=>server.close(r)));
  const get=path=>fetch('http://127.0.0.1:'+server.address().port+path);
  const pack=draft.packs[0];
  assert.match(await (await get('/c/'+pack.id)).text(),new RegExp(pack.name));
  const file=await get('/catalog/'+version+'/catalog.json');
  assert.match(file.headers.get('cache-control'),/immutable/);
  const bytes=Buffer.from(await file.arrayBuffer());
  assert.deepEqual(bytes,readFileSync(new URL('../../App/catalog-seed.json',import.meta.url)));
  const broken=structuredClone(draft);broken.workouts=[];
  assert.throws(()=>publish(broken,dir));
  assert.deepEqual(await (await get('/catalog/index.json')).json(),{revision:version});
  draft.packs.shift();publish(draft,dir);
  assert.equal((await get('/c/'+pack.id)).status,404);
});


test('version 2 collection exports and legacy packs preserve workout targets and slots', () => {
  const source = JSON.parse(readFileSync(new URL('../../examples/screenshot-collection/Watch-Workout-Showcase.json', import.meta.url)));
  for (const schemaVersion of [1, 2]) {
    const result = prepare({ ...source, schemaVersion });
    assert.equal(result.workouts.length, 14);
    assert.deepEqual(result.packs, source.packs);
    assert.deepEqual(result.workouts[0].blocks, source.workouts[0].blocks);
  }
});
