// Shared by RcpList.test.ets and CurlList.test.ets. The server is scripts/verify-ios/server.py on port 18443;
// run.sh writes VerifyConfig.ets (SERVER_IP, CA_PEM) next to this file. No live third-party host, no fixed sleep:
// the timing checks use the server's own /slow (5 s) and elapsed-time bounds.
import { describe, it, expect } from '@ohos/hypium';
import {
  CylCallback, CylCall, CylCronet, CylHeaders, CylHttpClient, CylHttpClientBuilder, CylIOException,
  CylNetworkEngine, CylRequest, CylRequestBody, CylRequestBuilder, CylResponse
} from 'cyl-curl-networking';
import { CA_PEM, SERVER_IP } from './VerifyConfig';

const HOST = 'api.cyl.test';
const BASE = 'https://' + HOST + ':18443';
// run.sh starts a second server here, for the redirect across ports.
const SECOND_BASE = 'https://' + HOST + ':18444';
// SHA-256 of the bytes (i * 7 + 3) % 256 for i in 0..999.
const DIGEST_1000 = '1e9bc38cbf860b9ec31918b065f9b52476c549a782e0e7990bed8ce3868d2371';

class Outcome {
  response: CylResponse | undefined = undefined;
  error: Error | undefined = undefined;
}

class ResultCallback implements CylCallback {
  private readonly done: (outcome: Outcome) => void;

  constructor(done: (outcome: Outcome) => void) {
    this.done = done;
  }

  onFailure(call: CylCall, e: CylIOException): void {
    const outcome = new Outcome();
    // Only the message is read; assigning the subclass itself breaks arkts-no-structural-typing.
    outcome.error = new Error(e.message);
    this.done(outcome);
  }

  onResponse(call: CylCall, response: CylResponse): void {
    const outcome = new Outcome();
    outcome.response = response;
    this.done(outcome);
  }
}

async function run(call: CylCall): Promise<Outcome> {
  const outcome = new Outcome();
  try {
    outcome.response = await call.execute();
  } catch (e) {
    outcome.error = e as Error;
  }
  return outcome;
}

/** The response, after checking there was no error: a failure shows the engine's message, not a TypeError. */
function ok(outcome: Outcome): CylResponse {
  expect(outcome.error === undefined ? '' : 'request failed: ' + (outcome.error as Error).message).assertEqual('');
  return outcome.response as CylResponse;
}

function get(path: string): CylRequest {
  return new CylRequestBuilder().url(BASE + path).build();
}

function throws(action: () => void): boolean {
  try {
    action();
  } catch (e) {
    return true;
  }
  return false;
}

function bytes1000(): ArrayBuffer {
  const data = new Uint8Array(1000);
  for (let i = 0; i < 1000; i++) {
    data[i] = (i * 7 + 3) % 256;
  }
  return data.buffer;
}

/**
 * The cases of the HarmonyOS parity plan, for one engine. `make` builds the engine with a host mapping for
 * `api.cyl.test` and the throwaway CA (or none).
 */
