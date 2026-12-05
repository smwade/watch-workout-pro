import { normalize } from './workout-rules.js';
export { validateAlert } from './workout-rules.js';
import { readFileSync } from 'node:fs';
import Ajv from 'ajv/dist/2020.js';
import formats from 'ajv-formats';
const schema = JSON.parse(readFileSync(new URL('../docs/workout-bundle.schema.json', import.meta.url)));
const ajv = new Ajv({ allErrors: true }); formats(ajv);
const validate = ajv.compile(schema);
export const normalizeWorkout = input => normalize(input, validate, errors => ajv.errorsText(errors));
export function validateDate(date) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || new Date(`${date}T12:00:00Z`).toISOString().slice(0, 10) !== date) throw new Error('Use a valid local calendar date YYYY-MM-DD.');
  // The phone performs the authoritative local-calendar past-date check.
  return date;
}
