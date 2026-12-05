export function normalize(input, validate, explain) {
  const workout = structuredClone(input);
  workout.id ??= crypto.randomUUID();
  const bundle = { schemaVersion: 2, workouts: [workout] };
  if (!validate(bundle)) throw new Error(explain(validate.errors));
  workout.id = workout.id.toUpperCase();
  workout.unit ??= workout.sport === 'swimming' ? 'yards' : 'meters';
  workout.indoor ??= !['running', 'cycling', 'walking', 'hiking'].includes(workout.sport);
  workout.poolLength ??= 25;
  workout.kind ??= 'custom';
  workout.blocks ??= [];
  const kind = workout.kind, location = workout.location ?? (workout.indoor ? 'indoor' : 'outdoor');
  const swimmingLocation = workout.swimmingLocation ?? 'pool';
  const fail = message => { throw new Error(message); };
  const empty = fields => fields.every(key => workout[key] == null || (Array.isArray(workout[key]) && workout[key].length === 0));
  if (kind === 'custom' && (!workout.blocks.length || !empty(['goal', 'pacerDistance', 'pacerTime', 'activities']))) fail('Custom workouts need blocks and no fields from other workout types.');
  if (kind === 'singleGoal' && (!workout.goal || !empty(['blocks', 'warmup', 'cooldown', 'pacerDistance', 'pacerTime', 'activities']))) fail('Single-goal workouts need goal and no fields from other workout types.');
  if (kind === 'singleGoal' && (workout.goal.alert || workout.goal.heartRateZone != null)) fail('Single-goal workouts cannot have alerts. Use custom intervals.');
  if (kind === 'pacer' && (!(workout.pacerDistance > 0 && workout.pacerTime > 0) || !empty(['blocks', 'warmup', 'cooldown', 'goal', 'activities']))) fail('Pacer needs distance and time, without fields from other workout types.');
  if (kind === 'swimBikeRun' && (!(workout.activities?.length >= 2) || !empty(['blocks', 'warmup', 'cooldown', 'goal', 'pacerDistance', 'pacerTime']))) fail('Multisport needs at least two ordered activities, without fields from other workout types.');
  if (!workout.name.trim()) throw new Error('Workout name cannot be blank.');
  if (workout.sport === 'swimming' && kind === 'custom' && (location !== 'indoor' || swimmingLocation !== 'pool' || !['yards', 'meters'].includes(workout.unit))) throw new Error('Only pool swims in yards or meters are supported.');
  if (workout.sport === 'swimming' && kind === 'singleGoal' && swimmingLocation === 'pool' && !['yards', 'meters'].includes(workout.unit)) fail('Pool swims use meters or yards.');
  const ids = new Set(), blockIDs = new Set(); let expanded = 0;
  for (const block of workout.blocks) {
    block.id = (block.id ?? crypto.randomUUID()).toUpperCase(); block.repeats ??= 1;
    if (blockIDs.has(block.id)) throw new Error('Duplicate set ID.'); blockIDs.add(block.id);
    expanded += block.repeats * block.steps.length;
  }
  if (expanded > 1000) throw new Error('At most 1000 expanded steps are supported.');
  for (const step of [...workout.blocks.flatMap(b => b.steps), workout.warmup, workout.cooldown, workout.goal].filter(Boolean)) {
    if (step.alert && step.heartRateZone != null) throw new Error('Use alert or heartRateZone, not both.');
    if (step.alert) validateAlert(step.alert);
    step.id = (step.id ?? crypto.randomUUID()).toUpperCase();
    if (ids.has(step.id)) throw new Error('Duplicate step ID.'); ids.add(step.id);
    if (step.goal !== 'open' && !(step.value > 0)) throw new Error('Time and distance must be positive.');
    if (step.goal === 'distance' && kind === 'custom' && !['swimming', 'running', 'cycling', 'walking', 'hiking', 'rowing'].includes(workout.sport)) throw new Error('Use time or open goals for this activity.');
    if (step.goal === 'sendOff' && (workout.sport !== 'swimming' || location !== 'indoor' || swimmingLocation !== 'pool' || !(step.seconds > 0))) throw new Error('Send-offs require swimming and positive seconds.');
    if (workout.sport === 'swimming' && swimmingLocation === 'pool' && ['distance', 'sendOff'].includes(step.goal)) {
      const lengths = step.value / workout.poolLength;
      if (Math.abs(lengths - Math.round(lengths)) >= 0.00001) throw new Error('Swim distances must be whole pool lengths.');
    }
  }
  if (new TextEncoder().encode(JSON.stringify(workout)).length > 900000) throw new Error('Workout must be under 900 KB.');
  return workout;
}

export function validateAlert(alert) {
  const {kind, value, upper, zone, unit, metric = 'current'} = alert;
  const isZone = kind.endsWith('Zone'), range = kind.endsWith('Range');
  if (metric === 'average' && !['speedThreshold','speedRange','powerThreshold','powerRange'].includes(kind)) throw new Error('Average is supported only for speed and power threshold/range alerts.');
  if (isZone) {
    if (!Number.isInteger(zone) || zone < 1 || zone > (kind === 'heartRateZone' ? 5 : 7) || value != null || upper != null || unit != null) throw new Error('Zone alert requires only a valid zone.');
  } else {
    const units = kind.startsWith('speed') ? ['metersPerSecond','kilometersPerHour','milesPerHour','secondsPerKilometer','secondsPerMile'] : kind.startsWith('power') ? ['watts'] : ['countPerMinute'];
    if (zone != null || !(value > 0) || !units.includes(unit)) throw new Error('Alert requires a positive value and compatible unit.');
    if (range ? !(upper >= value) : upper != null) throw new Error('Range upper must be at least value; threshold alerts have no upper.');
  }
}
