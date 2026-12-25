// Entry of the cyl_curl module's ohosTest. The builder checks run in RcpList.test.ets only.
import { describe, it, expect } from '@ohos/hypium';
import { fileIo } from '@kit.CoreFileKit';
import { connection } from '@kit.NetworkKit';
import {
  CylCall, CylHttpClient, CylHttpClientBuilder, CylNetworkEngine, CylRequest, CylRequestBody, CylRequestBuilder
} from 'cyl-curl-networking';
import { CylCurlEngine } from 'cyl-curl-networking-engine-curl';
import { engineTests } from './EngineTests';
import { CA_PEM, EMULATOR, LIVE, SERVER_IP, SLOW } from './VerifyConfig';

// The message of the failure, or '' for a response, and how long it took.
class Ended {
  message: string = '';
  millis: number = 0;
}

async function end(call: CylCall): Promise<Ended> {
  const ended = new Ended();
  const started = Date.now();
  try {
    await call.execute();
  } catch (e) {
    ended.message = (e as Error).message;
  }
  ended.millis = Date.now() - started;
  return ended;
}

function plainClient(readTimeoutMillis: number): CylHttpClient {
  const engine = new CylCurlEngine({ readTimeoutMillis: readTimeoutMillis });
  return new CylHttpClientBuilder().engine(engine).build();
}

// Three calls on one HTTP/2 server of stall.py: 'ok', a failure starting with `failure`, 'ok'.
async function failsOnceOnHttp2(port: number, cancel: boolean, failure: string): Promise<void> {
  if (SERVER_IP !== '127.0.0.1') {
    return;
  }
  const mappings: Record<string, string> = {};
  mappings['api.cyl.test'] = SERVER_IP;
  const engine = new CylCurlEngine({ hostMappings: mappings, caCertificatesPem: CA_PEM, readTimeoutMillis: 1000 });
  const client = new CylHttpClientBuilder().engine(engine).build();
  const request: CylRequest = new CylRequestBuilder().url('https://api.cyl.test:' + port + '/').build();
  expect((await client.newCall(request).execute()).body.string()).assertEqual('ok');
  const call = client.newCall(request);
  const pending = end(call);
  if (cancel) {
    setTimeout((): void => {
      call.cancel();
    }, 300);
  }
  const ended = await pending;
  expect(ended.message.startsWith(failure) ? '' : 'got: ' + ended.message).assertEqual('');
  expect((await client.newCall(request).execute()).body.string()).assertEqual('ok');
}

