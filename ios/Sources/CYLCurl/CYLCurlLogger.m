// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL. See LICENSE-EMASCurl.
//
//  CYLCurlLogger.m
//  CYLCurl
//
//  Created by xuyecan on 2025/5/23.
//

#import "CYLCurlLogger.h"

@interface CYLCurlLogger ()

@property (atomic, assign) CYLCurlLogLevel currentLogLevel;
@property (atomic, copy, nullable) CYLCurlLogHandlerBlock logHandler;

@end

@implementation CYLCurlLogger

+ (instancetype)sharedLogger {
    static CYLCurlLogger *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[CYLCurlLogger alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        // 默认日志级别设为ERROR，生产环境较为安全
        _currentLogLevel = CYLCurlLogLevelError;
    }
    return self;
}

+ (void)setLogLevel:(CYLCurlLogLevel)level {
    [CYLCurlLogger sharedLogger].currentLogLevel = level;
}

+ (CYLCurlLogLevel)currentLogLevel {
    return [CYLCurlLogger sharedLogger].currentLogLevel;
}

+ (void)setLogHandler:(nullable CYLCurlLogHandlerBlock)handler {
    [CYLCurlLogger sharedLogger].logHandler = handler;
}

+ (nullable CYLCurlLogHandlerBlock)currentLogHandler {
    return [CYLCurlLogger sharedLogger].logHandler;
}

+ (NSString *)stringForLogLevel:(CYLCurlLogLevel)level {
    switch (level) {
        case CYLCurlLogLevelOff:
            return @"OFF";
        case CYLCurlLogLevelError:
            return @"ERROR";
        case CYLCurlLogLevelInfo:
            return @"INFO";
        case CYLCurlLogLevelDebug:
            return @"DEBUG";
        default:
            return @"UNKNOWN";
    }
}

@end

// 全局函数实现，供宏调用
void CYLCurlLog(CYLCurlLogLevel level, NSString *component, NSString *format, ...) {
    // 检查是否需要记录此级别的日志
    if (level > [CYLCurlLogger currentLogLevel]) {
        return;
    }

    // 获取格式化的消息
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);

    // 检查是否有自定义日志处理器
    CYLCurlLogHandlerBlock handler = [CYLCurlLogger currentLogHandler];
    if (handler) {
        // 使用自定义处理器
        handler(level, component, message);
    } else {
        // 默认使用 NSLog 输出（向后兼容）
        // 生成时间戳
        NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
        formatter.dateFormat = @"yyyy-MM-dd HH:mm:ss.SSS";
        NSString *timestamp = [formatter stringFromDate:[NSDate date]];

        // 获取日志级别字符串
        NSString *levelString;
        switch (level) {
            case CYLCurlLogLevelOff:
                levelString = @"OFF";
                break;
            case CYLCurlLogLevelError:
                levelString = @"ERROR";
                break;
            case CYLCurlLogLevelInfo:
                levelString = @"INFO";
                break;
            case CYLCurlLogLevelDebug:
                levelString = @"DEBUG";
                break;
            default:
                levelString = @"UNKNOWN";
                break;
        }

        // 输出格式化的日志消息
        NSLog(@"[%@] [%@] [%@] %@", timestamp, levelString, component, message);
    }
}
