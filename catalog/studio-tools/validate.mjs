import {readFileSync} from 'node:fs';import assert from 'node:assert/strict';import validate from '../studio/schema.js';import {normalize} from '../../server/workout-rules.js';import {normalizeWorkout} from '../../server/validation.js';
const edition=JSON.parse(readFileSync(new URL('../../App/catalog-seed.json',import.meta.url)));
for(const w of edition.workouts)assert.deepEqual(normalize(w,validate,JSON.stringify),normalizeWorkout(w));
for(const mut of [w=>w.name='',w=>w.blocks[0].repeats=0,w=>w.blocks[0].steps[0].alert={kind:'speedRange',value:8,upper:5,unit:'kilometersPerHour'},w=>w.blocks[0].steps[0].id='bad']){
const w=structuredClone(edition.workouts[0]);mut(w);assert.throws(()=>normalize(w,validate,JSON.stringify));assert.throws(()=>normalizeWorkout(w))}
console.log('Browser and server validators agree on all 36 examples and invalid goals, ranges, IDs and repeats.');
