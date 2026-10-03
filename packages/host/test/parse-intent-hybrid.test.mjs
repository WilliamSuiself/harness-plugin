// Unit tests for parseIntentHybrid() (packages/host/lib/intent.mjs).
//
// Uses Node.js built-in test runner only. Jev is NEVER called over the
// network in these tests — we inject a fake `jevClient` via
// `options.jevClient` so the tests are fast, deterministic, and don't
// require a real API key.

import test from 'node:test';
import assert from 'node:assert/strict';

import { parseIntentHybrid } from '../lib/intent.mjs';

function fakeJevClient(answers) {
  return {
    async systemOne(_payload) {
      return { model: 'jev-fake', answers };
    },
  };
}

function erroringJevClient(message = 'network down') {
  return {
    async systemOne(_payload) {
      throw new Error(message);
    },
  };
}

// ─── Fast path: regex already resolved an intent → Jev is never consulted ───

test('hybrid: regex hit (phone save) short-circuits, source=regex, no jevClient needed', async () => {
  // Passing jevClient: null would normally force the fallback path, but
  // since regex resolves this one, Jev must never even be consulted.
  const r = await parseIntentHybrid('把手机号 138-1234-5678 存入 主手机号 profile', {
    jevClient: null,
  });
  assert.equal(r.source, 'regex');
  assert.equal(r.intent, 'upsert');
  assert.equal(r.label, '主手机号');
});

test('hybrid: regex hit ("状态") short-circuits to status, source=regex', async () => {
  const r = await parseIntentHybrid('状态', { jevClient: null });
  assert.equal(r.source, 'regex');
  assert.deepEqual(r, { intent: 'status', source: 'regex' });
});

// ─── No Jev configured → fail-soft to plain regex result ────────────────────

test('hybrid: regex miss + no jevClient → fallback-no-jev, needsLLM=true', async () => {
  const r = await parseIntentHybrid('今天天气真好', { jevClient: null });
  assert.equal(r.source, 'fallback-no-jev');
  assert.equal(r.intent, 'help');
  assert.equal(r.needsLLM, true);
});

// ─── Jev resolves an ambiguous message ───────────────────────────────────────

test('hybrid: regex miss + Jev confident upsert → source=jev, needsLLM=false', async () => {
  const jev = fakeJevClient({
    intent: { choice: 'upsert', confidence: 0.91 },
    kind: { choice: 'credential', confidence: 0.8 },
    label: { score: 4 },
    value: { score: 4 },
    needs_llm: { noul: 0.02 },
  });
  const r = await parseIntentHybrid('把我昨天那个 API key 存一下', { jevClient: jev });
  assert.equal(r.source, 'jev');
  assert.equal(r.intent, 'upsert');
  assert.equal(r.kind, 'credential');
  assert.equal(r.needsLLM, false);
  assert.ok(typeof r.latencyMs === 'number');
});

// ─── Regression: `noul` is a PROBABILITY (0..1), not a boolean ──────────────
// A low needs_llm probability (0.02 — "confidently no") must NOT be coerced
// truthy. This guards against the `!!a.needs_llm?.noul` bug: `!!0.02` is
// `true` in JS, which would wrongly force needsLLM=true on every call.

test('hybrid: needs_llm noul=0.02 (confident "no") must NOT be treated as needsLLM=true', async () => {
  const jev = fakeJevClient({
    intent: { choice: 'list', confidence: 0.95 },
    kind: { choice: 'none' },
    label: { score: 4 },
    value: { score: 4 },
    needs_llm: { noul: 0.02 },
  });
  const r = await parseIntentHybrid('那些之前存的都有啥', { jevClient: jev });
  assert.equal(r.needsLLM, false);
});

test('hybrid: needs_llm noul=0.9 (confident "yes") sets needsLLM=true', async () => {
  const jev = fakeJevClient({
    intent: { choice: 'upsert', confidence: 0.9 },
    kind: { choice: 'note' },
    label: { score: 4 },
    value: { score: 4 },
    needs_llm: { noul: 0.9 },
  });
  const r = await parseIntentHybrid('帮我把这几件事整理成一条笔记', { jevClient: jev });
  assert.equal(r.needsLLM, true);
});

// ─── Jev itself is uncertain → defer to LLM ──────────────────────────────────

test('hybrid: Jev intent=help → source=jev-lowconf, needsLLM=true', async () => {
  const jev = fakeJevClient({
    intent: { choice: 'help', confidence: 0.4 },
  });
  const r = await parseIntentHybrid('今天天气真好', { jevClient: jev });
  assert.equal(r.source, 'jev-lowconf');
  assert.equal(r.intent, 'help');
  assert.equal(r.needsLLM, true);
});

test('hybrid: Jev intent confidence below threshold → source=jev-lowconf', async () => {
  const jev = fakeJevClient({
    intent: { choice: 'upsert', confidence: 0.3 },
  });
  const r = await parseIntentHybrid('把那个东西存一下', { jevClient: jev, minConfidence: 0.5 });
  assert.equal(r.source, 'jev-lowconf');
  assert.equal(r.needsLLM, true);
});

test('hybrid: low label/value clarity scores force needsLLM=true even with confident intent', async () => {
  const jev = fakeJevClient({
    intent: { choice: 'upsert', confidence: 0.9 },
    kind: { choice: 'note' },
    label: { score: 1 },
    value: { score: 1 },
    needs_llm: { noul: 0.0 },
  });
  const r = await parseIntentHybrid('存一下那个东西', { jevClient: jev });
  assert.equal(r.needsLLM, true);
});

// ─── Jev call fails (network / timeout / HTTP error) → fail-soft ────────────

test('hybrid: Jev throws → fallback-jev-error, degrades to regex result + needsLLM=true', async () => {
  const jev = erroringJevClient('Jev HTTP 529: overloaded');
  const r = await parseIntentHybrid('今天天气真好', { jevClient: jev });
  assert.equal(r.source, 'fallback-jev-error');
  assert.equal(r.intent, 'help');
  assert.equal(r.needsLLM, true);
  assert.ok(String(r.error).includes('529'));
});
