// Run only through run.sh: the app reports each case to the local server as the path of a request, and run.sh
// reads the server log. run.sh replaces EXPECTED_ENGINE with `libcurl` or `Cronet` (the package trait under test) and
// SERVER_PORT with the port of the local server.
import React, {useEffect, useState} from 'react';
import {Text, View} from 'react-native';
import CylCronet, {createClient} from 'cyl-curl-networking-react-native';

const EXPECTED_ENGINE: string = '__EXPECTED_ENGINE__';
const base = 'https://api.cyl.test:__SERVER_PORT__';
const toA = {'api.cyl.test': '127.0.0.1'};
const toB = {'api.cyl.test': '::1'};
const jsonTarget = `${base}/json`;

function check(ok: boolean, what: string): void {
  if (!ok) {
    throw new Error(what);
  }
}

/** The error code of a promise that must reject; "resolved" when it does not. */
async function codeOf(promise: Promise<unknown>): Promise<string> {
  try {
    await promise;
    return 'resolved';
  } catch (error) {
    return String((error as {code?: string}).code);
  }
}

function sleep(ms: number): Promise<void> {
  return new Promise(done => setTimeout(done, ms));
}

/** One case may not hold the others up: a native call that never settles fails the case. */
function within<T>(promise: Promise<T>, ms: number): Promise<T> {
  return Promise.race([
    promise,
    new Promise<T>((_, reject) => setTimeout(() => reject(new Error(`no answer in ${ms} ms`)), ms)),
  ]);
}

type Client = ReturnType<typeof createClient>;

async function using<T>(client: Client, body: (client: Client) => Promise<T>): Promise<T> {
  try {
    return await body(client);
  } finally {
    await client.close();
  }
}

