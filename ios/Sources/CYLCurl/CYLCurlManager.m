// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL. See LICENSE-EMASCurl.
//
//  MultiCurlManager.m
//  CYLCurl
//
//  Created by xuyecan on 2024/12/9.
//

#import "CYLCurlManager.h"
#import "CYLCurlLogger.h"
#import <pthread.h>

#pragma mark - Share Handle Locking

// 为 share handle 提供线程安全的锁机制
static pthread_mutex_t s_shareMutexes[CURL_LOCK_DATA_LAST];
static dispatch_once_t s_shareMutexOnce;

static void initShareMutexes(void) {
    dispatch_once(&s_shareMutexOnce, ^{
        for (int i = 0; i < CURL_LOCK_DATA_LAST; i++) {
            pthread_mutex_init(&s_shareMutexes[i], NULL);
        }
    });
}

static void shareLockCallback(CURL *handle, curl_lock_data data, curl_lock_access access, void *userptr) {
    (void)handle;
    (void)access;
    (void)userptr;
    pthread_mutex_lock(&s_shareMutexes[data]);
}

static void shareUnlockCallback(CURL *handle, curl_lock_data data, void *userptr) {
    (void)handle;
    (void)userptr;
    pthread_mutex_unlock(&s_shareMutexes[data]);
}

#pragma mark - CYLCurlMetricsData

@implementation CYLCurlMetricsData
@end

static NSString * const CYLCurlErrorCodeKey = @"CYLCurlErrorCodeKey";

#pragma mark - CURLcode to NSURLError Conversion

// 将 CURLcode 转换为 NSURLErrorDomain 的错误码
// 返回 NSNotFound 表示无法映射，保持原样
static NSInteger convertCurlCodeToNSURLErrorCode(CURLcode curlCode) {
    switch (curlCode) {
        case CURLE_UNSUPPORTED_PROTOCOL:      return NSURLErrorUnsupportedURL;                  // 1 → -1002
        case CURLE_URL_MALFORMAT:             return NSURLErrorBadURL;                           // 3 → -1000
        case CURLE_COULDNT_RESOLVE_PROXY:     return NSURLErrorDNSLookupFailed;                  // 5 → -1006
        case CURLE_COULDNT_RESOLVE_HOST:      return NSURLErrorDNSLookupFailed;                  // 6 → -1006
        case CURLE_COULDNT_CONNECT:           return NSURLErrorCannotConnectToHost;              // 7 → -1004
        case CURLE_WEIRD_SERVER_REPLY:        return NSURLErrorBadServerResponse;                // 8 → -1011
        case CURLE_HTTP2:                     return NSURLErrorBadServerResponse;                // 16 → -1011
        case CURLE_PARTIAL_FILE:              return NSURLErrorNetworkConnectionLost;            // 18 → -1005
        case CURLE_OPERATION_TIMEDOUT:        return NSURLErrorTimedOut;                         // 28 → -1001
        case CURLE_SSL_CONNECT_ERROR:         return NSURLErrorSecureConnectionFailed;           // 35 → -1200
        case CURLE_ABORTED_BY_CALLBACK:       return NSURLErrorCancelled;                        // 42 → -999
        case CURLE_TOO_MANY_REDIRECTS:        return NSURLErrorHTTPTooManyRedirects;             // 47 → -1007
        case CURLE_GOT_NOTHING:               return NSURLErrorZeroByteResource;                 // 52 → -1014
        case CURLE_SEND_ERROR:                return NSURLErrorNetworkConnectionLost;            // 55 → -1005
        case CURLE_RECV_ERROR:                return NSURLErrorNetworkConnectionLost;            // 56 → -1005
        case CURLE_SSL_CERTPROBLEM:           return NSURLErrorClientCertificateRejected;        // 58 → -1205
        case CURLE_PEER_FAILED_VERIFICATION:  return NSURLErrorServerCertificateUntrusted;       // 60 → -1202
        case CURLE_BAD_CONTENT_ENCODING:      return NSURLErrorCannotDecodeContentData;          // 61 → -1016
        case CURLE_FILESIZE_EXCEEDED:         return NSURLErrorDataLengthExceedsMaximum;         // 63 → -1103
        case CURLE_LOGIN_DENIED:              return NSURLErrorUserAuthenticationRequired;        // 67 → -1013
        case CURLE_SSL_PINNEDPUBKEYNOTMATCH:  return NSURLErrorServerCertificateUntrusted;       // 90 → -1202
        case CURLE_SSL_INVALIDCERTSTATUS:     return NSURLErrorServerCertificateUntrusted;       // 91 → -1202
        case CURLE_HTTP2_STREAM:              return NSURLErrorBadServerResponse;                // 92 → -1011
        case CURLE_HTTP3:                     return NSURLErrorBadServerResponse;                // 95 → -1011
        default:                              return NSNotFound;
    }
}

