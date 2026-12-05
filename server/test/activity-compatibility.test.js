import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { normalizeWorkout } from '../validation.js';
const schema = JSON.parse(readFileSync(new URL('../../docs/workout-bundle.schema.json', import.meta.url)));

test('all declared activities accept timed intervals with consistent indoor defaults', () => {
  for (const sport of schema.$defs.workout.properties.sport.enum) {
    const workout = normalizeWorkout({ name: 'Intervals', sport, blocks: [{ steps: [{ goal: 'time', value: 30 }, { goal: 'open', name: 'Advance when ready' }] }] });
    assert.equal(workout.indoor, !['running', 'cycling', 'walking', 'hiking'].includes(sport), sport);
  }
});
test('strength distance and non-swim send-off prescriptions are rejected', () => {
  for (const goal of ['distance', 'sendOff']) {
    assert.throws(() => normalizeWorkout({ name: 'Strength', sport: 'strength', blocks: [{ steps: [{ goal, value: 30, seconds: 60 }] }] }));
  }
});