const cases: Array<[string, () => Promise<string>]> = [
  [
    'get-mapped',
    () =>
      using(createClient({hostMappings: toA}), async client => {
        const r = await client.newCall({url: jsonTarget}).execute();
        check(r.code === 200, `code ${r.code}`);
        check(r.isSuccessful, 'isSuccessful');
        check(r.text().includes('"server":"A"'), `body ${r.text()}`);
        check(r.engine === EXPECTED_ENGINE, `engine ${r.engine}, expected ${EXPECTED_ENGINE}`);
        return `engine_${r.engine}`;
      }),
  ],
  [
    'post-body',
    () =>
      using(createClient({hostMappings: toA}), async client => {
        const r = await client.newCall({url: jsonTarget, method: 'POST', body: 'hello'}).execute();
        check(r.code === 200 && r.text().includes('"length":5'), `${r.code} ${r.text()}`);
        return 'length_5';
      }),
  ],
  [
    'message',
    () =>
      using(createClient({hostMappings: toA}), async client => {
        const ok = await client.newCall({url: jsonTarget}).execute();
        const missing = await client.newCall({url: `${base}/status404`}).execute();
        check(ok.message === 'OK', `200 message "${ok.message}"`);
        check(missing.code === 404 && missing.message === 'Not Found', `404 message "${missing.message}"`);
        return 'OK_Not_Found';
      }),
  ],
  [
    'response-headers',
    () =>
      using(createClient({hostMappings: toA}), async client => {
        const r = await client.newCall({url: `${base}/lower`}).execute();
        check(r.headers.length > 0, 'no headers');
        check(r.header('X-Lower-Case') === 'yes', `x-lower-case ${r.header('X-Lower-Case')}`);
        check(r.header('content-length') === String(r.bytes().length), `content-length ${r.header('content-length')}`);
        return `headers_${r.headers.length}`;
      }),
  ],
  [
    'protocol',
    () =>
      using(createClient({hostMappings: toA}), async client => {
        const r = await client.newCall({url: jsonTarget}).execute();
        // The local server speaks HTTP/1.1. Cronet's wrapper does not report the protocol (documented).
        const expected = EXPECTED_ENGINE === 'libcurl' ? 'http/1.1' : '';
        check(r.protocol === expected, `protocol "${r.protocol}", expected "${expected}"`);
        return `protocol_${r.protocol.replace('/', '_')}`;
      }),
  ],
  [
    'final-url',
    () =>
      using(createClient({hostMappings: toA}), async client => {
        const absolute = await client.newCall({url: `${base}/goto?url=${jsonTarget}`}).execute();
        check(absolute.code === 200 && absolute.url === jsonTarget, `${absolute.code} ${absolute.url}`);
        const relative = await client.newCall({url: `${base}/redirect`}).execute();
        check(relative.url === `${base}/after-redirect-close`, `relative ${relative.url}`);
        return 'final_url';
      }),
  ],
  [
    'redirects-off',
    () =>
      using(createClient({hostMappings: toA, followRedirects: false}), async client => {
        const request = {url: `${base}/goto?url=${jsonTarget}`};
        if (EXPECTED_ENGINE === 'Cronet') {
          // Cronet's wrapper always follows: the client says so instead of ignoring the setting.
          const error = await client.newCall(request).execute().then(() => undefined, (e: unknown) => e as Error & {code?: string});
          check(error?.code === 'unsupported', `Cronet: ${error?.code}, expected unsupported`);
          check(/redirect/i.test(error?.message ?? ''), `the reason is not the redirects: ${error?.message}`);
          return 'unsupported';
        }
        const r = await client.newCall(request).execute();
        check(r.code === 302, `code ${r.code}`);
        check(r.header('location') === jsonTarget, `location ${r.header('location')}`);
        check(r.url === request.url, `url ${r.url}`);
        return 'stopped_at_302';
      }),
  ],
  [
    'cancel',
    () =>
      using(createClient({hostMappings: toA}), async client => {
        const call = client.newCall({url: `${base}/slow`}); // the server answers after 5 s
        const started = Date.now();
        const outcome = codeOf(call.execute());
        await sleep(300);
        call.cancel();
        const code = await outcome;
        const took = Date.now() - started;
        check(code === 'canceled', `code ${code}`);
        check(took < 2500, `settled after ${took} ms`);
        return `canceled_in_${took}`;
      }),
  ],
  [
    'call-timeout',
    () =>
      using(createClient({hostMappings: toA, callTimeoutMs: 500}), async client => {
        const started = Date.now();
        const code = await codeOf(client.newCall({url: `${base}/slow`}).execute());
        const took = Date.now() - started;
        check(code === 'timeout', `code ${code}`);
        check(took < 2500, `settled after ${took} ms`);
        // The client is still usable: only the call stopped.
        const again = await client.newCall({url: jsonTarget}).execute();
        check(again.code === 200, `next call ${again.code}`);
        return `timeout_in_${took}`;
      }),
  ],
  [
    'second-client',
    async () => {
      // The paths end in "close": the server closes the connection, so the next call does not reuse one that another
      // client opened (libcurl's connection pool is shared and keyed by host and port, not by the mapped address).
      const url = `${base}/close`;
      const first = createClient({hostMappings: toA});
      const second = createClient({hostMappings: toB});
      try {
        const a1 = await first.newCall({url}).execute();
        const b = await second.newCall({url}).execute();
        const a2 = await first.newCall({url}).execute();
        check(a1.text() === 'A:0', `first client: ${a1.text()}`);
        check(b.text() === 'B:0', `second client: ${b.text()}`);
        check(a2.text() === 'A:0', `first client after the second: ${a2.text()}`);
      } finally {
        await second.close();
        await first.close();
      }
      // A client made after the others were closed, and after CylCronet.start.
      return using(createClient({hostMappings: toB}), async third => {
        const r = await third.newCall({url}).execute();
        check(r.text() === 'B:0', `third client: ${r.text()}`);
        return 'A_B_A_B';
      });
    },
  ],
  [
    'mapping-isolation',
    async () => {
      // A mapping belongs to its client. Both checks need libcurl to keep mappings out of its shared DNS and connection
      // caches (CURLOPT_CONNECT_TO instead of CURLOPT_RESOLVE, as on Android).
      const first = createClient({hostMappings: toA});
      const other = createClient({hostMappings: {'proxy.cyl.test': '::1', 'api.cyl.test': '::1'}});
      try {
        // 1. A host only another client maps does not resolve for this one.
        const proxyUrl = `${base}/close`.replace('api.', 'proxy.');
        const mapped = await other.newCall({url: proxyUrl}).execute();
        check(mapped.text() === 'B:0', `the client that maps proxy.cyl.test: ${mapped.text()}`);
        const leaked = await codeOf(first.newCall({url: proxyUrl}).execute());
        check(leaked === 'network', `the first client resolved a host it does not map: ${leaked}`);
        // 2. The same host name with two addresses: a connection kept alive for one client is not used by the other.
        const a = await first.newCall({url: jsonTarget}).execute();
        const b = await other.newCall({url: jsonTarget}).execute();
        check(a.text().includes('"server":"A"'), `first client: ${a.text()}`);
        check(b.text().includes('"server":"B"'), `other client reused the first client's connection: ${b.text()}`);
        return 'isolated';
      } finally {
        await other.close();
        await first.close();
      }
    },
  ],
  [
    'settings-per-client',
    async () => {
      if (EXPECTED_ENGINE !== 'libcurl') {
        return 'redirect setting is libcurl only'; // Cronet's wrapper always follows (see redirects-off)
      }
      const follows = createClient({hostMappings: toA});
      const stops = createClient({hostMappings: toA, followRedirects: false});
      try {
        const request = {url: `${base}/goto?url=${jsonTarget}`};
        const a = await follows.newCall(request).execute();
        const b = await stops.newCall(request).execute();
        const c = await follows.newCall(request).execute();
        check(a.code === 200, `the first client, before the second ran: ${a.code}`);
        check(b.code === 302, `the second client: ${b.code}`);
        check(c.code === 200, `the first client, after the second ran: ${c.code}`);
        return 'follow_stop_follow';
      } finally {
        await stops.close();
        await follows.close();
      }
    },
  ],
  [
    // iOS keeps cookies in HTTPCookieStorage.shared on both engines: two clients and the app share them (documented in
    // docs/Usage-ReactNative.md). Android keeps none. Last, because the cookie stays in the app.
    'cookies-shared',
    async () => {
      const first = createClient({hostMappings: toA});
      const second = createClient({hostMappings: toA});
      try {
        await first.newCall({url: `${base}/set-cookie`}).execute();
        const own = await first.newCall({url: `${base}/get-cookie`}).execute();
        const other = await second.newCall({url: `${base}/get-cookie`}).execute();
        check(own.text().includes('session=cyl'), `the client that got the cookie: ${own.text()}`);
        check(other.text().includes('session=cyl'), `another client: ${other.text()}`);
        return 'shared_by_two_clients';
      } finally {
        await second.close();
        await first.close();
      }
    },
  ],
];

