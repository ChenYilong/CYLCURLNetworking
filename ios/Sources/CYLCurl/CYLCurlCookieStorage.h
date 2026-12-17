// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL. See LICENSE-EMASCurl.
//
//  CYLCurlCookieStorage.h
//  CYLCurl
//
//  Created by xuyecan on 2025/2/3.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface CYLCurlCookieStorage : NSObject

+ (instancetype)sharedStorage;

/**
 * 从 Set-Cookie header 值设置 cookies
 */
- (void)setCookieWithString:(NSString *)cookieString forURL:(NSURL *)url;

/**
 * 获取指定 URL 的 cookie 字符串
 */
- (NSString *)cookieStringForURL:(NSURL *)url;

@end

NS_ASSUME_NONNULL_END
