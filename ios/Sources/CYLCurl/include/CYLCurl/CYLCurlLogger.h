// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL. See LICENSE-EMASCurl.
//
//  CYLCurlLogger.h
//  CYLCurl
//
//  Created by xuyecan on 2025/5/23.
//

#ifndef CYLCurlLogger_h
#define CYLCurlLogger_h

#import <Foundation/Foundation.h>
#import "CYLCurlProtocol.h"

NS_ASSUME_NONNULL_BEGIN

@interface CYLCurlLogger : NSObject

// 获取共享实例
+ (instancetype)sharedLogger;

// 设置全局日志级别
+ (void)setLogLevel:(CYLCurlLogLevel)level;

// 获取当前日志级别
+ (CYLCurlLogLevel)currentLogLevel;

// 设置自定义日志处理器
+ (void)setLogHandler:(nullable CYLCurlLogHandlerBlock)handler;

// 获取当前日志处理器
+ (nullable CYLCurlLogHandlerBlock)currentLogHandler;

@end

// 便捷的日志记录宏 - 使用全局函数避免宏参数问题
#define CYL_LOG_ERROR(component, format, ...) \
    CYLCurlLog(CYLCurlLogLevelError, component, format, ##__VA_ARGS__)

#define CYL_LOG_INFO(component, format, ...) \
    CYLCurlLog(CYLCurlLogLevelInfo, component, format, ##__VA_ARGS__)

#define CYL_LOG_DEBUG(component, format, ...) \
    CYLCurlLog(CYLCurlLogLevelDebug, component, format, ##__VA_ARGS__)

// 内部使用的函数声明，供宏调用
void CYLCurlLog(CYLCurlLogLevel level, NSString *component, NSString *format, ...);

NS_ASSUME_NONNULL_END

#endif /* CYLCurlLogger_h */
