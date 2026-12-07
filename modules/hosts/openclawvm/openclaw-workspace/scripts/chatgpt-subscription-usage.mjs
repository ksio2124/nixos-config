import { execFile } from 'node:child_process';
import { promisify } from 'node:util';

const run = promisify(execFile);
const { stdout } = await run('openclaw', ['status', '--usage', '--json'], {
  timeout: 45_000,
  maxBuffer: 2 * 1024 * 1024,
});
const start = stdout.indexOf('{');
if (start < 0) throw new Error('OpenClaw did not return usage JSON');
const provider = JSON.parse(stdout.slice(start)).usage?.providers?.find((item) => item.provider === 'openai');
if (!provider?.windows?.length) throw new Error('ChatGPT/Codex subscription quota is unavailable; check the OpenAI login');

const lines = [`ChatGPT/Codex subscription usage — ${provider.plan ?? 'unknown plan'}`];
for (const window of provider.windows) {
  if (typeof window.usedPercent !== 'number') continue;
  let line = `${window.label}: ${100 - window.usedPercent}% remaining`;
  if (window.resetAt) line += `; resets ${new Date(window.resetAt).toLocaleString('en-US', { timeZone: 'America/Los_Angeles' })} Pacific`;
  lines.push(line);
}
lines.push('Scope: OpenAI-reported Codex quota, not all ChatGPT website activity.');
console.log(lines.join('\n'));