// Minimal client for the Jev "System One" endpoint (knox.chat-compatible).
//
// Jev sits between LLM-free regex parsing and full LLM reasoning: it
// classifies a short piece of text against a closed set of typed
// "questions" (choice / score / noul) and returns calibrated
// probabilities in ~100-1300ms, far cheaper than a full LLM turn.
//
// SECURITY: callers must NEVER put vault plaintext / credential values
// into the `state` sent to Jev — only non-secret metadata (kind/label/
// a copy of the user's message text). See intent.mjs's
// parseIntentHybrid() for the only sanctioned call site in this package.
//
// Config (env vars, all optional except the API key):
//   JEV_BASE_URL    default: https://api.knox.chat/v1
//   JEV_API_KEY     REQUIRED to enable Jev. NOTE: this is a SEPARATE key
//                   from any general chat/completions key — Jev's
//                   /systemone endpoint is authenticated independently.
//                   Do not reuse a KNOX_API_KEY issued for chat/completions;
//                   it will not work against /systemone.
//   JEV_MODEL       default: jev-latest
//   JEV_TIMEOUT_MS  default: 5000
//   JEV_MAX_RETRIES default: 2

import { env } from 'node:process';

const DEFAULT_BASE_URL = 'https://api.knox.chat/v1';
const DEFAULT_MODEL = 'jev-latest';
const DEFAULT_TIMEOUT_MS = 5000;
const DEFAULT_MAX_RETRIES = 2;

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

/**
 * Create a Jev client, or return `null` if no API key is configured.
 * Returning null (instead of throwing) lets call sites do:
 *
 *   const jev = createJevClient();
 *   if (!jev) { ...fall back to regex/LLM path... }
 *
 * without wrapping every construction site in try/catch.
 */
export function createJevClient(options = {}) {
  const baseURL = options.baseURL || env.JEV_BASE_URL || DEFAULT_BASE_URL;
  const apiKey = options.apiKey || env.JEV_API_KEY;
  const model = options.model || env.JEV_MODEL || DEFAULT_MODEL;
  const timeoutMs = Number(options.timeoutMs || env.JEV_TIMEOUT_MS || DEFAULT_TIMEOUT_MS);
  const maxRetries = Number(options.maxRetries ?? env.JEV_MAX_RETRIES ?? DEFAULT_MAX_RETRIES);

  if (!apiKey) return null;

  async function systemOne(payload) {
    const url = `${baseURL}/systemone`;
    let lastErr;
    for (let attempt = 0; attempt <= maxRetries; attempt += 1) {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), timeoutMs);
      try {
        const r = await fetch(url, {
          method: 'POST',
          headers: {
            Authorization: `Bearer ${apiKey}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({ model, ...payload }),
          signal: controller.signal,
        });
        if ((r.status === 429 || r.status === 529) && attempt < maxRetries) {
          const retryAfter = Number.parseInt(r.headers.get('retry-after') || '1', 10);
          await sleep(Math.max(1, retryAfter) * 1000);
          continue;
        }
        if (!r.ok) {
          const text = await r.text().catch(() => '');
          throw new Error(`Jev HTTP ${r.status}: ${text.slice(0, 200)}`);
        }
        return await r.json();
      } catch (e) {
        lastErr = e;
        if (attempt < maxRetries) {
          await sleep(200 * (attempt + 1));
          continue;
        }
      } finally {
        clearTimeout(timer);
      }
    }
    throw lastErr ?? new Error('Jev systemOne: exhausted retries');
  }

  return { systemOne, model, baseURL };
}
