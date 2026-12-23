// Entry of the cyl_curl module's ohosTest. The builder checks run in RcpList.test.ets only.
import { describe, it, expect } from '@ohos/hypium';
import { CylHttpClientBuilder, CylNetworkEngine, CylRequest, CylRequestBuilder } from 'cyl-curl-networking';
import { CylCurlEngine } from 'cyl-curl-networking-engine-curl';
import { engineTests } from './EngineTests';
import { CA_PEM, SERVER_IP } from './VerifyConfig';

export default function curlListTest(): void {
  engineTests('libcurl', (hostMappings: Record<string, string>, caPem: string | undefined): CylNetworkEngine => {
    return new CylCurlEngine({ hostMappings: hostMappings, caCertificatesPem: caPem });
  }, true);

  describe('libcurl only', () => {
    // httpbin.py listens on loopback only, so this needs the rport mapping, not CYL_SERVER_IP.
    it('libcurl_delete_becomes_get_after_303_and_stays_after_307', 0, async (): Promise<void> => {
      if (SERVER_IP !== '127.0.0.1') {
        return;
      }
      const client = new CylHttpClientBuilder().engine(new CylCurlEngine()).build();
      const answers: string[] = [];
      const codes: number[] = [303, 307];
      for (let i = 0; i < codes.length; i++) {
        const request: CylRequest = new CylRequestBuilder()
          .url('http://127.0.0.1:18445/redirect-code?code=' + codes[i] + '&to=/method').delete().build();
        const response = await client.newCall(request).execute();
        answers.push(response.body.string());
      }
      expect(answers.join(' ')).assertEqual('{"method": "GET"} {"method": "DELETE"}');
    });

    it('libcurl_read_timeout', 0, async (): Promise<void> => {
      const mappings: Record<string, string> = {};
      mappings['api.cyl.test'] = SERVER_IP;
      const engine = new CylCurlEngine({ hostMappings: mappings, caCertificatesPem: CA_PEM, readTimeoutMillis: 1000 });
      const client = new CylHttpClientBuilder().engine(engine).build();
      const started = Date.now();
      let message = '';
      try {
        await client.newCall(new CylRequestBuilder().url('https://api.cyl.test:18443/slow').build()).execute();
      } catch (e) {
        message = (e as Error).message;
      }
      expect(message.startsWith('curl error 28') ? '' : 'got: ' + message).assertEqual('');
      expect(Date.now() - started < 4000).assertTrue();
    });

    it('libcurl_url_with_space_and_non_ascii_is_encoded', 0, async (): Promise<void> => {
      const mappings: Record<string, string> = {};
      mappings['api.cyl.test'] = SERVER_IP;
      const engine = new CylCurlEngine({ hostMappings: mappings, caCertificatesPem: CA_PEM });
      const client = new CylHttpClientBuilder().engine(engine).build();
      const request = new CylRequestBuilder().url('https://api.cyl.test:18443/json a b/\u20ac').build();
      const response = await client.newCall(request).execute();
      expect(response.url).assertEqual('https://api.cyl.test:18443/json%20a%20b/%E2%82%AC');
    });

    // The test certificate names api.cyl.test only, so error 60 shows the mapping was used (without it: error 6).
    it('libcurl_non_ascii_host_mapping_applies', 0, async (): Promise<void> => {
      const mappings: Record<string, string> = {};
      mappings['b\u00fccher.cyl.test'] = SERVER_IP;
      const engine = new CylCurlEngine({ hostMappings: mappings, caCertificatesPem: CA_PEM });
      const client = new CylHttpClientBuilder().engine(engine).build();
      let message = '';
      try {
        await client.newCall(new CylRequestBuilder().url('https://b\u00fccher.cyl.test:18443/json').build()).execute();
      } catch (e) {
        message = (e as Error).message;
      }
      expect(message.startsWith('curl error 60') ? '' : 'got: ' + message).assertEqual('');
    });
  });
}
