// @ts-check

/** One refresh, sign-in included, must finish inside the ESP32 client's 8 s HTTP timeout. */
export const REFRESH_DEADLINE_MS = 7_000;
export const PAGE_SIZE = 500;
export const MAX_PAGES = 10;
const MAX_RESPONSE_BYTES = 8 * 1024 * 1024;

export class HubError extends Error {
  name = 'HubError';

  /**
   * @param {'auth' | 'http' | 'network' | 'invalid'} kind `auth` only when the hub rejected the account
   * @param {string} message safe to log: never holds credentials or response bodies
   * @param {number | null} [status]
   */
  constructor(kind, message, status = null) {
    super(message);
    this.kind = kind;
    this.status = status;
  }
}

/**
 * Read-only Beszel (PocketBase) client that keeps its session alive unattended.
 *
 * PocketBase answers a list request with an expired token as a guest: 200 and no items. So an empty
 * list is only believed after the hub confirms the session, as in BeszelClient.swift.
 *
 * @param {{ hubUrl: URL, email: string, password: string, fetch?: typeof fetch, deadlineMs?: number }} options
 */
export function createBeszelClient({ hubUrl, email, password, fetch = globalThis.fetch, deadlineMs = REFRESH_DEADLINE_MS }) {
  /** @type {string | null} */
  let token = null;

  /**
   * @param {string} path
   * @param {RequestInit} init
   * @returns {Promise<any>}
   */
  async function request(path, init) {
    let response;
    let text;
    try {
      response = await fetch(new URL(path, hubUrl), { ...init, redirect: 'manual' });
      if (!response.ok) {
        await response.body?.cancel();
        throw new HubError('http', `Hub returned HTTP ${response.status}.`, response.status);
      }
      text = await readBounded(response);
    } catch (error) {
      if (error instanceof HubError) throw error;
      const timedOut = init.signal?.aborted;
      throw new HubError('network', timedOut ? 'Hub did not answer in time.' : 'Hub is unreachable.');
    }
    try {
      return JSON.parse(text);
    } catch {
      throw new HubError('invalid', 'Hub returned something other than JSON.');
    }
  }

  /** @param {AbortSignal} signal */
  async function signIn(signal) {
    token = null;
    let result;
    try {
      result = await request('api/collections/users/auth-with-password', {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ identity: email, password }),
        signal,
      });
    } catch (error) {
      if (error instanceof HubError && [400, 401, 403].includes(error.status ?? 0)) {
        throw new HubError('auth', 'Hub rejected the configured account.', error.status);
      }
      throw error;
    }
    token = readToken(result);
  }

  /**
   * True when the hub still accepts the session. Failures other than a rejection propagate, so an
   * outage is never mistaken for an expired session.
   * @param {AbortSignal} signal
   */
  async function sessionIsValid(signal) {
    try {
      token = readToken(await request('api/collections/users/auth-refresh', {
        method: 'POST',
        headers: { authorization: token ?? '' },
        signal,
      }));
      return true;
    } catch (error) {
      if (error instanceof HubError && [401, 403].includes(error.status ?? 0)) return false;
      throw error;
    }
  }

  /** @param {AbortSignal} signal */
  async function listOnce(signal) {
    /** @type {Map<string, any>} */
    const records = new Map(); // by id: a system added between pages shifts one onto the next page
    let synthetic = false;
    let sawEmptyPage = false;
    for (let page = 1; page <= MAX_PAGES; page += 1) {
      const result = await request(`api/collections/systems/records?page=${page}&perPage=${PAGE_SIZE}`, {
        headers: { authorization: token ?? '' },
        signal,
      });
      if (!Array.isArray(result?.items)) throw new HubError('invalid', 'Hub returned an unexpected systems list.');
      for (const record of result.items) {
        if (typeof record?.id !== 'string' || !record.id) throw new HubError('invalid', 'Hub returned a system without an id.');
        records.set(record.id, record);
      }
      synthetic ||= result.synthetic === true;
      sawEmptyPage ||= result.items.length === 0;
      if (!(page < result.totalPages)) break;
    }
    return { records: [...records.values()], synthetic, sawEmptyPage };
  }

  return {
    /** @returns {Promise<{ records: any[], synthetic: boolean }>} */
    async listSystems() {
      const signal = AbortSignal.timeout(deadlineMs);
      const hadSession = token !== null;
      if (!hadSession) await signIn(signal);
      try {
        const list = await listOnce(signal);
        if (!list.sawEmptyPage || !hadSession || await sessionIsValid(signal)) return list;
      } catch (error) {
        const rejected = error instanceof HubError && [401, 403].includes(error.status ?? 0);
        if (!rejected || !hadSession) throw error;
      }
      await signIn(signal);
      return listOnce(signal);
    },
  };
}

/** @param {any} result */
function readToken(result) {
  if (typeof result?.token !== 'string' || !/^[\x21-\x7e]+$/.test(result.token)) {
    throw new HubError('invalid', 'Hub returned no session token.');
  }
  return result.token;
}

/** @param {Response} response */
async function readBounded(response) {
  const decoder = new TextDecoder();
  let text = '';
  let size = 0;
  for await (const chunk of /** @type {any} */ (response.body ?? [])) {
    size += chunk.byteLength;
    if (size > MAX_RESPONSE_BYTES) throw new HubError('invalid', 'Hub response is too large.');
    text += decoder.decode(chunk, { stream: true });
  }
  return text + decoder.decode();
}
