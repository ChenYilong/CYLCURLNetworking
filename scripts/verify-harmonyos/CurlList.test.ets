// Unverified: written without DevEco Studio (2026-12-18).
// Entry of the cyl_curl module's ohosTest. The builder checks run in RcpList.test.ets only.
import { CylNetworkEngine } from 'cyl-curl-networking';
import { CylCurlEngine } from 'cyl-curl-networking-engine-curl';
import { engineTests } from './EngineTests';

export default function curlListTest(): void {
  engineTests('libcurl', (hostMappings: Record<string, string>, caPem: string | undefined): CylNetworkEngine => {
    return new CylCurlEngine({ hostMappings: hostMappings, caCertificatesPem: caPem });
  }, true);
}
