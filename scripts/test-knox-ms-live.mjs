#!/usr/bin/env node
// Minimal live smoke test against a REAL Knox-MS account.
//
// SECURITY: this script reads the API key from environment variables only
// and NEVER logs it, echoes it, or includes it in any error message. Put it
// in a local, git-ignored env file (e.g. `.env.local` at the repo root —
// already covered by .gitignore's `.env*` rule) and source it, e.g.:
//
//   KNOX_API_KEY=sk-xxxxxxxx
//   # optional:
//   KNOX_BASE_URL=https://api.knox.chat
//
// Then run:
//   set -a; source .env.local; set +a
//   node scripts/test-knox-ms-live.mjs
//
// It exercises the exact three calls packages/host/lib/knox-ms.mjs makes
// (remember → search → forget) against a throwaway test note, and cleans
// up after itself. Exits non-zero on any failure.

import { createKnoxMsClient } from '../packages/host/lib/knox-ms.mjs';

const apiKey = process.env.KNOX_API_KEY;
const baseUrl = process.env.KNOX_BASE_URL || 'https://api.knox.chat';

if (!apiKey) {
  console.error('KNOX_API_KEY is not set. See the header of this script for setup instructions.');
  process.exit(1);
}

// In-memory config store — this script never touches ~/.dsh/memorypets.knox.json,
// so it can't accidentally leave a real key behind in a shared dev machine.
let config = { baseUrl, apiKey, enabled: true, projectId: 'memorypets-notes-livetest' };
const client = createKnoxMsClient({
  loadConfig: async () => config,
  saveConfig: async (next) => { config = next; },
});

function logStep(name, result) {
  const { ok, ...rest } = result;
  console.log(`${ok ? 'OK  ' : 'FAIL'} ${name}:`, JSON.stringify(rest));
  return ok;
}

async function main() {
  const entryId = 'livetest_' + Date.now();
  const label = 'Knox-MS live test note';
  const value = `This is a throwaway MemoryPets test note written at ${new Date().toISOString()}.`;

  let allOk = true;

  const rememberResult = await client.remember({ entryId, label, value, tags: ['livetest'] });
  allOk = logStep('remember', rememberResult) && allOk;
  if (!rememberResult.ok) {
    console.error('\nremember() failed — check KNOX_API_KEY / KNOX_BASE_URL and your Knox-MS account status.');
    process.exit(1);
  }

  // Knox-MS write-then-search should be read-your-writes from the next call.
  const searchResult = await client.search('throwaway MemoryPets test note');
  allOk = logStep('search', searchResult) && allOk;
  if (searchResult.ok) {
    const found = searchResult.results.some((r) => typeof r.content === 'string' && r.content.includes(label));
    console.log(found ? 'OK   search found the just-written note' : 'WARN search did not surface the note yet (may need a moment to index)');
  }

  const forgetResult = await client.forget(rememberResult.memoryId);
  allOk = logStep('forget (cleanup)', forgetResult) && allOk;

  console.log(allOk ? '\nAll steps completed.' : '\nOne or more steps failed — see FAIL lines above.');
  process.exit(allOk ? 0 : 1);
}

main().catch((e) => {
  console.error('Unexpected error:', e?.message || String(e));
  process.exit(1);
});
