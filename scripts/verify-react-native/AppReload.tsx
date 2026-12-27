// Run only through run.sh with MODE=reload: a real reload of the JavaScript with a request in flight. The first load
// starts a slow request and calls DevSettings.reload(); the second load must be able to use a new client, and the
// server log must say that the old request lost its connection (the module cancels every client when it is
// invalidated). Like App.tsx, the app reports to the local server as the path of a request, and run.sh reads the log.
// run.sh replaces EXPECTED_ENGINE (`libcurl` or `Cronet`) and SERVER_PORT.
import React, {useEffect, useState} from 'react';
import {DevSettings, Text, View} from 'react-native';
import CylCronet, {createClient} from 'cyl-curl-networking-react-native';

const EXPECTED_ENGINE: string = '__EXPECTED_ENGINE__';
const base = 'https://api.cyl.test:__SERVER_PORT__';
const toA = {'api.cyl.test': '127.0.0.1'};

function sleep(ms: number): Promise<void> {
  return new Promise(done => setTimeout(done, ms));
}

function clean(text: string): string {
  return text.replace(/[^A-Za-z0-9]+/g, '_').slice(0, 90);
}

function check(ok: boolean, what: string): void {
  if (!ok) {
    throw new Error(what);
  }
}

async function codeOf(promise: Promise<unknown>): Promise<string> {
  try {
    await promise;
    return 'resolved';
  } catch (error) {
    return String((error as {code?: string}).code);
  }
}

type Client = ReturnType<typeof createClient>;

async function using<T>(body: (client: Client) => Promise<T>): Promise<T> {
  const client = createClient({hostMappings: toA});
  try {
    return await body(client);
  } finally {
    await client.close();
  }
}

const afterReload: Array<[string, () => Promise<string>]> = [
  [
    'new-client',
    () =>
      using(async client => {
        const r = await client.newCall({url: `${base}/json`}).execute();
        check(r.code === 200 && r.text().includes('"server":"A"'), `${r.code} ${r.text()}`);
        check(r.engine === EXPECTED_ENGINE, `engine ${r.engine}, expected ${EXPECTED_ENGINE}`);
        return `engine_${r.engine}`;
      }),
  ],
  [
    'cancel',
    () =>
      using(async client => {
        const call = client.newCall({url: `${base}/slow`});
        const outcome = codeOf(call.execute());
        await sleep(300);
        call.cancel();
        const code = await outcome;
        check(code === 'canceled', `code ${code}`);
        return 'canceled';
      }),
  ],
];

async function verify(): Promise<string> {
  // The Cronet engine needs its start; libcurl ignores it. Both loads call it.
  if (EXPECTED_ENGINE === 'Cronet') {
    await CylCronet.start({hostMappings: toA});
  }
  const client = createClient({hostMappings: toA});
  const once = (await client.newCall({url: `${base}/once-close`}).execute()).text();
  if (once === 'first') {
    // A request in flight, then the reload. The server never answers it before the reload: it waits 5 s.
    client.newCall({url: `${base}/slow-watch`}).execute().catch(() => undefined);
    await sleep(1000);
    await client.newCall({url: `${base}/rn-reload-1-reloading-close`}).execute();
    DevSettings.reload('verify');
    return 'reloading';
  }
  for (const [name, run] of afterReload) {
    let verdict = 'PASS';
    let detail: string;
    try {
      detail = await run();
    } catch (error) {
      verdict = 'FAIL';
      detail = (error as Error).message;
    }
    await client.newCall({url: `${base}/rn-reload-2-${name}-${verdict}-${clean(detail)}-close`}).execute();
  }
  await client.newCall({url: `${base}/rn-reload-done-${afterReload.length}-close`}).execute();
  return 'done';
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
