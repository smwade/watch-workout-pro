import { readFileSync } from 'node:fs';
import { Resvg } from '@resvg/resvg-js';
const escape = value => String(value).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
export function activityColor(sport) {
  if (sport === 'swimming') return '#78B1FF';
  if (sport === 'running') return '#7CD293';
  if (['cycling', 'walking', 'hiking'].includes(sport)) return '#6ACFB9';
  if (['strength', 'functionalStrength', 'core'].includes(sport)) return '#BAA1F0';
  if (['hiit', 'boxing', 'kickboxing', 'jumpRope'].includes(sport)) return '#E9AB79';
  if (['yoga', 'pilates', 'flexibility', 'cooldown'].includes(sport)) return '#B0B5E4';
  return '#6CC7D8';
}
// Same schematic structure as the native WorkoutProfile, capped to keep previews legible.
export function profileBars(workout) {
  const bars = [];
  if (workout.warmup) bars.push([0.35, true]);
  for (const block of workout.blocks) {
    for (let repeat = 0; repeat < Math.min(block.repeats, 10); repeat++) {
      for (const step of block.steps.slice(0, 8)) bars.push([step.role === 'recovery' ? 0.28 : 0.95, step.role === 'recovery']);
    }
  }
  if (workout.cooldown) bars.push([0.35, true]);
  return bars.slice(0, 40);
}
export function profileSVG(workout, x = 0, y = 0, width = 1040, height = 140) {
  const bars = profileBars(workout), gap = 7;
  const barWidth = (width - gap * (bars.length - 1)) / Math.max(1, bars.length);
  return bars.map(([fraction, recovery], i) => `<rect x="${x + i * (barWidth + gap)}" y="${y + height * (1 - fraction)}" width="${barWidth}" height="${height * fraction}" rx="6" fill="${activityColor(workout.sport)}" opacity="${recovery ? 0.3 : 0.85}"/>`).join('');
}
const logo = readFileSync(new URL('../App/Assets.xcassets/ShareLogo.imageset/ShareLogo.png', import.meta.url)).toString('base64');
export function previewPNG(workout, summary) {
  const chars = Array.from(workout.name);
  const lines = [];
  while (chars.length && lines.length < 2) {
    let length = Math.min(chars.length, 32);
    if (chars.length > length) {
      const space = chars.slice(0, length).lastIndexOf(' ');
      if (space > 16) length = space;
    }
    lines.push(chars.splice(0, length).join('').trim());
    while (chars[0] === ' ') chars.shift();
  }
  if (chars.length) lines[1] = lines[1].slice(0, 30) + '…';
  const summaryY = lines.length === 1 ? 248 : 315;
  const profileY = summaryY + 42;
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="1200" height="630" viewBox="0 0 1200 630">
    <rect width="1200" height="630" fill="#14161B"/>
    <rect x="32" y="32" width="1136" height="566" rx="32" fill="#22252C"/>
    <g font-family="DejaVu Sans, sans-serif">
      <image x="80" y="68" width="44" height="44" href="data:image/png;base64,${logo}"/>
      <text x="140" y="100" font-size="26" fill="#B9A2FF">Watch Workout Pro</text>
      ${lines.map((line, i) => `<text x="80" y="${180 + i * 67}" font-size="56" font-weight="700" fill="#FFFFFF">${escape(line)}</text>`).join('')}
      <text x="80" y="${summaryY}" font-size="30" fill="${activityColor(workout.sport)}">${escape(summary)}</text>
      ${profileSVG(workout, 80, profileY, 1040, 500 - profileY)}
      <text x="1120" y="555" text-anchor="end" font-size="22" fill="#B6BBC6">pulshealth.com/watch-workout-pro</text>
    </g></svg>`;
  return new Resvg(svg, { font: { loadSystemFonts: true, defaultFontFamily: 'DejaVu Sans' } }).render().asPng();
}
