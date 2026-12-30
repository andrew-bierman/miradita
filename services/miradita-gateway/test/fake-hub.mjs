import { createServer } from 'node:http';

export const ACCOUNT = { email: 'viewer@example.invalid', password: 'synthetic-hub-password' };

export async function listen(t, server) {
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(() => { server.closeAllConnections(); server.close(); });
  return `http://127.0.0.1:${server.address().port}`;
}

/**
 * A hub that behaves like PocketBase where it matters: a list request with an expired token is
 * answered as a guest, with 200 and no items.
 */
export async function startHub(t, systems = []) {
  const hub = { systems, password: ACCOUNT.password, validToken: null, calls: [], failWith: null, hang: false, url: null };
  let issued = 0;
  const server = createServer(async (request, response) => {
    const url = new URL(request.url, 'http://hub');
    const name = url.pathname.split('/').at(-1) === 'records' ? 'list' : url.pathname.split('/').at(-1);
    hub.calls.push(name);
    let text = '';
    for await (const chunk of request) text += chunk;
    const reply = (status, value) => response.writeHead(status, { 'content-type': 'application/json' }).end(JSON.stringify(value));
    if (hub.hang) return;
    if (hub.failWith) return reply(hub.failWith, {});
    const signedIn = hub.validToken !== null && request.headers.authorization === hub.validToken;
    if (name === 'auth-with-password') {
      const { identity, password } = JSON.parse(text);
      if (identity !== ACCOUNT.email || password !== hub.password) return reply(400, { message: 'Failed to authenticate.' });
      return reply(200, { token: (hub.validToken = `token-${issued += 1}`) });
    }
    if (name === 'auth-refresh') return signedIn ? reply(200, { token: (hub.validToken = `token-${issued += 1}`) }) : reply(401, {});
    const visible = signedIn ? hub.systems : [];
    const page = Number(url.searchParams.get('page'));
    const perPage = Number(url.searchParams.get('perPage'));
    return reply(200, { page, perPage, totalItems: visible.length, totalPages: Math.ceil(visible.length / perPage), items: visible.slice((page - 1) * perPage, page * perPage) });
  });
  hub.url = new URL(`${await listen(t, server)}/`);
  return hub;
}

export function system(index, overrides = {}) {
  const { info, ...rest } = overrides;
  return {
    id: `system${String(index).padStart(9, '0')}`,
    name: `node-${index}`,
    status: 'up',
    updated: '2026-12-30 10:00:00.000Z',
    host: '192.0.2.10',
    port: '45876',
    users: ['privateuserid01'],
    info: { cpu: 12.345, mp: 40, dp: 50, dt: 45, h: 'private-hostname', ...info },
    ...rest,
  };
}