export function engineTests(engineName: string,
  make: (hostMappings: Record<string, string>, caPem: string | undefined) => CylNetworkEngine,
  mapsEveryPort: boolean): void {
  describe('CylHttpClient on ' + engineName, () => {
    const mapping: Record<string, string> = {};
    mapping[HOST] = SERVER_IP;
    const engine = make(mapping, CA_PEM);
    const client = new CylHttpClientBuilder().engine(engine).build();

    it(engineName + '_1_get_json', 0, async (): Promise<void> => {
      const response = ok(await run(client.newCall(get('/json'))));
      expect(response.code).assertEqual(200);
      expect(response.body.string()).assertEqual('{"server":"A","length":0}');
      expect(response.engine).assertEqual(engineName);
      expect(response.message).assertEqual('OK');
      expect(response.protocol).assertEqual('http/1.1');
    });

    it(engineName + '_2_post_text', 0, async (): Promise<void> => {
      const request = new CylRequestBuilder().url(BASE + '/echo')
        .post(CylRequestBody.create('hello', 'text/plain')).build();
      const outcome = await run(client.newCall(request));
      expect(ok(outcome).body.string()).assertEqual('A:5');
    });

    it(engineName + '_3_post_binary_digest', 0, async (): Promise<void> => {
      const request = new CylRequestBuilder().url(BASE + '/digest')
        .post(CylRequestBody.create(bytes1000(), 'application/octet-stream')).build();
      const outcome = await run(client.newCall(request));
      expect(ok(outcome).body.string()).assertEqual(DIGEST_1000);
    });

    it(engineName + '_4_redirect_followed', 0, async (): Promise<void> => {
      const response = ok(await run(client.newCall(get('/redirect'))));
      expect(response.code).assertEqual(200);
      expect(response.url.endsWith('/after-redirect-close')).assertTrue();
    });

    it(engineName + '_5_redirect_not_followed', 0, async (): Promise<void> => {
      const noFollow = client.newBuilder().followRedirects(false).build();
      const response = ok(await run(noFollow.newCall(get('/redirect'))));
      expect(response.code).assertEqual(302);
      expect(response.header('Location')).assertEqual('/after-redirect-close');
    });

    it(engineName + '_6_two_set_cookie_headers', 0, async (): Promise<void> => {
      const noFollow = client.newBuilder().followRedirects(false).build();
      const response = ok(await run(noFollow.newCall(get('/login'))));
      expect(response.headers.values('Set-Cookie').length).assertEqual(2);
    });

    it(engineName + '_7_gzip_decoded', 0, async (): Promise<void> => {
      const response = ok(await run(client.newCall(get('/gzip'))));
      expect(response.body.string()).assertEqual('hello gzip');
      expect(response.header('Content-Encoding') === undefined).assertTrue();
    });

    it(engineName + '_8_error_status_resolves', 0, async (): Promise<void> => {
      const missing = ok(await run(client.newCall(get('/status404'))));
      expect(missing.code).assertEqual(404);
      expect(missing.isSuccessful).assertFalse();
      const busy = ok(await run(client.newCall(get('/status503'))));
      expect(busy.code).assertEqual(503);
      expect(busy.isSuccessful).assertFalse();
    });

    it(engineName + '_9_enqueue', 0, async (): Promise<void> => {
      const outcome = await new Promise<Outcome>((resolve: (outcome: Outcome) => void) => {
        client.newCall(get('/json')).enqueue(new ResultCallback(resolve));
      });
      expect(outcome.error === undefined).assertTrue();
      expect(ok(outcome).code).assertEqual(200);
    });

    it(engineName + '_10_cancel', 0, async (): Promise<void> => {
      const started = Date.now();
      const call = client.newCall(get('/slow'));
      const pending = run(call);
      call.cancel();
      const outcome = await pending;
      expect(outcome.error === undefined).assertFalse();
      expect((outcome.error as Error).message).assertEqual('Canceled');
      expect(call.isCanceled()).assertTrue();
      expect(Date.now() - started < 4000).assertTrue();
    });

    it(engineName + '_11_call_timeout', 0, async (): Promise<void> => {
      const quick = client.newBuilder().callTimeout(300).build();
      const started = Date.now();
      const outcome = await run(quick.newCall(get('/slow')));
      expect((outcome.error as Error).message).assertEqual('timeout');
      expect(Date.now() - started < 4000).assertTrue();
    });

    // More slow calls than the async-work pool runs at once: the last one is still queued when its timeout fires.
    it(engineName + '_11b_call_timeout_of_a_queued_call', 0, async (): Promise<void> => {
      const slow: CylCall[] = [];
      const pending: Promise<Outcome>[] = [];
      for (let i = 0; i < 100; i++) {
        const call = client.newCall(get('/slow'));
        slow.push(call);
        pending.push(run(call));
      }
      const started = Date.now();
      const outcome = await run(client.newBuilder().callTimeout(300).build().newCall(get('/slow')));
      const waited = Date.now() - started;
      slow.forEach((call: CylCall) => {
        call.cancel();
      });
      for (let i = 0; i < pending.length; i++) {
        await pending[i];
      }
      expect((outcome.error as Error).message).assertEqual('timeout');
      expect(waited < 4000 ? 0 : waited).assertEqual(0);
    });

    it(engineName + '_12_execute_twice', 0, async (): Promise<void> => {
      const call = client.newCall(get('/json'));
      await run(call);
      const second = await run(call);
      expect((second.error as Error).message).assertEqual('Already Executed');
      expect(call.isExecuted()).assertTrue();
    });

    it(engineName + '_13_new_builder_swaps_engine', 0, async (): Promise<void> => {
      const base = new CylHttpClientBuilder().engine(engine).connectTimeout(1234).callTimeout(5678)
        .followRedirects(false).build();
      const other = make(mapping, CA_PEM);
      const swapped = base.newBuilder().engine(other).build();
      expect(swapped.connectTimeoutMillis).assertEqual(1234);
      expect(swapped.callTimeoutMillis).assertEqual(5678);
      expect(swapped.followRedirects).assertFalse();
      expect(swapped.engine === other).assertTrue();
      expect(base.engine === engine).assertTrue();
    });

    it(engineName + '_14_untrusted_ca_rejected', 0, async (): Promise<void> => {
      const untrusted = new CylHttpClientBuilder().engine(make(mapping, undefined)).build();
      const outcome = await run(untrusted.newCall(get('/json')));
      expect(outcome.error === undefined).assertFalse();
      const message = (outcome.error as Error).message;
      // curl error 60: the CA is not trusted. curl error 77 (no system CA file) is a failure: nothing was verified.
      expect(message.startsWith('rcp error') || message.startsWith('curl error 60') ? '' : message).assertEqual('');
    });

    it(engineName + '_15_port_1_rejected', 0, async (): Promise<void> => {
      const request = new CylRequestBuilder().url('https://' + HOST + ':1/json').build();
      const outcome = await run(client.newCall(request));
      expect(outcome.error === undefined).assertFalse();
    });

    // libcurl maps every port (CURLOPT_CONNECT_TO). RCP rules carry a port (443, 80 and the URL's), so a redirect to
    // another explicit port uses system DNS, where api.cyl.test does not exist: the request must fail, not reach a
    // different server.
    it(engineName + '_16_redirect_to_another_port', 0, async (): Promise<void> => {
      const target = SECOND_BASE + '/json';
      const outcome = await run(client.newCall(get('/goto?url=' + encodeURIComponent(target))));
      if (mapsEveryPort) {
        const response = ok(outcome);
        expect(response.code).assertEqual(200);
        expect(response.url).assertEqual(target);
      } else {
        expect(outcome.error === undefined).assertFalse();
      }
    });
  });
}

