import fs from 'node:fs';
import path from 'node:path';

const statePath = '/home/vm/.openclaw/state/openrouter-free-tier.json';
const response = await fetch('https://openrouter.ai/api/v1/auth/key', {
  headers: { Authorization: `Bearer ${process.env.OPENROUTER_API_KEY ?? ''}` },
  signal: AbortSignal.timeout(15_000),
});
if (!response.ok) throw new Error(`OpenRouter usage endpoint returned HTTP ${response.status}`);
const quota = (await response.json())?.data?.free_model_daily_requests;
if (!quota || !Number.isFinite(quota.used) || !Number.isFinite(quota.limit) || !Number.isFinite(quota.remaining)) {
  throw new Error('OpenRouter response did not include free-tier quota');
}

let state = {};
try { state = JSON.parse(fs.readFileSync(statePath, 'utf8')); } catch (err) { if (err.code !== 'ENOENT') throw err; }
const today = new Date().toISOString().slice(0, 10);
if (state.date !== today) state = { date: today, milestone: 0 };
const milestone = Math.min(quota.limit, Math.floor(quota.used / 100) * 100);
const shouldAlert = quota.remaining === 0 || (milestone >= 400 && milestone > (state.milestone ?? 0));
fs.mkdirSync(path.dirname(statePath), { recursive: true, mode: 0o700 });
fs.writeFileSync(statePath, JSON.stringify({ date: today, milestone }, null, 2) + '\n', { mode: 0o600 });
if (shouldAlert) {
  const level = quota.remaining === 0 ? 'URGENT: ' : '';
  console.log(`${level}OpenRouter free tier: ${quota.used}/${quota.limit} used (${quota.remaining} remaining).`);
}