import test from 'node:test';
import assert from 'node:assert/strict';
import {normalizeWorkout} from '../validation.js';
import {shareSummary} from '../sharing.js';
const base = {name: 'Test workout', sport: 'running', unit: 'kilometers'};
test('all version 2 workout kinds normalize and summarize', () => {
  for (const workout of [
    {...base, kind:'singleGoal', goal:{goal:'energy', value:200}},
    {...base, kind:'pacer', pacerDistance:5, pacerTime:1500},
    {...base, kind:'swimBikeRun', activities:[{sport:'swimming'}, {sport:'cycling'}, {sport:'running'}]},
    {...base, blocks:[{steps:[{goal:'time',value:300,alert:{kind:'speedRange',value:300,upper:330,unit:'secondsPerKilometer',metric:'average'}}]}]}
  ]) {
    const result = normalizeWorkout(workout);
    assert.ok(result.id);
    assert.ok(shareSummary(result).length);
    if (workout.kind === 'singleGoal') assert.match(shareSummary(result), /200 kcal/);
    if (workout.kind === 'pacer') assert.match(shareSummary(result), /5 km in 25:00/);
    if (!workout.kind) assert.deepEqual(result.blocks[0].steps[0].alert, workout.blocks[0].steps[0].alert);
  }
});
test('invalid goals, alerts, and mixed workout types are rejected', () => {
  const bad = [
    {kind:'pacer',pacerDistance:5,pacerTime:0},
    {kind:'pacer',pacerDistance:5,pacerTime:1000,blocks:[{steps:[{goal:'time',value:60}]}]},
    {kind:'singleGoal',goal:{goal:'time',value:300,alert:{kind:'heartRateZone',zone:2}}},
    {kind:'swimBikeRun',activities:[{sport:'running'}]}
  ];
  for (const extra of bad) assert.throws(() => normalizeWorkout({...base,...extra}));
  for (const alert of [
    {kind:'heartRateRange',value:160,upper:140,unit:'countPerMinute'},
    {kind:'powerZone',zone:8},
    {kind:'cadenceThreshold',value:90,unit:'watts'},
    {kind:'heartRateZone',zone:2,metric:'average'},
    {kind:'speedThreshold',value:0,unit:'secondsPerMile'}
  ]) assert.throws(() => normalizeWorkout({...base,blocks:[{steps:[{goal:'time',value:300,alert}]}]}));
});
test('old custom workouts still work', () => {
  const result = normalizeWorkout({...base,blocks:[{steps:[{goal:'time',value:300,heartRateZone:2}]}]});
  assert.equal(result.kind,'custom'); assert.equal(result.blocks[0].steps[0].heartRateZone,2);
});

test('published version 2 examples pass schema and semantic validation', async () => {
  const {readFileSync} = await import('node:fs');
  const bundle = JSON.parse(readFileSync(new URL('../../examples/workout-types-v2.json', import.meta.url)));
  assert.equal(bundle.schemaVersion, 2);
  for (const workout of bundle.workouts) assert.equal(normalizeWorkout(workout).kind, workout.kind);
});

test('every alert variant survives normalization', () => {
  const alerts = [
    {kind:'heartRateZone',zone:2}, {kind:'powerZone',zone:3},
    {kind:'heartRateRange',value:140,upper:155,unit:'countPerMinute'},
    {kind:'cadenceThreshold',value:90,unit:'countPerMinute'},
    {kind:'cadenceRange',value:80,upper:90,unit:'countPerMinute'},
    {kind:'powerThreshold',value:200,unit:'watts',metric:'average'},
    {kind:'powerRange',value:200,upper:250,unit:'watts'},
    {kind:'speedThreshold',value:300,unit:'secondsPerKilometer'},
    {kind:'speedRange',value:5,upper:6,unit:'milesPerHour',metric:'average'}
  ];
  for (const alert of alerts) {
    const result = normalizeWorkout({...base,blocks:[{steps:[{goal:'time',value:300,alert}]}]});
    assert.deepEqual(result.blocks[0].steps[0].alert,alert);
  }
});