/** Builder checks that need no network, and the backward-compatible `dnsRules`. */
export function requestBuilderTests(): void {
  describe('CylRequest builders', () => {
    it('builder_get_with_body_throws', 0, (): void => {
      expect(throws((): void => {
        new CylRequestBuilder().url(BASE).method('GET', CylRequestBody.create('x'));
      })).assertTrue();
    });

    it('builder_post_without_body_throws', 0, (): void => {
      expect(throws((): void => {
        new CylRequestBuilder().url(BASE).method('POST');
      })).assertTrue();
    });

    it('builder_invalid_header_throws', 0, (): void => {
      expect(throws((): void => {
        new CylRequestBuilder().url(BASE).header('bad name', 'x');
      })).assertTrue();
      expect(throws((): void => {
        new CylRequestBuilder().url(BASE).header('X-Test', 'a\r\nb');
      })).assertTrue();
    });

    it('builder_non_http_url_throws', 0, (): void => {
      expect(throws((): void => {
        new CylRequestBuilder().url('ftp://example.invalid/');
      })).assertTrue();
    });

    it('builder_without_url_throws', 0, (): void => {
      expect(throws((): void => {
        new CylRequestBuilder().build();
      })).assertTrue();
    });

    it('body_content_type_added_only_when_absent', 0, (): void => {
      const body = CylRequestBody.create('x', 'text/plain');
      const added = new CylRequestBuilder().url(BASE).post(body).build();
      expect(added.header('content-type')).assertEqual('text/plain');
      const own = new CylRequestBuilder().url(BASE).header('Content-Type', 'application/json').post(body).build();
      expect(own.header('Content-Type')).assertEqual('application/json');
    });

    it('new_builder_takes_the_content_type_of_the_new_body', 0, (): void => {
      const first = new CylRequestBuilder().url(BASE).post(CylRequestBody.create('a', 'text/plain')).build();
      expect(first.header('Content-Type')).assertEqual('text/plain');
      const second = first.newBuilder().post(CylRequestBody.create('{}', 'application/json')).build();
      expect(second.header('Content-Type')).assertEqual('application/json');
      // a Content-Type the request set itself stays
      const own = new CylRequestBuilder().url(BASE).header('Content-Type', 'text/csv')
        .post(CylRequestBody.create('a', 'text/plain')).build();
      const rebuilt = own.newBuilder().post(CylRequestBody.create('b', 'application/json')).build();
      expect(rebuilt.header('Content-Type')).assertEqual('text/csv');
      // and no body means no type from the old one
      expect(first.newBuilder().get().build().header('Content-Type') === undefined).assertTrue();
    });

    it('start_rejects_a_bad_host_mapping', 0, (): void => {
      const mappings: Record<string, string> = {};
      mappings['a.test'] = '1.2.3.4:8443';
      expect(throws((): void => {
        CylCronet.start({ hostMappings: mappings });
      })).assertTrue();
    });

    it('headers_are_case_insensitive_and_keep_repeats', 0, (): void => {
      const headers = CylHeaders.of('Set-Cookie', 'a=1', 'set-cookie', 'b=2', 'X-One', '1');
      expect(headers.values('SET-COOKIE').length).assertEqual(2);
      expect(headers.get('set-cookie')).assertEqual('b=2');
      expect(headers.size).assertEqual(3);
      expect(headers.names().length).assertEqual(2);
    });

    it('default_client_settings', 0, (): void => {
      const client = new CylHttpClient();
      expect(client.engine.name).assertEqual('RCP');
      expect(client.connectTimeoutMillis).assertEqual(10000);
      expect(client.callTimeoutMillis).assertEqual(0);
      expect(client.followRedirects).assertTrue();
    });

    it('dns_rules_default_port_is_443', 0, (): void => {
      const mappings: Record<string, string> = {};
      mappings['a.test'] = '1.2.3.4';
      const rules = CylCronet.dnsRules(mappings);
      expect(rules.length).assertEqual(1);
      expect(rules[0].port).assertEqual(443);
      expect(CylCronet.dnsRules(mappings, 18443)[0].port).assertEqual(18443);
    });
  });
}