#pragma mark - CYLCurlRequest

@interface CYLCurlRequest : NSObject

@property (nonatomic, assign) CURL *easy;
@property (nonatomic, copy) void (^ _Nullable completion)(BOOL, NSError *, CYLCurlMetricsData *);

@end

@implementation CYLCurlRequest
@end

@interface CYLCurlManager () {
    CURLM *_multiHandle;
    CURLSH *_shareHandle;
    NSThread *_networkThread;
    NSCondition *_condition;
    NSMutableDictionary<NSNumber *, CYLCurlRequest *> *_requestsByHandle;
    NSMutableArray<CYLCurlRequest *> *_pendingAddQueue;
}

@end

@implementation CYLCurlManager

+ (instancetype)sharedInstance {
    static CYLCurlManager *manager;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        manager = [[CYLCurlManager alloc] initPrivate];
    });
    return manager;
}

- (instancetype)initPrivate {
    self = [super init];
    if (self) {
        CYL_LOG_INFO(@"EC-Manager", @"Initializing CYLCurlManager");

        curl_global_init(CURL_GLOBAL_ALL);

        _multiHandle = curl_multi_init();
        if (!_multiHandle) {
            CYL_LOG_ERROR(@"EC-Manager", @"Failed to initialize curl multi handle");
            return nil;
        }

        // // 限制单连接的最大并发 stream 数
        curl_multi_setopt(_multiHandle, CURLMOPT_MAX_CONCURRENT_STREAMS, 32);

        // cookie手动管理，所以这里不共享
        // 如果有需求，需要做实例隔离，整个架构要重新设计
        _shareHandle = curl_share_init();
        if (!_shareHandle) {
            CYL_LOG_ERROR(@"EC-Manager", @"Failed to initialize curl share handle");
            curl_multi_cleanup(_multiHandle);
            return nil;
        }

        // 配置 share handle 的锁回调，确保多线程安全访问共享数据
        initShareMutexes();
        curl_share_setopt(_shareHandle, CURLSHOPT_LOCKFUNC, shareLockCallback);
        curl_share_setopt(_shareHandle, CURLSHOPT_UNLOCKFUNC, shareUnlockCallback);

        curl_share_setopt(_shareHandle, CURLSHOPT_SHARE, CURL_LOCK_DATA_DNS);
        curl_share_setopt(_shareHandle, CURLSHOPT_SHARE, CURL_LOCK_DATA_SSL_SESSION);
        curl_share_setopt(_shareHandle, CURLSHOPT_SHARE, CURL_LOCK_DATA_CONNECT);

        CYL_LOG_DEBUG(@"EC-Manager", @"Configured share handle for DNS, SSL sessions, and connections");

        _requestsByHandle = [NSMutableDictionary dictionary];
        _pendingAddQueue = [NSMutableArray array];

        _condition = [[NSCondition alloc] init];
        _networkThread = [[NSThread alloc] initWithTarget:self selector:@selector(networkThreadEntry) object:nil];
        _networkThread.qualityOfService = NSQualityOfServiceUserInitiated;
        [_networkThread start];

        CYL_LOG_INFO(@"EC-Manager", @"CYLCurlManager initialized successfully with network thread started");
    }
    return self;
}

