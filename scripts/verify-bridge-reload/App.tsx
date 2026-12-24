import React, { useEffect, useState } from 'react';
import { DevSettings, Text, View } from 'react-native';
import CylCronet, { createClient } from 'cyl-curl-networking-react-native';

// See server.py. 10.0.2.2 is the host of the emulator.
const BASE = 'http://10.0.2.2:18555';
const sleep = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms));
const report = (m: string) => fetch(`${BASE}/report?m=${encodeURIComponent(m)}`).then(() => undefined);
const outcome = (name: string, call: Promise<{ code: number; text(): string }>) =>
  call.then(
    (r) => report(`${name} answered ${r.code} ${r.text().length} bytes`),
    (e) => report(`${name} failed ${e.code}`),
  );

// The network of a just booted emulator can refuse the first request. console.warn reaches logcat.
async function next(): Promise<string> {
  for (let tries = 1; ; tries++) {
    try {
      return await (await fetch(`${BASE}/next?t=${Date.now()}`)).text();
    } catch (e) {
      console.warn(`CYLRELOAD /next failed, try ${tries}: ${e}`);
      if (tries === 30) throw e;
      await sleep(2000);
    }
  }
}

async function run(show: (s: string) => void) {
  const [engine, boot] = (await next()).split(' ');
  show(`${engine} ${boot}`);
  if (engine === 'done') return;
  if (engine === 'cronet') await CylCronet.start().catch((e) => report(`start failed ${e.code}`));
  const client = createClient({ engine: engine as 'okhttp' | 'libcurl' | 'cronet' });
  const get = (path: string) => client.newCall({ url: `${BASE}${path}` });
  if (boot === '1') {
    void outcome(`old-${engine}`, get(`/slow?tag=old-${engine}&s=15`).execute());
    await sleep(3000);
  } else {
    const second = get(`/slow?tag=new-${engine}&s=30`); // the first call of this run: call number 1 again
    void outcome(`new-${engine}`, second.execute());
    const fast = await get(`/fast?tag=${engine}`).execute();
    await report(`fast-${engine} ${fast.code} ${fast.text()}`);
    await sleep(16000);
    await report(`cancel new-${engine}`);
    second.cancel();
    await sleep(3000);
  }
  await report('restart');
  DevSettings.reload();
}

export default function App() {
  const [state, show] = useState('starting');
  useEffect(() => {
    run(show).catch((e) => {
      console.warn(`CYLRELOAD app error ${e?.code} ${e?.message}`);
      report(`app error ${e?.code} ${e?.message}`).catch(() => undefined);
    });
  }, []);
  return (
    <View style={{ marginTop: 80 }}>
      <Text>{state}</Text>
    </View>
  );
}
