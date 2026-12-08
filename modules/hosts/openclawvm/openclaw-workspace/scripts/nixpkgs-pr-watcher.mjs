import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import fs from 'node:fs';

const run = promisify(execFile);
const PR = '583326';
const REPO = 'NixOS/nixpkgs';
const STATE_PATH = '/home/vm/.openclaw/state/nixpkgs-pr-583326.json';

const { stdout } = await run(
  'gh',
  [
    'pr', 'view', PR,
    '--repo', REPO,
    '--json', 'number,title,state,mergedAt,mergeStateStatus,reviewDecision,isDraft,autoMergeRequest,comments,reviewRequests,latestReviews,updatedAt,url',
  ],
  { timeout: 30_000, maxBuffer: 4 * 1024 * 1024 }
);
const pr = JSON.parse(stdout);

const approvers = (pr.latestReviews ?? [])
  .filter((r) => r.state === 'APPROVE')
  .map((r) => r.author?.login)
  .filter(Boolean);
const changesRequested = (pr.latestReviews ?? [])
  .filter((r) => r.state === 'CHANGES_REQUESTED')
  .map((r) => r.author?.login)
  .filter(Boolean);

const commentCount = Array.isArray(pr.comments) ? pr.comments.length : 0;
const reviewRequestCount = Array.isArray(pr.reviewRequests) ? pr.reviewRequests.length : 0;
const approved = pr.reviewDecision === 'APPROVED' || approvers.length > 0;

const snapshot = {
  updatedAt: pr.updatedAt,
  state: pr.state,
  mergeStateStatus: pr.mergeStateStatus,
  reviewDecision: pr.reviewDecision,
  approved,
  approvers,
  changesRequested,
  autoMerge: Boolean(pr.autoMergeRequest),
  commentCount,
  reviewRequestCount,
};

let prev = null;
try {
  prev = JSON.parse(fs.readFileSync(STATE_PATH, 'utf8'));
} catch {}

fs.mkdirSync('/home/vm/.openclaw/state', { recursive: true, mode: 0o700 });
fs.writeFileSync(STATE_PATH, JSON.stringify(snapshot, null, 2) + '\n', { mode: 0o600 });

const lines = [];
const state = pr.state;
if (state === 'MERGED') {
  lines.push(`✅ nixpkgs PR #${pr.number} MERGED: "${pr.title}"`);
} else if (state === 'CLOSED') {
  lines.push(`⛔ nixpkgs PR #${pr.number} CLOSED without merge: "${pr.title}"`);
} else {
  if (approved && !(prev?.approved)) {
    lines.push(`👍 nixpkgs PR #${pr.number} APPROVED for merge: "${pr.title}";`);
  }
  const prevCommentCount = prev?.commentCount ?? null;
  if (commentCount > 0 && (prevCommentCount === null || commentCount > prevCommentCount)) {
    const delta = prevCommentCount === null ? commentCount : commentCount - prevCommentCount;
    lines.push(`💬 nixpkgs PR #${pr.number}: ${delta} new comment(s) (total ${commentCount}).`);
  }
  if (approved && prev?.reviewDecision !== pr.reviewDecision && !(prev?.approved)) {
    // already covered by approved check
  }
  if (pr.reviewDecision === 'CHANGES_REQUESTED' && prev?.reviewDecision !== 'CHANGES_REQUESTED') {
    lines.push(`⚠️ nixpkgs PR #${pr.number}: changes requested.`);
  }
  if (prev?.approved && !approved && prev.approvers) {
    lines.push(`✖ nixpkgs PR #${pr.number}: approval removed (was ${prev.approvers.join(', ')}).`);
  }
}

const message = lines.join('\n').trim();
if (message) console.log(message);