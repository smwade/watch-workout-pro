# Portable workouts, version 2

Give an assistant the [complete prompt](ai-workout-prompt.txt), replacing the bracketed preferences. Ask for one `.json` file, then open it in Watch Workout Pro to validate and review before saving. Scheduling remains explicit.

The [JSON Schema](workout-bundle.schema.json) describes the fields. App and server validation additionally enforce combinations, bounds, unique IDs, whole pool lengths, and range ordering. Only the device can validate actual WorkoutKit support. A valid JSON shape alone does not guarantee that Apple supports a prescription.

## Workouts, collections, and programs

The app's Import screen accepts all three from pasted JSON, a chosen file, or a JSON file opened with Watch Workout Pro. Review before saving. Collections stay in Library → Collections; programs stay in Library → Programs. Importing never starts a program or schedules its sessions.

Use `schemaVersion: 2` for new portable files. All three formats reuse the same workout objects. The [portable-file schema](workout-file.schema.json) covers all three envelopes; the existing workout-bundle schema remains the workout-only contract for the connector and App Intents.

| File | Envelope | Example |
|---|---|---|
| One or more workouts | `{"schemaVersion":2,"workouts":[...]}` | [workouts.json](../examples/import/workouts.json) |
| Named collection | `{"schemaVersion":2,"workouts":[...],"packs":[{"id":"UUID","kind":"collection","name":"My collection","slots":[...]}]}` | [collection.json](../examples/import/collection.json) |
| Multiweek program | `{"schemaVersion":2,"workouts":[...],"packs":[{"id":"UUID","kind":"program","name":"My program","slots":[...]}]}` | [program.json](../examples/import/program.json) |

A pack file contains exactly one pack. Each slot has a unique UUID `id`, a `workoutID` matching a workout in the file, and an optional `week` (1–52, default 1). Program slots may include `weekday` (Monday = 1 through Sunday = 7); omit it for an “Any day” session. Collections use week 1 with no weekday. Reuse a workout ID in multiple program slots to repeat a session; give each slot its own ID. Every included workout must be referenced by the pack. Optional `author` and `summary` default to empty strings. Never include enrollment dates, completed history, or iCloud membership.

Workout bundles are limited to 1 MB and 100 workouts. Pack files are limited to 4 MB, 1,000 unique workouts and 100 slots. Raw JSON and a single Markdown JSON block are accepted. Unknown fields and broken references are errors; a malformed pack never falls back to importing loose workouts. Version 1 workout bundles and version 1 catalog/pack exports remain supported. Multi-pack public catalogs must be split into individual packs before importing through this screen.

Collections save independent workout snapshots. Reimporting a pack with the same pack ID does not overwrite an existing local copy. Programs retain their week/day structure; use Start program separately when ready. WorkoutKit checks apply when using or sending an individual workout; saving a pack does not establish device support or Watch delivery.

The [Watch Workout Showcase collection](../examples/screenshot-collection/Watch-Workout-Showcase.json) provides 14 examples for media capture. It uses the same import path as other collections.

## Supported representations

| kind | Prescription | Apple type |
|---|---|---|
| `custom` (default) | Warmup, repeated work/recovery blocks, cooldown; one optional alert per step | CustomWorkout |
| `singleGoal` | One `goal`, without alerts | SingleGoalWorkout |
| `pacer` | `pacerDistance` in workout units and `pacerTime` in seconds | PacerWorkout |
| `swimBikeRun` | Ordered `activities` with swim/bike/run locations | SwimBikeRunWorkout |

Non-custom types have no blocks, warmup, or cooldown. Fields from incompatible types are rejected rather than ignored. Names for single-goal and pacer workouts remain local because those Apple types do not expose a display name. Multisport legs do not support goals or alerts in Apple's model.

Goals: time (seconds), distance (workout units), open/manual, energy (kcal), pool swim distance-with-time send-offs. Alerts: heart-rate zones and BPM ranges; cadence thresholds/ranges; power thresholds/ranges/zones; speed or pace thresholds/ranges. Speed/power thresholds and ranges support current or average measurement. Pace units are seconds/km or seconds/mile, with ascending numeric bounds; conversion reverses speed bounds correctly. Exactly one alert can be attached to a custom step.

`location` supports indoor/outdoor/unknown and takes precedence over legacy `indoor`. `swimmingLocation` supports pool/openWater/unknown for single-goal swimming and multisport legs. Custom swimming remains indoor pool swimming. Pool length validates the prescription locally; Apple Workout controls its own pool setting.

This covers the four workout representations and alert/goal types exposed by the checked SDK. It does not promise every combination on every OS/activity, or add HealthKit activities outside the app's documented activity catalog. Reps and lifted weight remain descriptive cues with manual advancement, not executable goals.

## Compatibility and validation

Version 1 bundles and `heartRateZone` continue to import. Missing `kind` means custom. New exports use schemaVersion 2; old app releases will need updating to read them. Do not send both `alert` and `heartRateZone` on a step. Unknown fields are rejected at every level.

Import review checks JSON syntax and types, required fields, prescription rules, then WorkoutKit capabilities. Errors identify the field path or workout when possible. No workout is saved until the complete bundle passes review and the user saves it. The import screen offers Paste and file upload without a source editor. Pasting or uploading a replacement creates a new preview.

When Apple Intelligence is available, **Explain with Apple Intelligence** sends the diagnostic and up to 6,000 characters of the local reply to the on-device model. It suggests an explanation/edit only; it cannot approve or change the import. Correct the JSON in the source app, then paste or upload it again. Deterministic validation works without Apple Intelligence. Model explanations can be mistaken, particularly when the excerpt is truncated.

See [version 2 examples](../examples/workout-types-v2.json) for all four workout types. Actual scheduling and watch visibility require physical-device verification.
