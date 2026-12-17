// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL. See LICENSE-EMASCurl.
//
//  MultiCurlManager.h
//  CYLCurl
//
//  Created by xuyecan on 2024/12/9.
//

#import <Foundation/Foundation.h>
#import <curl/curl.h>

NS_ASSUME_NONNULL_BEGIN

@interface CYLCurlMetricsData : NSObject

// 时间指标 (秒)
@property (nonatomic, assign) double nameLookupTime;
@property (nonatomic, assign) double connectTime;
@property (nonatomic, assign) double appConnectTime;
@property (nonatomic, assign) double preTransferTime;
@property (nonatomic, assign) double startTransferTime;
@property (nonatomic, assign) double totalTime;

// 连接信息
@property (nonatomic, assign) long httpVersion;
@property (nonatomic, copy, nullable) NSString *primaryIP;
@property (nonatomic, assign) long primaryPort;
@property (nonatomic, copy, nullable) NSString *localIP;
@property (nonatomic, assign) long localPort;
@property (nonatomic, assign) long numConnects;
@property (nonatomic, assign) BOOL usedProxy;

// 传输字节数
@property (nonatomic, assign) long requestSize;
@property (nonatomic, assign) long headerSize;
@property (nonatomic, assign) long long uploadBytes;
@property (nonatomic, assign) long long downloadBytes;

// 重定向信息
@property (nonatomic, assign) long redirectCount;
@property (nonatomic, copy, nullable) NSString *effectiveURL;

@end

@interface CYLCurlManager : NSObject

+ (instancetype)sharedInstance;

- (void)enqueueNewEasyHandle:(CURL *)easyHandle completion:(void (^)(BOOL succeeded, NSError * _Nullable error, CYLCurlMetricsData * _Nullable metrics))completion;

/// 唤醒 multi 事件循环，常用于取消请求后尽快进入回调
- (void)wakeup;

/// 设置单连接最大并发流数
/// @param maxStreams 最大并发流数，默认 32
- (void)setMaxConcurrentStreamsPerConnection:(NSInteger)maxStreams;

@end

NS_ASSUME_NONNULL_END