function clean(text: string): string {
  return text.replace(/[^A-Za-z0-9]+/g, '_').slice(0, 90);
}

async function verify(): Promise<string> {
  const steps: string[] = [];
  try {
    await CylCronet.request(`${base}/close`);
    steps.push('no-error');
  } catch (error) {
    steps.push(String((error as {code?: string}).code));
  }
  await CylCronet.start({hostMappings: toA});
  const posted = await CylCronet.request(`${base}/close`, {method: 'POST', bodyBase64: 'aGk='});
  steps.push(String(posted.status), posted.bodyBase64);
  await CylCronet.setHostMappings(toB);
  const moved = await CylCronet.request(`${base}/close`);
  steps.push(moved.bodyBase64);
  const result = steps.join('_').replace(/=/g, '');
  await CylCronet.setHostMappings(toA);
  await CylCronet.request(`${base}/rn-result-${result}-close`);

  for (const [name, run] of cases) {
    let verdict = 'PASS';
    let detail: string;
    try {
      detail = await within(run(), 20000);
    } catch (error) {
      verdict = 'FAIL';
      const code = (error as {code?: string}).code;
      const prefix = code ? `${code}: ` : '';
      detail = `${prefix}${(error as Error).message}`;
    }
    await CylCronet.request(`${base}/rn-case-${name}-${verdict}-${clean(detail)}-close`);
  }
  await CylCronet.request(`${base}/rn-done-${cases.length}-close`);
  return result;
}

export default function App() {
  const [text, setText] = useState('running');
  useEffect(() => {
    verify().then(setText, error => setText(String(error)));
  }, []);
  return (
    <View style={{marginTop: 100, padding: 20}}>
      <Text>{text}</Text>
    </View>
  );
}
