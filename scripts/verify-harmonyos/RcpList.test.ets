// Unverified: written without DevEco Studio (2026-12-18).
// Entry of the cyl_cronet module's ohosTest. run.sh copies this and EngineTests.ets next to VerifyConfig.ets.
import { CylNetworkEngine, CylRcpEngine } from 'cyl-curl-networking';
import { engineTests, requestBuilderTests } from './EngineTests';

export default function rcpListTest(): void {
  requestBuilderTests();
  engineTests('RCP', (hostMappings: Record<string, string>, caPem: string | undefined): CylNetworkEngine => {
    return new CylRcpEngine({ hostMappings: hostMappings, caCertificatesPem: caPem });
  }, false);
}