- (void)enqueueNewEasyHandle:(CURL *)easyHandle completion:(void (^)(BOOL, NSError *, CYLCurlMetricsData *))completion {
    curl_easy_setopt(easyHandle, CURLOPT_SHARE, _shareHandle);

    CYLCurlRequest *request = [[CYLCurlRequest alloc] init];
    request.easy = easyHandle;
    request.completion = completion;

    [_condition lock];
    [_pendingAddQueue addObject:request];
    CYL_LOG_DEBUG(@"EC-Manager", @"Enqueueing new easy handle (pending queue: %lu)", (unsigned long)_pendingAddQueue.count);
    [_condition signal];
    [_condition unlock];

    curl_multi_wakeup(_multiHandle);
}

#pragma mark - Thread Entry and Main Loop

- (void)networkThreadEntry {
    CYL_LOG_INFO(@"EC-Manager", @"Network thread started");

    [_condition lock];

    while (YES) {
        @autoreleasepool {
            // 单轮循环创建独立的 autorelease 池，避免常驻线程的自动释放对象累积
            if (_requestsByHandle.count == 0 && _pendingAddQueue.count == 0) {
                CYL_LOG_DEBUG(@"EC-Manager", @"No pending requests, waiting for new work");
                // 为避免"高QoS线程等待低QoS线程"导致的优先级反转告警，这里在进入阻塞等待前临时降低QoS；
                // 被唤醒后立刻恢复到较高QoS以尽快处理请求。
                pthread_set_qos_class_self_np(QOS_CLASS_UTILITY, 0);
                [_condition wait];
                pthread_set_qos_class_self_np(QOS_CLASS_USER_INITIATED, 0);
            }

            [self drainPendingAddQueueLocked];

            [self processCurlMessages];

            if (_requestsByHandle.count > 0) {
                long timeoutMs = -1;
                CURLMcode timeoutCode = curl_multi_timeout(_multiHandle, &timeoutMs);
                if (timeoutCode != CURLM_OK) {
                    CYL_LOG_ERROR(@"EC-Manager", @"curl_multi_timeout failed: %s", curl_multi_strerror(timeoutCode));
                    timeoutMs = 1000;
                }

                int waitMs = 0;
                if (timeoutMs < 0) {
                    waitMs = 1000;
                } else if (timeoutMs == 0) {
                    waitMs = 0;
                } else {
                    waitMs = (int)MIN(timeoutMs, 1000);
                }

                [_condition unlock];

                int numfds = 0;
                CURLMcode result = curl_multi_poll(_multiHandle, NULL, 0, waitMs, &numfds);
                if (result != CURLM_OK) {
                    CYL_LOG_ERROR(@"EC-Manager", @"curl_multi_poll failed: %s", curl_multi_strerror(result));
                }

                [_condition lock];
            }
        }
    }
    // 因为全局都复用同一个manager，不会释放，因此理论上不会退出while循环
    // [_condition unlock];
    CYL_LOG_INFO(@"EC-Manager", @"Network thread stopped");
}

- (void)drainPendingAddQueueLocked {

    while (_pendingAddQueue.count > 0) {
        CYLCurlRequest *request = _pendingAddQueue.firstObject;
        [_pendingAddQueue removeObjectAtIndex:0];

        CURLMcode addResult = curl_multi_add_handle(_multiHandle, request.easy);
        if (addResult != CURLM_OK) {
            CYL_LOG_ERROR(@"EC-Manager", @"Failed to add easy handle: %s", curl_multi_strerror(addResult));

            NSError *error = [NSError errorWithDomain:@"CYLCurlManager"
                                                 code:addResult
                                             userInfo:@{NSLocalizedDescriptionKey: @(curl_multi_strerror(addResult))}];

            curl_easy_cleanup(request.easy);

            void (^completion)(BOOL, NSError *, CYLCurlMetricsData *) = request.completion;
            if (completion) {
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
                    completion(NO, error, nil);
                });
            }
            continue;
        }

        NSNumber *easyKey = @((uintptr_t)request.easy);
        _requestsByHandle[easyKey] = request;
        CYL_LOG_DEBUG(@"EC-Manager", @"Easy handle added to multi handle successfully (total running: %lu)", (unsigned long)_requestsByHandle.count);
    }
}