const uploadsOverCutConnections = async (address: string, route: string): Promise<void> => {
  const mappings: Record<string, string> = {};
  mappings['proxy.cyl.test'] = address;
  const engine = new CylCurlEngine({ hostMappings: mappings, caCertificatesPem: CA_PEM, readTimeoutMillis: 8000 });
  const client = new CylHttpClientBuilder().engine(engine).build();
  const base = 'https://proxy.cyl.test:18449/';
  await client.newCall(new CylRequestBuilder().url(base + 'probe-' + route).build()).execute();
  const data = 'x'.repeat(4000000);
  for (let round = 0; round < 40; round++) {
    const upload = new CylRequestBuilder().url(base + 'probe-cut-' + route + '-' + round)
      .post(CylRequestBody.create(data, 'text/plain')).build();
    const answer = (await client.newCall(upload).execute()).body.string();
    expect(answer).assertEqual('probe:retried:4000000:b125c9a74229a20076e418798b2067389b2150e389e5738e07fbf05afb4deef6');
  }
};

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

    // stall.py: 18447 accepts and never answers (a TLS handshake that never ends); 18448 is plain HTTP.
    it('libcurl_call_timeout_ends_a_stalled_tls_handshake', 0, async (): Promise<void> => {
      if (SERVER_IP !== '127.0.0.1') {
        return;
      }
      const client = plainClient(60000).newBuilder().callTimeout(300).build();
      const ended = await end(client.newCall(new CylRequestBuilder().url('https://127.0.0.1:18447/').build()));
      expect(ended.message).assertEqual('timeout');
      expect(ended.millis < 1500 ? 0 : ended.millis).assertEqual(0);
    });

    it('libcurl_cancel_ends_a_stalled_tls_handshake', 0, async (): Promise<void> => {
      if (SERVER_IP !== '127.0.0.1') {
        return;
      }
      const call = plainClient(60000).newCall(new CylRequestBuilder().url('https://127.0.0.1:18447/').build());
      const pending = end(call);
      setTimeout((): void => {
        call.cancel();
      }, 300);
      const ended = await pending;
      expect(ended.message).assertEqual('Canceled');
      expect(ended.millis < 1800 ? 0 : ended.millis).assertEqual(0);
    });

    it('libcurl_read_timeout_after_body_data_is_on_time', 0, async (): Promise<void> => {
      if (SERVER_IP !== '127.0.0.1') {
        return;
      }
      const request = new CylRequestBuilder().url('http://127.0.0.1:18448/stall').build();
      const ended = await end(plainClient(1000).newCall(request));
      expect(ended.message.startsWith('curl error 28') ? '' : 'got: ' + ended.message).assertEqual('');
      expect(ended.millis < 2500 ? 0 : ended.millis).assertEqual(0);
    });

    it('libcurl_read_timeout_of_a_post_to_a_silent_server_is_on_time', 0, async (): Promise<void> => {
      if (SERVER_IP !== '127.0.0.1') {
        return;
      }
      const request = new CylRequestBuilder().url('http://127.0.0.1:18448/silent')
        .post(CylRequestBody.create('x'.repeat(2048), 'text/plain')).build();
      const ended = await end(plainClient(1000).newCall(request));
      expect(ended.message.startsWith('curl error 28') ? '' : 'got: ' + ended.message).assertEqual('');
      expect(ended.millis < 2500 ? 0 : ended.millis).assertEqual(0);
    });

    it('libcurl_non_ascii_hosts_follow_uts46', 0, async (): Promise<void> => {
      if (SERVER_IP !== '127.0.0.1') {
        return;
      }
      const mappings: Record<string, string> = {};
      mappings['fa\u00df.test'] = SERVER_IP;
      const client = new CylHttpClientBuilder().engine(new CylCurlEngine({ hostMappings: mappings })).build();
      const url = 'http://\uff26\uff21\u00df\u3002TEST:18448/host';
      const response = await client.newCall(new CylRequestBuilder().url(url).build()).execute();
      expect(response.body.string()).assertEqual('xn--fa-hia.test:18448');
      const escaped = new CylRequestBuilder().url('http://fa%C3%9F.test:18448/host').build();
      expect((await client.newCall(escaped).execute()).body.string()).assertEqual('xn--fa-hia.test:18448');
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

    it('libcurl_hosts_that_map_to_url_delimiters_are_refused', 0, async (): Promise<void> => {
      const urls: string[] = [
        'http://attacker.test\uff0f.trusted.test/', 'http://trusted.test\uff20attacker.test/',
        'http://x.test\u2100.trusted.test/', 'http://trusted.test\\@attacker.test/', 'http:///trusted.test\\@attacker.test/',
        'http://a%2Fb.test/', 'http://a%40b.test/', 'http://a%5Cb.test/', 'http://127.0.0.1:18448\u0000@trusted.test:18448/secret'
      ];
      for (let i = 0; i < urls.length; i++) {
        const ended = await end(plainClient(5000).newCall(new CylRequestBuilder().url(urls[i]).build()));
        expect(ended.message.startsWith('invalid host') ? '' : urls[i] + ' got: ' + ended.message).assertEqual('');
      }
      let message = '';
      try {
        const mappings: Record<string, string> = {};
        mappings['x\uff1a80.test'] = '203.0.113.7';
        new CylCurlEngine({ hostMappings: mappings });
      } catch (e) {
        message = (e as Error).message;
      }
      expect(message.startsWith('invalid host') ? '' : 'got: ' + message).assertEqual('');
    });

    // The bridge hands curl C strings, so a NUL in any of them fails the request instead of cutting the string.
    it('libcurl_a_nul_in_a_header_value_fails_the_request', 0, async (): Promise<void> => {
      if (SERVER_IP !== '127.0.0.1') {
        return;
      }
      const request = new CylRequestBuilder().url('http://127.0.0.1:18448/conn').addHeader('X-A', 'a\u0000b').build();
      const ended = await end(plainClient(5000).newCall(request));
      expect(ended.message.indexOf('invalid arguments') >= 0 ? '' : 'got: ' + ended.message).assertEqual('');
    });

    it('libcurl_range_request_asks_for_no_compression', 0, async (): Promise<void> => {
      if (SERVER_IP !== '127.0.0.1') {
        return;
      }
      const request = new CylRequestBuilder().url('http://127.0.0.1:18448/encoding').addHeader('Range', 'bytes=0-1').build();
      expect((await plainClient(5000).newCall(request).execute()).body.string()).assertEqual('identity');
    });

    // Opt-in (CYL_TEST_LIVE=1): no CA is passed, so only the system CA file can make this succeed.
    it('libcurl_public_host_is_trusted_through_the_system_ca_file', 0, async (): Promise<void> => {
      if (!LIVE) {
        return;
      }
      const client = new CylHttpClientBuilder().engine(new CylCurlEngine()).build();
      const request = new CylRequestBuilder().url('https://www.cloudflare.com/cdn-cgi/trace').build();
      expect((await client.newCall(request).execute()).code).assertEqual(200);
    });

    // Opt-in (CYL_TEST_LIVE=1): there is no local HTTP/3 server, so this asks a public host that has one.
    it('libcurl_http3_to_a_public_host', 0, async (): Promise<void> => {
      if (!LIVE) {
        return;
      }
      // IPv4 only, as in the Android case: with an IPv6 address that leads nowhere libcurl settles on HTTP/2.
      const mappings: Record<string, string> = {};
      const addresses = await connection.getAddressesByName('www.cloudflare.com');
      for (const address of addresses) {
        if (address.family !== 2 && address.address.indexOf(':') < 0) {
          mappings['www.cloudflare.com'] = address.address;
        }
      }
      expect(mappings['www.cloudflare.com'] !== undefined).assertTrue();
      const engine = new CylCurlEngine({ hostMappings: mappings, http3: true });
      const client = new CylHttpClientBuilder().engine(engine).build();
      const request = new CylRequestBuilder().url('https://www.cloudflare.com/cdn-cgi/trace').build();
      // The second request takes the pooled handle.
      for (let i = 0; i < 2; i++) {
        const response = await client.newCall(request).execute();
        expect(response.protocol).assertEqual('h3');
        expect(response.body.string().indexOf('http=http/3') >= 0).assertTrue();
      }
    });

    // The behaviour changes of curl 8.24.0 that reach this engine (it has no proxy setting for the fourth).
    it('libcurl_login_in_the_url_is_kept_over_a_redirect_to_the_same_origin', 0, async (): Promise<void> => {
      if (SERVER_IP !== '127.0.0.1') {
        return;
      }
      const client = plainClient(5000);
      const sent = async (url: string): Promise<string> =>
        (await client.newCall(new CylRequestBuilder().url(url).build()).execute()).body.string();
      expect(await sent('http://u:p@127.0.0.1:18448/auth')).assertEqual('Basic dTpw');
      expect(await sent('http://u:p@127.0.0.1:18448/login')).assertEqual('Basic dTpw');
      // u@x and p:q, percent-encoded.
      expect(await sent('http://u%40x:p%3Aq@127.0.0.1:18448/login')).assertEqual('Basic dUB4OnA6cQ==');
      expect(await sent('http://u:p@127.0.0.1:18448/login-away')).assertEqual('');
      expect(await sent('http://u:p@127.0.0.1:18448/login-other')).assertEqual('Basic eDp5');
      expect(await sent('http://u:p@127.0.0.1:18448/login-one')).assertEqual('Basic eDp5');
      expect(await sent('http://u:p@127.0.0.1:18448/login-three')).assertEqual('Basic eDp5');
      // A tab in the user name.
      expect(await sent('http://a%09b:p@127.0.0.1:18448/login')).assertEqual('Basic YQliOnA=');
      const own = new CylRequestBuilder().url('http://u:p@127.0.0.1:18448/login').addHeader('Authorization', 'Token t').build();
      expect((await client.newCall(own).execute()).body.string()).assertEqual('Token t');
    });

    it('libcurl_slow_requests_leave_the_async_work_pool_free', 0, async (): Promise<void> => {
      if (SERVER_IP !== '127.0.0.1') {
        return;
      }
      const client = plainClient(60000);
      const calls: CylCall[] = [];
      const pending: Promise<Ended>[] = [];
      for (let i = 0; i < 20; i++) {
        calls.push(client.newCall(new CylRequestBuilder().url('http://127.0.0.1:18448/silent').build()));
        pending.push(end(calls[i]));
      }
      // Ends the slow calls also when the other work waits for one of them.
      setTimeout((): void => {
        calls.forEach((call: CylCall) => call.cancel());
      }, 3000);
      const started = Date.now();
      await fileIo.access('/data'); // async work of another module
      const millis = Date.now() - started;
      expect(millis < 1000 ? 0 : millis).assertEqual(0);
      await Promise.all(pending);
    });

    // 64 transfers run at once; the others wait without a thread. A waiting call that is cancelled, also by its
    // callTimeout, ends at once, and a waiting one runs when a running one ends.
    it('libcurl_calls_beyond_64_wait_and_can_be_cancelled', 0, async (): Promise<void> => {
      if (SERVER_IP !== '127.0.0.1') {
        return;
      }
      const client = plainClient(60000);
      const silent = new CylRequestBuilder().url('http://127.0.0.1:18448/silent').build();
      const quick = new CylRequestBuilder().url('http://127.0.0.1:18448/conn').build();
      const running: CylCall[] = [];
      const pending: Promise<Ended>[] = [];
      for (let i = 0; i < 64; i++) {
        running.push(client.newCall(silent));
        pending.push(end(running[i]));
      }
      const wait = (millis: number): Promise<void> => new Promise<void>((resolve: () => void): void => {
        setTimeout((): void => {
          resolve();
        }, millis);
      });
      // The server accepts 64 new connections slowly; a later call would look held back only for that reason.
      await wait(5000);
      const canceled = client.newCall(quick);
      const canceledEnd = end(canceled);
      const timedOutEnd = end(client.newBuilder().callTimeout(500).build().newCall(quick));
      let answered = false;
      const waiting = end(client.newCall(quick));
      waiting.then((): void => {
        answered = true;
      });
      setTimeout((): void => {
        canceled.cancel();
      }, 300);
      const first = await canceledEnd;
      const second = await timedOutEnd;
      await wait(3000); // Far longer than a call that runs needs for this answer.
      const answeredEarly = answered;
      running[0].cancel();
      const third = await waiting;
      running.forEach((call: CylCall) => call.cancel());
      await Promise.all(pending);
      expect(first.message).assertEqual('Canceled');
      expect(first.millis < 1300 ? 0 : first.millis).assertEqual(0);
      expect(second.message !== '').assertTrue();
      expect(second.millis < 1500 ? 0 : second.millis).assertEqual(0);
      expect(answeredEarly).assertFalse();
      expect(third.message).assertEqual('');
    });

    it('libcurl_failed_lookup_closes_the_pooled_connections', 0, async (): Promise<void> => {
      if (SERVER_IP !== '127.0.0.1') {
        return;
      }
      const client = plainClient(5000);
      const port = async (): Promise<string> =>
        (await client.newCall(new CylRequestBuilder().url('http://127.0.0.1:18448/conn').build()).execute()).body.string();
      const first = await port();
      expect(await port()).assertEqual(first);
      const failed = await end(client.newCall(new CylRequestBuilder().url('http://nope.cyl.invalid/').build()));
      expect(failed.message.startsWith('curl error') ? '' : 'got: ' + failed.message).assertEqual('');
      expect(await port() === first).assertFalse();
    });

    it('libcurl_gzip_answer_without_its_end_fails', 0, async (): Promise<void> => {
      if (SERVER_IP !== '127.0.0.1') {
        return;
      }
      const request = new CylRequestBuilder().url('http://127.0.0.1:18448/gzip-cut').build();
      const ended = await end(plainClient(5000).newCall(request));
      expect(ended.message.startsWith('curl error') ? '' : 'got: ' + ended.message).assertEqual('');
    });

    it('libcurl_goaway_with_an_error_fails_the_request', 0, async (): Promise<void> => {
      if (SERVER_IP !== '127.0.0.1') {
        return;
      }
      const mappings: Record<string, string> = {};
      mappings['api.cyl.test'] = SERVER_IP;
      const engine = new CylCurlEngine({ hostMappings: mappings, caCertificatesPem: CA_PEM, readTimeoutMillis: 3000 });
      const client = new CylHttpClientBuilder().engine(engine).build();
      const ended = await end(client.newCall(new CylRequestBuilder().url('https://api.cyl.test:18453/').build()));
      expect(ended.message.startsWith('curl error 92') ? '' : 'got: ' + ended.message).assertEqual('');
    });

    it('libcurl_mapping_key_with_a_capital_sigma_matches', 0, async (): Promise<void> => {
      if (SERVER_IP !== '127.0.0.1') {
        return;
      }
      const mappings: Record<string, string> = {};
      // toLowerCase makes this sigma the final form (no letter follows it), which the standard does not.
      mappings['\u0391\u03a3-1.test'] = SERVER_IP;
      const client = new CylHttpClientBuilder().engine(new CylCurlEngine({ hostMappings: mappings })).build();
      const url = 'http://\u0391\u03a3-1.test:18448/host';
      const response = await client.newCall(new CylRequestBuilder().url(url).build()).execute();
      expect(response.body.string()).assertEqual('xn---1-b9b6e.test:18448');
    });

    it('libcurl_two_requests_use_one_connection', 0, async (): Promise<void> => {
      if (SERVER_IP !== '127.0.0.1') {
        return;
      }
      const client = plainClient(5000);
      const request: CylRequest = new CylRequestBuilder().url('http://127.0.0.1:18448/conn').build();
      const first = (await client.newCall(request).execute()).body.string();
      const second = (await client.newCall(request).execute()).body.string();
      expect(second).assertEqual(first);
    });

    // 18449: TLS; the first connection dies at its second request, the next one handshakes 1.5 s late and answers
    // 'replaced' when that second request had arrived, so the answer shows that the connection was reused.
    it('libcurl_read_timeout_stops_while_a_dead_connection_is_replaced', 0, async (): Promise<void> => {
      if (SERVER_IP !== '127.0.0.1') {
        return;
      }
      const mappings: Record<string, string> = {};
      mappings['api.cyl.test'] = SERVER_IP;
      const engine = new CylCurlEngine({ hostMappings: mappings, caCertificatesPem: CA_PEM, readTimeoutMillis: 1000 });
      const client = new CylHttpClientBuilder().engine(engine).build();
      const request: CylRequest = new CylRequestBuilder().url('https://api.cyl.test:18449/').build();
      expect((await client.newCall(request).execute()).body.string()).assertEqual('ok');
      expect((await client.newCall(request).execute()).body.string()).assertEqual('replaced');
    });

    // After the test above, which must be the first on 18449. Another host name, so these take none of that test's
    // connections. 18449 drops each connection's second request, `/probe-cut…` while its body is still being sent. curl
    // reports a send error only in some rounds, so there are many. Through `hdc rport` the reset may not arrive as one,
    // so the second case connects to the computer the way the emulator does.
    it('libcurl_upload_cut_on_a_reused_connection_is_sent_again', 0, async (): Promise<void> => {
      if (SERVER_IP !== '127.0.0.1') {
        return;
      }
      await uploadsOverCutConnections(SERVER_IP, 'forwarded');
    });

    it('libcurl_upload_cut_without_port_forwarding_is_sent_again', 0, async (): Promise<void> => {
      // 10.0.2.2 is the computer only for an emulator.
      if (SERVER_IP !== '127.0.0.1' || !EMULATOR) {
        return;
      }
      await uploadsOverCutConnections('10.0.2.2', 'direct');
    });

    // Opt-in (CYL_TEST_SLOW=1, it takes two minutes): a handle idle for 118 s is closed, also when another one is taken.
    // Two handles are needed: with one, curl itself closes the old connection when the handle is used again.
    it('libcurl_handle_idle_for_two_minutes_is_closed', 0, async (): Promise<void> => {
      if (!SLOW || SERVER_IP !== '127.0.0.1') {
        return;
      }
      const client = plainClient(60000);
      const get = async (path: string): Promise<string> =>
        (await client.newCall(new CylRequestBuilder().url('http://127.0.0.1:18448/' + path).build()).execute()).body.string();
      const wait = (millis: number): Promise<void> => new Promise<void>((resolve: () => void): void => {
        setTimeout((): void => {
          resolve();
        }, millis);
      });
      const later = get('idle-slow');
      await wait(1000);
      expect(await get('idle-watched')).assertEqual('ok');
      expect(await later).assertEqual('ok');
      await wait(121000);
      expect(await get('idle-closed')).assertEqual('closed');
    });

    // stall.py, HTTP/2: each connection answers its first request; to every further one 18450 says nothing and 18451
    // resets the stream. The second call shows the reuse, the third needs a new connection. The pool outlives a test, so
    // each test has its own port (18452 is a second silent one): another test's connection would fail its first call.
    it('libcurl_call_after_a_silent_http2_connection_succeeds', 0, async (): Promise<void> => {
      await failsOnceOnHttp2(18450, false, 'curl error 28');
    });

    it('libcurl_call_after_a_canceled_call_on_a_silent_http2_connection_succeeds', 0, async (): Promise<void> => {
      await failsOnceOnHttp2(18452, true, 'Canceled');
    });

    it('libcurl_call_after_a_reset_http2_stream_succeeds', 0, async (): Promise<void> => {
      await failsOnceOnHttp2(18451, false, 'curl error 92');
    });

    // More slow calls than the async-work pool runs at once, so the last one is queued when it is canceled twice. A guard
    // against a second completion: on the x86_64 emulator the old bridge passed too (OpenHarmony answered napi_ok to
    // the second cancel but completed the work once).
    it('libcurl_cancel_twice_of_a_queued_call', 0, async (): Promise<void> => {
      const mappings: Record<string, string> = {};
      mappings['api.cyl.test'] = SERVER_IP;
      const engine = new CylCurlEngine({ hostMappings: mappings, caCertificatesPem: CA_PEM });
      const client = new CylHttpClientBuilder().engine(engine).build();
      const slow: CylRequest = new CylRequestBuilder().url('https://api.cyl.test:18443/slow').build();
      const calls: CylCall[] = [];
      const pending: Promise<Ended>[] = [];
      for (let i = 0; i < 100; i++) {
        const call = client.newCall(slow);
        calls.push(call);
        pending.push(end(call));
      }
      const queued = client.newCall(slow);
      const last = end(queued);
      queued.cancel();
      queued.cancel();
      expect((await last).message).assertEqual('Canceled');
      calls.forEach((call: CylCall) => {
        call.cancel();
        call.cancel();
      });
      for (let i = 0; i < pending.length; i++) {
        await pending[i];
      }
      // The process is still there and the engine still answers.
      const response = await client.newCall(
        new CylRequestBuilder().url('https://api.cyl.test:18443/json').build()).execute();
      expect(response.code).assertEqual(200);
    });
  });
}
