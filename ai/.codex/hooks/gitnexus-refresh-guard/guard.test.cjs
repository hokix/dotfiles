'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync, spawnSync } = require('node:child_process');
const { test } = require('node:test');
const { check } = require('./guard.cjs');

function fixture(t) {
  const dir = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'gitnexus-guard-test-')));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const root = path.join(dir, 'repo');
  fs.mkdirSync(root);
  const git = (...args) => execFileSync('git', ['-C', root,
    '-c', 'core.hooksPath=/dev/null', '-c', 'commit.gpgsign=false',
    '-c', 'user.name=Guard Test', '-c', 'user.email=guard@example.invalid', ...args],
    { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).trim();
  git('init', '-q');
  git('commit', '-q', '--allow-empty', '-m', 'fixture');
  const head = git('rev-parse', 'HEAD');
  const input = { hook_event_name: 'Stop', cwd: root };
  const write = (meta, name = 'gitnexus.json', target = root) => {
    fs.mkdirSync(path.join(target, '.gitnexus'), { recursive: true });
    fs.writeFileSync(path.join(target, '.gitnexus', name), JSON.stringify(meta));
  };
  return { dir, root, head, input, git, write, run: event => check(event || input, [dir]) };
}

test('an unindexed repository does not acquire an indexing requirement', t => {
  const f = fixture(t);
  assert.deepEqual(f.run(), {});
});

test('current format and legacy metadata release the stop check', t => {
  const f = fixture(t);
  f.write({ repoPath: f.root, lastCommit: f.head }, 'meta.json');
  assert.deepEqual(f.run(), {});
  f.write({ repoPath: f.root, lastCommit: f.head });
  assert.deepEqual(f.run(), {});
});

test('a new commit forces an elevated refresh; verified refresh clears it', t => {
  const f = fixture(t);
  f.write({ repoPath: f.root, lastCommit: f.head });
  f.git('commit', '-q', '--allow-empty', '-m', 'change');
  const blocked = f.run();
  assert.equal(blocked.decision, 'block');
  assert.match(blocked.reason, /sandbox_permissions="require_escalated"/);
  assert.match(blocked.reason, /analyze --index-only/);
  f.write({ repoPath: f.root, lastCommit: f.git('rev-parse', 'HEAD') });
  assert.deepEqual(f.run(), {});
});

test('same commit in another checkout is not accepted as this index', t => {
  const f = fixture(t);
  f.write({ repoPath: '/wrong/checkout', lastCommit: f.head });
  assert.equal(f.run().decision, 'block');
});

test('malformed current metadata cannot fall back to an old success', t => {
  const f = fixture(t);
  f.write({ repoPath: f.root, lastCommit: f.head }, 'meta.json');
  fs.writeFileSync(path.join(f.root, '.gitnexus', 'gitnexus.json'), '{');
  assert.equal(f.run().decision, 'block');
});

test('linked worktree cannot reuse the main checkout index', t => {
  const f = fixture(t);
  f.write({ repoPath: f.root, lastCommit: f.head });
  const linked = path.join(f.dir, 'linked');
  f.git('worktree', 'add', '-q', '--detach', linked);
  const input = { ...f.input, cwd: linked };
  assert.equal(f.run(input).decision, 'block');
  f.write({ repoPath: linked, lastCommit: f.head }, 'meta.json', linked);
  assert.deepEqual(f.run(input), {});
});

test('out-of-scope paths and non-stop events do nothing', t => {
  const f = fixture(t);
  f.write({ repoPath: f.root, lastCommit: 'stale' });
  assert.deepEqual(check(f.input), {});
  assert.deepEqual(f.run({ ...f.input, hook_event_name: 'PostToolUse' }), {});
});

test('persistent failure is visible and does not cause endless continuation', t => {
  const f = fixture(t);
  f.write({ repoPath: f.root, lastCommit: 'stale' });
  const result = f.run({ ...f.input, stop_hook_active: true });
  assert.equal(result.decision, undefined);
  assert.match(result.systemMessage, /not a successful refresh/);
});

test('installed command contract is valid JSON without dependencies', () => {
  const result = spawnSync(process.execPath, [path.join(__dirname, 'guard.cjs')], {
    input: JSON.stringify({ hook_event_name: 'Stop', cwd: os.tmpdir() }), encoding: 'utf8',
  });
  assert.equal(result.status, 0, result.stderr);
  assert.deepEqual(JSON.parse(result.stdout), {});
});