- (void)processCurlMessages {
    int stillRunning = 0;
    CURLMsg *msg = NULL;
    int msgsLeft = 0;

    CURLMcode result = CURLM_OK;
    do {
        result = curl_multi_perform(_multiHandle, &stillRunning);
    } while (result == CURLM_CALL_MULTI_PERFORM);

    if (result != CURLM_OK) {
        CYL_LOG_ERROR(@"EC-Manager", @"curl_multi_perform failed: %s", curl_multi_strerror(result));
        return;
    }

    while ((msg = curl_multi_info_read(_multiHandle, &msgsLeft))) {
        if (msg->msg == CURLMSG_DONE) {
            CURL *easy = msg->easy_handle;
            NSNumber *easyKey = @((uintptr_t)easy);
            CYLCurlRequest *request = _requestsByHandle[easyKey];

            [_requestsByHandle removeObjectForKey:easyKey];

            BOOL succeeded = (msg->data.result == CURLE_OK);
            NSError *error = nil;

            // 获取请求的URL以便记录日志
            char *urlp = NULL;
            curl_easy_getinfo(easy, CURLINFO_EFFECTIVE_URL, &urlp);
            NSString *url = urlp ? @(urlp) : @"unknown URL";

            // 获取响应状态码
            long responseCode = 0;
            curl_easy_getinfo(easy, CURLINFO_RESPONSE_CODE, &responseCode);

            if (succeeded) {
                CYL_LOG_DEBUG(@"EC-Manager", @"Transfer completed successfully for URL: %@ (HTTP %ld)", url, responseCode);
            } else {
                CYL_LOG_ERROR(@"EC-Manager", @"Transfer failed for URL: %@ - %s", url, curl_easy_strerror(msg->data.result));

                NSDictionary *userInfo = @{
                    NSLocalizedDescriptionKey: @(curl_easy_strerror(msg->data.result)),
                    NSURLErrorFailingURLStringErrorKey: url,
                    CYLCurlErrorCodeKey: @(msg->data.result)
                };
                NSInteger nsErrorCode = convertCurlCodeToNSURLErrorCode(msg->data.result);
                if (nsErrorCode != NSNotFound) {
                    error = [NSError errorWithDomain:NSURLErrorDomain code:nsErrorCode userInfo:userInfo];
                } else {
                    error = [NSError errorWithDomain:@"CYLCurlManager" code:msg->data.result userInfo:userInfo];
                }
            }

            CYLCurlMetricsData *metrics = [self extractMetricsForEasyHandle:easy];

            curl_multi_remove_handle(_multiHandle, easy);
            // easy 句柄必须在从 multi 中移除后再 cleanup，避免并发销毁
            curl_easy_cleanup(easy);
            CYL_LOG_DEBUG(@"EC-Manager", @"Removed easy handle from multi handle (remaining: %lu)", (unsigned long)_requestsByHandle.count);

            void (^completion)(BOOL, NSError *, CYLCurlMetricsData *) = request.completion;
            if (completion) {
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
                    completion(succeeded, error, metrics);
                });
            }
        }
    }
}

