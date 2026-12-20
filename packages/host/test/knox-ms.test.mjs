// Pure ESM unit tests for packages/host/lib/knox-ms.mjs
// Uses a fake fetch + in-memory config store — no real network/disk I/O,
// and NEVER a real API key (see scripts/test-knox-ms-live.mjs for that).

import test from 'node:test';
import assert from 'node:assert/strict';

import { createKnoxMsClient } from '../lib/knox-ms.mjs';

function makeConfigStore(initial = {}) {
  let config = {
    baseUrl: 'https://api.knox.chat',
    apiKey: null,
    enabled: false,
    projectId: 'memorypets-notes',
    ...initial,
  };
  return {
    async loadConfig() { return { ...config }; },
    async saveConfig(next) { config = { ...next }; },
    getRaw() { return config; },
  };
}

function makeFakeFetch(handler) {
  return async (url, opts) => {
    const body = opts?.body ? JSON.parse(opts.body) : undefined;
    const method = opts?.method || 'GET';
    const auth = opts?.headers?.Authorization;
    const result = await handler({ url, method, body, auth });
    return {
      status: result.status,
      json: async () => result.data,
    };
  };
}

test('createKnoxMsClient: throws without a fetch implementation', () => {
  assert.throws(() => createKnoxMsClient({ fetchImpl: null }));
});

test('getStatus: never leaks the apiKey, reports configured correctly', async () => {
  const store = makeConfigStore({ apiKey: 'sk-secret', enabled: true });
  const client = createKnoxMsClient({ fetchImpl: makeFakeFetch(() => ({ status: 200, data: {} })), ...store });
  const status = await client.getStatus();
  assert.equal(status.configured, true);
  assert.equal(status.enabled, true);
  assert.equal('apiKey' in status, false);
});

test('configure: rejects empty apiKey without calling fetch', async () => {
  let called = false;
  const client = createKnoxMsClient({
    fetchImpl: makeFakeFetch(() => { called = true; return { status: 200, data: {} }; }),
    ...makeConfigStore(),
  });
  const r = await client.configure({ apiKey: '  ' });
  assert.equal(r.ok, false);
  assert.equal(called, false);
});

test('configure: persists apiKey/baseUrl/projectId and defaults enabled=true', async () => {
  const store = makeConfigStore();
  const client = createKnoxMsClient({ fetchImpl: makeFakeFetch(() => ({ status: 200, data: {} })), ...store });
  const r = await client.configure({ apiKey: 'sk-abc', baseUrl: 'https://api.knoxstudio.ai' });
  assert.equal(r.ok, true);
  assert.equal(r.enabled, true);
  const saved = store.getRaw();
  assert.equal(saved.apiKey, 'sk-abc');
  assert.equal(saved.baseUrl, 'https://api.knoxstudio.ai');
  assert.equal(saved.enabled, true);
});

test('disable: flips enabled=false but keeps the stored key', async () => {
  const store = makeConfigStore({ apiKey: 'sk-abc', enabled: true });
  const client = createKnoxMsClient({ fetchImpl: makeFakeFetch(() => ({ status: 200, data: {} })), ...store });
  await client.disable();
  const saved = store.getRaw();
  assert.equal(saved.enabled, false);
  assert.equal(saved.apiKey, 'sk-abc');
});

test('isReady: false when not configured, true when apiKey set and enabled', async () => {
  const client1 = createKnoxMsClient({ fetchImpl: makeFakeFetch(() => ({ status: 200, data: {} })), ...makeConfigStore() });
  assert.equal(await client1.isReady(), false);
  const client2 = createKnoxMsClient({
    fetchImpl: makeFakeFetch(() => ({ status: 200, data: {} })),
    ...makeConfigStore({ apiKey: 'sk-abc', enabled: true }),
  });
  assert.equal(await client2.isReady(), true);
});

test('remember: not configured returns an error without calling fetch', async () => {
  let called = false;
  const client = createKnoxMsClient({
    fetchImpl: makeFakeFetch(() => { called = true; return { status: 200, data: {} }; }),
    ...makeConfigStore(),
  });
  const r = await client.remember({ entryId: 'n1', label: 'L', value: 'V' });
  assert.equal(r.ok, false);
  assert.equal(called, false);
});

