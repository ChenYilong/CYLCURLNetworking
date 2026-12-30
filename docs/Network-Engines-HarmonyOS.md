# HarmonyOS network engines / 鸿蒙网络引擎

> **Status / 状态：tested on x86_64 and arm64-v8a emulators; real devices never ran. / 在 x86_64 与 arm64-v8a 模拟器上测试通过；真机从未运行。**
> [EN] 2026-12-24, DevEco Studio on Windows, Mate 70 Pro emulator (API 21): `verify-harmonyos/run.sh` gave RCP 28/28 and
> libcurl 27/27 with libcurl 8.24.0; later the same day, with `CYL_TEST_LIVE=1`, libcurl 40/40. [CN] 2026-12-24 在 Windows 的 DevEco Studio 模拟器（API 21）上：RCP 28/28、libcurl 27/27（libcurl 8.24.0）；同日稍后带 `CYL_TEST_LIVE=1`：libcurl 40/40。

[EN] `CylHttpClient` is an OkHttp-style client (`CylHttpClientBuilder`, `newCall`, `execute`, `enqueue`, `cancel`) whose
network engine can be switched: RCP (default) or libcurl. It matches the Android `CYLHttpClient`
([Network-Engines-Android.md](Network-Engines-Android.md)) and the iOS `CYLNetworkEngine` ([Network-Engines.md](Network-Engines.md)).
Like Android, the optional engine is a separate package: the core HAR `cyl-curl-networking` holds the API and the RCP engine,
the HAR `cyl-curl-networking-engine-curl` holds the libcurl engine.
[CN] `CylHttpClient` 是 OkHttp 风格的客户端，底层网络引擎可切换：RCP（默认）或 libcurl；与 Android 的 `CYLHttpClient`、iOS 的
`CYLNetworkEngine` 对应。可选引擎是单独的包：核心 HAR `cyl-curl-networking` 含 API 与 RCP 引擎，HAR `cyl-curl-networking-engine-curl` 含 libcurl 引擎。

| | RCP (default / 默认) | libcurl | Cronet |
|:---|:---|:---|:---|
| HAR / package | `cyl_cronet` / `cyl-curl-networking` | `cyl_curl` / `cyl-curl-networking-engine-curl` | not available / 不可用 |
| Engine class / 引擎类 | `CylRcpEngine` | `CylCurlEngine` | none: there is no Cronet build for HarmonyOS ([cross-platform-feasibility.md](cross-platform-feasibility.md)) |
| Stack / 网络栈 | system Remote Communication Kit (`@kit.RemoteCommunicationKit`) | curl 8.24.0, OpenSSL 3.5.10, nghttp2 1.71.0, nghttp3, ngtcp2 through a Node-API module | |
| Protocols / 协议 | decided by RCP | HTTP/1.1, HTTP/2; HTTP/3 with `new CylCurlEngine({ http3: true })` | |
| HTTPDNS | `CylRcpEngineOptions.hostMappings`: ports 443, 80 and the URL's port (a redirect to another explicit port uses system DNS) | `CylCurlEngineOptions.hostMappings`: every port and every redirect (`CURLOPT_CONNECT_TO`, as on Android) | |
| Trusted CAs / 信任的 CA | system, or `caCertificatesPem` | `caCertificatesPem`, else the system CA file `/etc/ssl/certs/cacert.pem` (an HTTPS request with it succeeded on an x86_64 emulator, 2026-12-24); user-installed CAs are never trusted, as on Android | |
| Sessions / 会话 | one `rcp.Session` per engine (an app can hold about 16): share the engine, `close()` it when done | a pool of libcurl handles that keeps connections (below) | |
| Read timeout / 读超时 | RCP's own | `CylCurlEngineOptions.readTimeoutMillis`, default 60 s, 0 off | |
| Prebuilt binary / 预编译库 | none | `Binaries/harmonyos/libcurl`: committed (not run on a real device), rebuild with `scripts/build-libcurl-harmonyos.sh` | |

[EN] The NetworkKit `http` engine (`@kit.NetworkKit`) is left out on purpose: it is a second system stack with nothing RCP
lacks, and it cannot map a host to an IP per request. A later change can add it.
[CN] 有意不做 NetworkKit（`@kit.NetworkKit`）的 http 引擎：它是第二套系统网络栈，没有 RCP 缺少的能力，也不能按请求把域名映射到 IP；以后可单独增加。