- (CYLCurlMetricsData *)extractMetricsForEasyHandle:(CURL *)easy {
    // cleanup 前必须调用，避免访问已释放的 easy 句柄
    CYLCurlMetricsData *metrics = [[CYLCurlMetricsData alloc] init];

    double nameLookupTime = 0, connectTime = 0, appConnectTime = 0;
    double preTransferTime = 0, startTransferTime = 0, totalTime = 0;
    long httpVersion = 0, primaryPort = 0, localPort = 0;
    long numConnects = 0, requestSize = 0, headerSize = 0, usedProxy = 0;
    curl_off_t uploadBytes = 0, downloadBytes = 0;
    char *primaryIP = NULL, *localIP = NULL;

    curl_easy_getinfo(easy, CURLINFO_NAMELOOKUP_TIME, &nameLookupTime);
    curl_easy_getinfo(easy, CURLINFO_CONNECT_TIME, &connectTime);
    curl_easy_getinfo(easy, CURLINFO_APPCONNECT_TIME, &appConnectTime);
    curl_easy_getinfo(easy, CURLINFO_PRETRANSFER_TIME, &preTransferTime);
    curl_easy_getinfo(easy, CURLINFO_STARTTRANSFER_TIME, &startTransferTime);
    curl_easy_getinfo(easy, CURLINFO_TOTAL_TIME, &totalTime);
    curl_easy_getinfo(easy, CURLINFO_HTTP_VERSION, &httpVersion);
    curl_easy_getinfo(easy, CURLINFO_PRIMARY_IP, &primaryIP);
    curl_easy_getinfo(easy, CURLINFO_PRIMARY_PORT, &primaryPort);
    curl_easy_getinfo(easy, CURLINFO_LOCAL_IP, &localIP);
    curl_easy_getinfo(easy, CURLINFO_LOCAL_PORT, &localPort);
    curl_easy_getinfo(easy, CURLINFO_NUM_CONNECTS, &numConnects);
    curl_easy_getinfo(easy, CURLINFO_REQUEST_SIZE, &requestSize);
    curl_easy_getinfo(easy, CURLINFO_HEADER_SIZE, &headerSize);
    curl_easy_getinfo(easy, CURLINFO_SIZE_UPLOAD_T, &uploadBytes);
    curl_easy_getinfo(easy, CURLINFO_SIZE_DOWNLOAD_T, &downloadBytes);
    curl_easy_getinfo(easy, CURLINFO_USED_PROXY, &usedProxy);

    // 重定向信息 - 必须在 curl_easy_cleanup 之前提取
    long redirectCount = 0;
    char *effectiveURLStr = NULL;
    curl_easy_getinfo(easy, CURLINFO_REDIRECT_COUNT, &redirectCount);
    curl_easy_getinfo(easy, CURLINFO_EFFECTIVE_URL, &effectiveURLStr);

    metrics.nameLookupTime = nameLookupTime;
    metrics.connectTime = connectTime;
    metrics.appConnectTime = appConnectTime;
    metrics.preTransferTime = preTransferTime;
    metrics.startTransferTime = startTransferTime;
    metrics.totalTime = totalTime;
    metrics.httpVersion = httpVersion;
    metrics.primaryIP = primaryIP ? [NSString stringWithUTF8String:primaryIP] : nil;
    metrics.primaryPort = primaryPort;
    metrics.localIP = localIP ? [NSString stringWithUTF8String:localIP] : nil;
    metrics.localPort = localPort;
    metrics.numConnects = numConnects;
    metrics.usedProxy = (usedProxy != 0);
    metrics.requestSize = requestSize;
    metrics.headerSize = headerSize;
    metrics.uploadBytes = uploadBytes;
    metrics.downloadBytes = downloadBytes;
    metrics.redirectCount = redirectCount;
    metrics.effectiveURL = effectiveURLStr ? @(effectiveURLStr) : nil;

    return metrics;
}

- (void)wakeup {
    // 唤醒等待，促使尽快进入 perform/回调。无需持锁即可安全调用。
    if (_multiHandle) {
        curl_multi_wakeup(_multiHandle);
    }
    // 同时signal条件量，确保线程从 wait 中返回
    [_condition lock];
    [_condition signal];
    [_condition unlock];
}

- (void)setMaxConcurrentStreamsPerConnection:(NSInteger)maxStreams {
    if (maxStreams < 1) {
        maxStreams = 32;
    }
    curl_multi_setopt(_multiHandle, CURLMOPT_MAX_CONCURRENT_STREAMS, (long)maxStreams);
    CYL_LOG_INFO(@"EC-Manager", @"Set max concurrent streams per connection to %ld", (long)maxStreams);
}

@end
