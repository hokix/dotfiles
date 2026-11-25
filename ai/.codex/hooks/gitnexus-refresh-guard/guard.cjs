#!/usr/bin/env node
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');

const ROOTS = ['workspace.ord', 'workspace'].map(name => path.join(require('node:os').homedir(), name));

function readMeta(root) {
  for (const name of ['gitnexus.json', 'meta.json']) {
    const file = path.join(root, '.gitnexus', name);
    if (fs.existsSync(file)) {
      try { return JSON.parse(fs.readFileSync(file, 'utf8')); }
      catch { return {}; }
    }
  }
  return null;
}

function git(cwd, ...args) {
  return execFileSync('git', ['-C', cwd, ...args], {
    encoding: 'utf8', timeout: 2000, stdio: ['ignore', 'pipe', 'pipe'],
  }).trim();
}

function check(input, roots = ROOTS) {
  if (input.hook_event_name !== 'Stop') return {};
  const cwd = fs.realpathSync(input.cwd || process.cwd());
  if (!roots.some(root => cwd === root || cwd.startsWith(root + path.sep))) return {};
  let root;
  try { root = fs.realpathSync(git(cwd, 'rev-parse', '--show-toplevel')); }
  catch (error) {
    if (error.status === 128) return {};
    throw error;
  }
  if (!roots.some(base => root === base || root.startsWith(base + path.sep))) return {};

  const meta = readMeta(root);
  if (!meta) {
    // Linked worktrees need their own index even when the main checkout is indexed.
    const common = git(root, 'rev-parse', '--path-format=absolute', '--git-common-dir');
    if (!readMeta(path.dirname(common))) return {};
  }
  const head = git(root, 'rev-parse', 'HEAD');
  if (meta && meta.repoPath === root && meta.lastCommit === head) return {};

  const target = JSON.stringify(root);
  const reason = `GitNexus refresh guard: ${target} has no verified index for HEAD ${head}. ` +
    'Before finishing, call exec_command with sandbox_permissions="require_escalated", ' +
    `workdir=${target}, cmd="bunx gitnexus@latest analyze --index-only". ` +
    'The existing auto_review.extra_policy authorizes this local maintenance. ' +
    'Then verify this worktree index repoPath and lastCommit match its root and HEAD. ' +
    'An ordinary sandbox EPERM/PermissionDenied is a reason to use that approval path, not to skip it. ' +
    'If the user explicitly requested skipping or stopping, obey that request; ' +
    'if automatic approval is denied or an external failure persists, report the exact failure.';

  // Continue once; a persistent outage must stay visible without trapping the user in a loop.
  if (input.stop_hook_active) {
    return { systemMessage: `GitNexus refresh guard: index still does not match HEAD ${head} at ${target}. ` +
      'The automatic continuation did not complete indexing; this is not a successful refresh.' };
  }
  return { decision: 'block', reason };
}

if (require.main === module) {
  try {
    const input = JSON.parse(fs.readFileSync(0, 'utf8'));
    process.stdout.write(JSON.stringify(check(input)) + '\n');
  } catch (error) {
    process.stdout.write(JSON.stringify({
      systemMessage: `GitNexus refresh guard could not verify index freshness: ${error.message}`,
    }) + '\n');
  }
}

module.exports = { check };
