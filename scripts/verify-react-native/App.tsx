// Run only through run.sh: the app reports its results to the local server as the path of its last request.
import React, {useEffect, useState} from 'react';
import {Text, View} from 'react-native';
import CylCronet from 'cyl-curl-networking-react-native';

const base = 'https://api.cyl.test:18443';

async function verify(): Promise<string> {
  const steps: string[] = [];
  try {
    await CylCronet.request(`${base}/close`);
    steps.push('no-error');
  } catch (error) {
    steps.push(String((error as {code?: string}).code));
  }
  await CylCronet.start({hostMappings: {'api.cyl.test': '127.0.0.1'}});
  const posted = await CylCronet.request(`${base}/close`, {method: 'POST', bodyBase64: 'aGk='});
  steps.push(String(posted.status), posted.bodyBase64);
  await CylCronet.setHostMappings({'api.cyl.test': '::1'});
  const moved = await CylCronet.request(`${base}/close`);
  steps.push(moved.bodyBase64);
  const result = steps.join('_').replace(/=/g, '');
  await CylCronet.request(`${base}/rn-result-${result}-close`);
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