test('remember: success returns the memory id, scoped to the configured projectId', async () => {
  const store = makeConfigStore({ apiKey: 'sk-abc', enabled: true, projectId: 'my-proj' });
  const fetchImpl = makeFakeFetch(({ method, url, body, auth }) => {
    assert.equal(method, 'POST');
    assert.ok(url.endsWith('/api/knox-ms/memory/remember'));
    assert.equal(auth, 'Bearer sk-abc');
    assert.equal(body.project_id, 'my-proj');
    assert.match(body.content, /L: V/);
    assert.match(body.content, /\[memorypets:n1\]/, 'entryId must be embedded as a greppable marker');
    assert.equal('category' in body, false, 'category must be omitted — the live API rejects category:"note"');
    assert.equal('anchors' in body, false, 'anchors must be omitted — the live API only accepts file/commit/url anchor kinds');
    // Real response shape, verified against the live API (2026-12):
    // { success: true, data: { action, memory: { id, ... } } }
    return { status: 201, data: { success: true, data: { action: 'add', memory: { id: 2993 } } } };
  });
  const client = createKnoxMsClient({ fetchImpl, ...store });
  const r = await client.remember({ entryId: 'n1', label: 'L', value: 'V' });
  assert.equal(r.ok, true);
  assert.equal(r.memoryId, 2993);
});

test('remember: HTTP error is surfaced (real API error shape: { error: { message, type } })', async () => {
  const store = makeConfigStore({ apiKey: 'sk-abc', enabled: true });
  const fetchImpl = makeFakeFetch(() => ({ status: 401, data: { error: { message: 'invalid key', type: 'op_api_error' } } }));
  const client = createKnoxMsClient({ fetchImpl, ...store });
  const r = await client.remember({ entryId: 'n1', label: 'L', value: 'V' });
  assert.equal(r.ok, false);
  assert.match(r.error, /invalid key/);
});

test('forget: not configured returns an error', async () => {
  const client = createKnoxMsClient({ fetchImpl: makeFakeFetch(() => ({ status: 200, data: {} })), ...makeConfigStore() });
  const r = await client.forget('mem_123');
  assert.equal(r.ok, false);
});

test('forget: success DELETEs the memory by id', async () => {
  const store = makeConfigStore({ apiKey: 'sk-abc', enabled: true });
  const fetchImpl = makeFakeFetch(({ method, url }) => {
    assert.equal(method, 'DELETE');
    assert.ok(url.endsWith('/api/knox-ms/memory/mem_123'));
    return { status: 200, data: { ok: true } };
  });
  const client = createKnoxMsClient({ fetchImpl, ...store });
  const r = await client.forget('mem_123');
  assert.equal(r.ok, true);
});

test('search: not configured/enabled returns an error without calling fetch', async () => {
  let called = false;
  const client = createKnoxMsClient({
    fetchImpl: makeFakeFetch(() => { called = true; return { status: 200, data: {} }; }),
    ...makeConfigStore({ apiKey: 'sk-abc', enabled: false }),
  });
  const r = await client.search('reimbursement note');
  assert.equal(r.ok, false);
  assert.equal(called, false);
});

test('search: sends channels as a boolean toggle map, not an array', async () => {
  // The live API rejects an array form with a JSON deserialize error
  // ("invalid type: string \"lexical\", expected a boolean") — verified
  // against the real endpoint.
  const store = makeConfigStore({ apiKey: 'sk-abc', enabled: true });
  const fetchImpl = makeFakeFetch(({ body }) => {
    assert.deepEqual(body.channels, { lexical: true, graph: true });
    return { status: 200, data: { success: true, data: { results: [] } } };
  });
  const client = createKnoxMsClient({ fetchImpl, ...store });
  const r = await client.search('reimbursement note');
  assert.equal(r.ok, true);
});

test('search: success normalizes results[] nested under `data`, from either `results` or `memories`', async () => {
  const store = makeConfigStore({ apiKey: 'sk-abc', enabled: true });
  const fetchImpl = makeFakeFetch(({ method, url, body }) => {
    assert.equal(method, 'POST');
    assert.ok(url.endsWith('/api/knox-ms/memory/search'));
    assert.equal(body.query, 'reimbursement note');
    return {
      status: 200,
      data: { success: true, data: { results: [{ id: 'mem_1', content: 'Trip reimbursement', score: 0.8 }], degraded: false } },
    };
  });
  const client = createKnoxMsClient({ fetchImpl, ...store });
  const r = await client.search('reimbursement note');
  assert.equal(r.ok, true);
  assert.equal(r.results.length, 1);
  assert.equal(r.results[0].id, 'mem_1');
  assert.equal(r.results[0].content, 'Trip reimbursement');
});