[EN] HTTPDNS: the libcurl engine maps a host on every port and after every redirect, the same rule as the Android libcurl
engine (PR #24). RCP rules carry a port, so `CylRcpEngine` adds rules for 443, 80 and the URL's port: an http to https
redirect stays mapped, a redirect to another explicit port resolves through system DNS (test case 16 checks both).
All timeouts are in milliseconds (ArkTS has no `TimeUnit`).
[CN] HTTPDNS：libcurl 引擎对所有端口与重定向生效（与 Android 相同）；RCP 规则带端口，因此为 443、80 与 URL 端口生成规则，跳到其他端口时走系统 DNS（用例 16 验证）。所有超时单位为毫秒。

## Usage / 用法

```ts
import { CylHttpClient, CylHttpClientBuilder, CylRequestBody, CylRequestBuilder, CylRcpEngine } from 'cyl-curl-networking';
import { CylCurlEngine } from 'cyl-curl-networking-engine-curl';   // optional HAR

const client = new CylHttpClient();                                  // RCP
const curl = client.newBuilder().engine(new CylCurlEngine()).build(); // switch to libcurl, other settings kept
const mapped = new CylHttpClientBuilder()
  .engine(new CylRcpEngine({ hostMappings: { 'api.example.com': '203.0.113.10' } }))   // HTTPDNS result
  .connectTimeout(5000).callTimeout(20000).build();

const request = new CylRequestBuilder()
  .url('https://api.example.com/api')
  .header('Accept', 'application/json')
  .post(CylRequestBody.create('{"a":1}', 'application/json'))
  .build();

const response = await mapped.newCall(request).execute();   // rejects with CylIOException
console.info(`${response.engine} ${response.code} ${response.body.string()}`);
```

[EN] ArkTS has no nested classes, so the builders are top-level classes: `CylHttpClientBuilder`, `CylRequestBuilder`,
`CylHeadersBuilder`. `CylRequestBody.create(content, contentType?)` takes a string (UTF-8) or an `ArrayBuffer`.
`CylRequestBuilder.delete(body?)` is the OkHttp-style name; if the ArkTS compiler rejects it, rename it to `deleteMethod`.
[CN] ArkTS 不支持嵌套类，所以 Builder 是顶层类。`delete` 若被编译器拒绝，改名为 `deleteMethod`。

## Behaviour / 行为

- [EN] The body is read in full before `execute` resolves or `onResponse` runs; there is no streaming.
  [CN] 响应体读完才返回，不支持流式。
- [EN] gzip or deflate bodies arrive decoded and `Content-Encoding` / `Content-Length` are removed (as OkHttp does).
  [CN] gzip / deflate 已解压，并去掉 `Content-Encoding`、`Content-Length`。
- [EN] Errors are `CylIOException` (`code` is the engine's code, 0 if none): `Canceled` after `cancel()`, `timeout` after
  `callTimeout`, `rcp error <code>: <message>`, `curl error <code>: <message>` (60: untrusted certificate). A second `execute`
  rejects with `Error('Already Executed')`. HTTP error statuses resolve, they do not reject.
  [CN] 错误为 `CylIOException`；HTTP 404、503 等正常 resolve，不 reject。
- [EN] `response.protocol` is `http/1.0`, `http/1.1`, `h2`, `h3` (libcurl only with `http3`) or empty when the engine cannot
  tell. `response.message` is the status line's reason phrase, empty over HTTP/2 and HTTP/3.
  [CN] `response.protocol` 为 `http/1.0`、`http/1.1`、`h2`、`h3`（libcurl 需开启 `http3`），引擎无法判断时为空。
  `response.message` 是状态行的原因短语，HTTP/2 与 HTTP/3 下为空。
- [EN] libcurl: `http3 = true` races QUIC against TCP. Where the host has an IPv6 address that the network cannot reach,
  the request can end up on HTTP/2: on an x86_64 emulator libcurl 8.24.0 did so for a dual-stack public host and used
  HTTP/3 once the host was mapped to its IPv4 address (`hostMappings`).
  [CN] libcurl：`http3 = true` 时 QUIC 与 TCP 竞速：若主机的 IPv6 地址在当前网络不可达，请求可能落到 HTTP/2；在 x86_64
  模拟器上 libcurl 8.24.0 对一个双栈公网主机即如此，映射到其 IPv4 地址（`hostMappings`）后使用 HTTP/3。
- [EN] libcurl: Cancel and `callTimeout` take effect within about a second at any stage, DNS, connect and TLS handshake
  included: each transfer is driven by its own `curl_multi` loop, which `cancel` wakes.
  A request still queued for a thread is taken out of the queue at once. A DNS lookup that hangs is left behind in its
  thread (`CURLMOPT_QUICK_EXIT`), so it cannot hold up cancel or a timeout.
  [CN] libcurl：取消与 `callTimeout` 在任何阶段（含 DNS、TCP 连接与 TLS 握手）约 1 秒内生效：每个请求由自己的 `curl_multi` 循环驱动，`cancel` 会唤醒它。仍在排队的请求立即移出队列。卡住的 DNS 查询会留在其线程中。
- [EN] libcurl: a login in the request URL is sent, and is kept over redirects to the same origin (not to another one).
  An `Authorization` header of the request wins, and so does a login that a `Location` names itself.
  [CN] libcurl：请求 URL 里的账号密码会发送，并在同源重定向后保留（跨源不带）。请求自带的 `Authorization` 头优先，`Location`
  里自带的账号密码也优先。
- [EN] libcurl: an upload whose reused connection is reset while the body is being sent is sent once more on a new one, when
  no byte of an answer came, no redirect was followed and more than 64 KiB of the body had still to be sent. libcurl itself sends a request
  again, a POST too, when a reused connection closes before any byte of an answer, also after the whole body arrived.
  [CN] libcurl：复用连接在发送请求体时被重置的上传，会在新连接上再发一次；条件是没有收到任何响应字节、没有跟随过重定向、请求体
  还有 64 KiB 以上没有发出。libcurl 本身在复用连接于收到任何响应字节前关闭时会重发请求（POST 也会），即使请求体已完整到达。
- [EN] libcurl: a gzip answer that ends early and an HTTP/2 GOAWAY with an error code fail the request. The engine has no
  proxy setting and does not read the system proxy; libcurl itself still reads the process's `http_proxy`,
  `https_proxy` and `all_proxy` variables if something sets them, and a refused `CONNECT` is untested.
  [CN] libcurl：不完整的 gzip 响应、带错误码的 HTTP/2 GOAWAY 都会使请求失败。引擎没有代理设置，也不读取系统代理；但如果进程里设置了
  `http_proxy`、`https_proxy`、`all_proxy` 环境变量，libcurl 仍会读取；`CONNECT` 被拒绝的情况未测试。
- [EN] libcurl read timeout: once connected (also after a redirect), a transfer that sends and receives nothing for
  `readTimeoutMillis` (default 60000, 0 off) fails with `curl error 28`. Before that the connect timeout applies.
  It applies also when `callTimeout` is longer or 0.
  [CN] libcurl 读超时：连接就绪后（重定向后同样），这么久内没有发送或接收任何数据即以 `curl error 28` 失败；默认 60000 毫秒，0 为不限。建立连接阶段由连接超时约束。
- [EN] The libcurl engine percent-encodes what a URL cannot hold (as the Android engine does) and turns a non-ASCII host,
  in the URL and in `hostMappings`, into punycode: NFKC, lower case and the ideographic full stop as a label separator,
  `ß` kept. This matches UTS #46 nontransitional (the Android engine) for the usual spellings, not the whole mapping table.
  [CN] libcurl 引擎对 URL 中不允许的字符做百分号编码，URL 与 `hostMappings` 中的非 ASCII 域名转为 punycode（NFKC、小写、句号 `。` 分隔标签、保留 `ß`），常见写法与 Android 引擎一致，并非完整映射表。
- [EN] Refused with `invalid host`: a backslash in a URL's authority, an empty host (`http:///name`), a space or control character in the authority, and a host that
  the mapping (non-ASCII) or percent-decoding turns into an empty label or into something with a URL delimiter, a space
  or a control character (`U+FF0F` becomes `/`, `U+FF20` `@`, `%2F` `/`).
  [CN] 以下情况报 `invalid host`：URL 权限部分含反斜杠；主机名为空（`http:///name`）；权限部分含空格或控制字符；主机名经映射（非 ASCII）或百分号解码后出现空标签、
  URL 分隔符、空格或控制字符（`U+FF0F` 变为 `/`，`U+FF20` 变为 `@`，`%2F` 变为 `/`）。
- [EN] Connections: a pool of at most 8 idle handles with at most 5 open connections each, as on Android; one idle for
  more than 118 s is closed by the next request. A failed or cancelled request (also a failed DNS lookup) leaves its
  handle in the pool with its connections and DNS cache cleared, so the next request connects anew; a handle whose DNS
  lookup had not finished, also after a redirect, is closed. Up to 64 resolver threads per handle.
  [CN] 连接复用：与 Android 相同，最多 8 个空闲 handle，每个最多 5 条连接；空闲超过 118 秒的由下一个请求关闭。请求失败或取消（含 DNS 查询失败）后 handle 仍留在池中，但清空其连接与 DNS 缓存，下一个请求重新建连；DNS 查询尚未完成
  （重定向后同样）的 handle 会被关闭。每个 handle 最多 64 个解析线程。
- [EN] A response body or header block of 2 GiB or more fails the request.
  [CN] 响应体或响应头达到 2 GiB 时请求失败。
- [EN] Not tested: a response of 2 GiB, a failed `ArrayBuffer`, and on HarmonyOS a DNS lookup that hangs
  (also a handle closed during one; `host-check.sh` runs that on the host only, see Verification). That a failed lookup closes the pooled connections is tested.
  [CN] 未测试：2 GiB 响应、`ArrayBuffer` 创建失败，以及 HarmonyOS 上卡住的 DNS 查询（含查询中关闭 handle；仅由 `host-check.sh` 在主机上测试，见“验证”）。查询失败后关闭池中连接已有测试。
- [EN] Each libcurl request runs on a thread of its own, not on the runtime's shared async-work pool, so slow requests do
  not delay other modules' async work. At most 64 run
  at once, as with OkHttp; the others wait without a thread, and one that is cancelled while it waits ends at once.
  [CN] 每个 libcurl 请求在自己的线程上执行，不占用运行时共享的异步线程池，慢请求不会拖慢其他模块的异步任务；最多同时执行 64 个（与 OkHttp 相同），
  其余不占线程地排队，排队中被取消的请求立即结束。
- [EN] RCP sends its own default `User-Agent`; `CylCronet` sets `options.userAgent`. Set a `User-Agent` header on the
  request if the server needs one value for both.
  [CN] RCP 引擎使用 RCP 默认 `User-Agent`；需要统一时在请求上设置该请求头。
- [EN] RCP decodes gzip bodies itself (`CylRcpEngine` then removes `Content-Encoding`): case 7 passed on an x86_64 emulator
  (2026-12-24). If a system version stops decoding, turn decoding on in the RCP configuration.
  [CN] RCP 会自行解压 gzip：用例 7 于 2026-12-24 在 x86_64 模拟器通过；若某系统版本不再解压，应在 RCP 配置中打开解压。

## Installing the two HARs / 安装两个 HAR

[EN] `cyl-curl-networking-engine-curl` depends on `cyl-curl-networking` by version, and both must come from the same release.
Releases attach the libcurl HAR only on request (`CYL_RELEASE_CURL_HAR=1`), because it has never run on a real device; otherwise
build it with `scripts/verify-harmonyos/run.sh`. With both files in `libs/`, add them to the module's `oh-package.json5` and
point the engine's dependency at the local file in the project's `oh-package.json5`:
[CN] 引擎 HAR 按版本号依赖核心 HAR，两者须来自同一版本。发布时仅在指定时附带 libcurl HAR（从未在真机上运行过）。
两个文件放在 `libs/` 时，在模块的 `oh-package.json5` 中添加二者，并在工程级 `oh-package.json5` 中用 `overrides` 指向本地文件：

```json5
// entry/oh-package.json5
"dependencies": {
  "cyl-curl-networking": "file:../libs/cyl-curl-networking-<version>.har",
  "cyl-curl-networking-engine-curl": "file:../libs/cyl-curl-networking-engine-curl-<version>.har"
}
// oh-package.json5 (project / 工程级)
"overrides": { "cyl-curl-networking": "file:./libs/cyl-curl-networking-<version>.har" }
```

[EN] The engine needs the classes of release 1.101.2 or later; the 0.3.0 core HAR does not have them. These two `file:` lines
have not been run against released files.
[CN] 引擎需要 1.101.2 及之后版本的类；0.3.0 的核心 HAR 没有。上述写法尚未用已发布文件验证。

## libcurl binary / libcurl 二进制

[EN] `scripts/build-libcurl-harmonyos.sh` builds `Binaries/harmonyos/libcurl/<abi>/libcylcurl.so` (`arm64-v8a`, `x86_64`)
and the headers from the same curl and libraries as Android (curl 8.24.0, OpenSSL 3.5.10, nghttp2 1.71.0, nghttp3 1.20.0, ngtcp2 1.27.0; only `http` and `https`), with the OpenHarmony NDK (zlib from its sysroot).
OpenSSL 3.5.10 leaves CVE-2026-120664 and CVE-2026-95690 open: they are fixed in 3.5.11, which had no tag on 2026-12-24.
The Node-API bridge `packages/harmonyos/cyl_curl/src/main/cpp/cyl_curl_napi.cpp` is compiled by DevEco's CMake step. The
committed binaries were built on Windows from a clean work dir (2026-12-25), with no local path recorded; licence texts are in
`Binaries/harmonyos/libcurl/licenses` and, for the HAR, `packages/harmonyos/cyl_curl/third-party-licenses` (nghttp3 and ngtcp2,
both MIT, are linked in for HTTP/3). Both passed the engine tests on an emulator (`x86_64` 2026-12-25, `arm64-v8a` 2026-12-28; HTTP/3 to a public host did not run on `arm64-v8a`; on `x86_64` on 2026-12-30 all 47 libcurl cases passed with `CYL_TEST_SLOW=1 CYL_TEST_LIVE=1`, the HTTP/3 and two-minute cases included); no real device has run them.
Build command: `OHOS_NDK_HOME=<DevEco>/sdk/default/openharmony/native scripts/build-libcurl-harmonyos.sh <work dir>`.
[CN] OpenSSL 3.5.10 尚未修复 CVE-2026-120664 与 CVE-2026-95690：修复在 3.5.11，2026-12-24 时还没有该标签。二进制由 OpenHarmony NDK 构建，Node-API 桥由 DevEco 的 CMake 步骤编译；已提交的二进制在 Windows 上从空目录构建（2026-12-25），不含本机路径；HTTP/3 链入了 nghttp3 与 ngtcp2（均为 MIT），其许可证随 HAR 发布；两者均在模拟器上通过引擎测试（`x86_64` 2026-12-25，`arm64-v8a` 2026-12-28；`arm64-v8a` 上未跑公网主机 HTTP/3 用例；2026-12-30 在 `x86_64` 上开启 `CYL_TEST_SLOW=1 CYL_TEST_LIVE=1`，libcurl 47 个用例全部通过，含 HTTP/3 与两分钟空闲用例）；均未在真机上运行。
构建命令：`OHOS_NDK_HOME=<DevEco>/sdk/default/openharmony/native scripts/build-libcurl-harmonyos.sh <工作目录>`。

### Building on Windows / 在 Windows 上构建

[EN] The script runs in Git Bash once the tools below exist. They stay on the build machine and are not committed.
[CN] 脚本在 Git Bash 中运行，需先备好下列工具；它们只放在构建机上，不提交。

- The DevEco SDK path has spaces: make a junction without them
  (`MSYS2_ARG_CONV_EXCL='*' cmd /c mklink /J 'C:\t\ohsdk' '<DevEco>\sdk\default\openharmony\native'`)
  and set `OHOS_NDK_HOME=/c/t/ohsdk`. Keep the work dir short, for example `/c/t/ohc`. / SDK 路径含空格，用目录联接绕开。
- `cmake` and `ninja`: add `$OHOS_NDK_HOME/build-tools/cmake/bin` to `PATH` and set `CMAKE_GENERATOR=Ninja`.
- A folder first on `PATH` with two scripts (`chmod +x`) / `PATH` 最前面放两个脚本：
  - `make`: `#!/bin/sh` and `exec "<Android NDK>/prebuilt/windows-x86_64/bin/make.exe" SHELL=sh "$@"`
  - `getconf`: `#!/bin/sh` and `echo <number of jobs>` (the script falls back to `nproc` without it / 没有也可，脚本改用 `nproc`)
- Git for Windows' perl lacks three modules OpenSSL's Configure loads. Put these files in a folder, set `PERL5LIB` to it and
  `MSYS2_ENV_CONV_EXCL=PERL5LIB` (else the native make rewrites the path). / Git 自带的 perl 缺三个模块：

```perl
# Locale/Maketext/Simple.pm
package Locale::Maketext::Simple;
sub import { my $caller = caller; no strict 'refs'; *{"${caller}::loc"} = sub { my $s = shift; my @a = @_; $s =~ s/%(\d+)/defined $a[$1-1] ? $a[$1-1] : ''/ge; $s }; }
1;

# ExtUtils/MakeMaker.pm (IPC::Cmd only calls MM->maybe_command)
package MM;
sub maybe_command { my (undef, $f) = @_; for my $p ($f, "$f.exe") { return $p if -x $p && !-d $p } return undef; }
package ExtUtils::MakeMaker;
our $VERSION = '7.70';
1;

# Pod/Usage.pm (only for configdata.pm --help)
package Pod::Usage;
use Exporter "import"; our @EXPORT = ("pod2usage"); sub pod2usage { exit 0 }
1;
```

## Verification / 验证

Static checks that ran on Linux (`scripts/verify-harmonyos/host-check.sh`; proves internal consistency only, the shims for the
RCP, ArkTS and hypium types are written from memory) / 已在 Linux 运行的静态检查：

- [x] ArkTS sources type-checked as TypeScript against the shims (`tsc`, strict). / 以 TypeScript 严格模式对照 shim 类型检查通过。
- [x] ArkTS rule grep (no `any`, `unknown`, `var`, `for..in`, `@ts-`, object spread, destructuring, `function` expressions,
  `globalThis`). / ArkTS 规则 grep 通过。
- [x] `cyl_curl_napi.cpp` built with `-Wall -Wextra -Werror` against Node-API and the host libcurl, and run through
  `create` / `perform` / `cancel` against `scripts/verify-ios/server.py`: GET, POST digest, redirects on and off, gzip, 404 and
  503, cancel, untrusted CA (curl 60), refused port (curl 7), and a redirect to a second server on another port that
  stays on the mapping (`CURLOPT_CONNECT_TO`), and a 307 of a PUT that keeps its method: 12/12 (2026-12-21, macOS, Node 22, host libcurl 8.7.1). / 在 Node.js 上真实加载并执行，12/12（含 307 跳转保留 PUT 方法）。
- [x] `.json5` files valid; `bash -n` and shellcheck for the new scripts. / JSON5 与 shell 检查通过。

Device run / 设备运行（2026-12-24，Windows，x86_64 emulator）：

- [x] `scripts/verify-harmonyos/run.sh` (package build) and `run.sh <target>` (RCP 28, libcurl 27): the committed file from an
  LF checkout, with `DEVECO`, `PYTHON`, `TMPDIR` and `MSYS2_ARG_CONV_EXCL=/CN=` set, and Python also on `PATH` as
  `python3` for `make-cert.sh`. Both modules `Failure: 0, Error: 0`, no `LEAK`. / 提交的脚本原样运行，只设置环境变量。
- The same run on a Mac is not planned (2026-12-24): HarmonyOS is tested on Windows, and the emulator cannot be started headless on the Mac. / 不计划在 Mac 上复跑（2026-12-24）：鸿蒙在 Windows 上测试，Mac 上无法无界面启动模拟器。
- [x] `build-libcurl-harmonyos.sh` built both ABIs from clean on Windows; the libcurl suite passed 27/27 against that `x86_64`
  binary. / 两个 ABI 从空目录构建成功，`x86_64` 二进制通过 libcurl 用例 27/27。
- [x] `host-check.sh` step 3 (`curl-addon-test.mjs`, with the queued cancel and read timeout cases) passed 14/14 in CI on
  Ubuntu with the runner's own libcurl; the Windows machine has no host C++ toolchain and ran steps 1 and 2.
  / 第 3 步在 CI 的 Ubuntu 上用系统自带 libcurl 通过 14/14。
- [x] A hanging DNS lookup on the host (`host-check.sh` step 3 on Linux with libcurl 8.20 or later, `host/slow_dns.c`
  preloaded): cancel and the connect timeout end the request while the lookup still hangs, its handle is closed without
  waiting for it, and a later request succeeds. It runs the bridge's C++ on Node.js, not on HarmonyOS. Passed in CI run 51721824238.
  / 主机上的卡住 DNS 查询（Linux、libcurl 8.20 及以上）：查询仍卡住时，取消与连接超时能结束请求，关闭 handle 不等待该查询，之后的请求成功。
  运行的是桥接层 C++ 加 Node.js，不是 HarmonyOS。已在 CI 运行 51721824238 中通过。
- [x] With the libraries that have HTTP/3 (2026-12-25, x86_64 emulator, `CYL_TEST_LIVE=1 CYL_TEST_SLOW=1`): RCP 28, libcurl 47,
  no failures, including HTTP/3 to a public host mapped to its IPv4 address.
  / 带 HTTP/3 的库（2026-12-25，x86_64 模拟器）：RCP 28、libcurl 47 项全部通过，含映射到 IPv4 地址的公网主机 HTTP/3 用例。
- [ ] A real device (arm64-v8a). / 真机。
