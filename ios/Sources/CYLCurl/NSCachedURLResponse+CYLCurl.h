// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL. See LICENSE-EMASCurl.
//
//  NSCachedURLResponse+CYLCurl.h
//  CYLCurl
//
//  Created by xuyecan on 2025/5/12.
//

#import <Foundation/Foundation.h>
#import "CYLCurlCacheConstants.h"

NS_ASSUME_NONNULL_BEGIN

@interface NSCachedURLResponse (CYLCurl)

/**
 * 检查此缓存的响应是否仍然可用 (基于HTTP规范检查Cache-Control, Expires等)
 * @param request 可选的原始请求，用于检查请求特定的缓存指令 (例如，请求中的Cache-Control: max-age=0)
 * 当前实现主要关注响应的生命周期。
 */
- (BOOL)cyl_isResponseStillFreshForRequest:(nullable NSURLRequest *)request;

/**
 * 获取ETag值，用于条件请求 (If-None-Match)
 */
- (nullable NSString *)cyl_etag;

/**
 * 获取Last-Modified值，用于条件请求 (If-Modified-Since)
 */
- (nullable NSString *)cyl_lastModified;

/**
 * 使用来自304 Not Modified响应的新HTTP头更新此缓存响应的元数据。
 * @param newHeaders 来自304响应的头字段。
 * @return 一个新的NSCachedURLResponse实例，其中包含更新后的头和原始数据。
 */
- (NSCachedURLResponse *)cyl_updatedResponseWithHeadersFrom304Response:(NSDictionary *)newHeaders;

/**
 * 根据HTTP响应创建一个NSCachedURLResponse实例。
 * 此方法会检查响应是否根据HTTP规范可以被缓存。
 * 如果响应不可缓存 (例如，包含Cache-Control: no-store)，则返回nil。
 *
 * @param response HTTP响应对象
 * @param data 响应体数据
 * @param requestURL 原始请求的URL (用于NSCachedURLResponse初始化)
 * @param httpVersion 原始响应的HTTP版本 (例如 "HTTP/1.1")
 * @param originalRequest 原始请求对象，用于提取Vary头指定的请求头值
 * @return 一个新的NSCachedURLResponse实例，如果可缓存；否则为nil。
 */
+ (nullable NSCachedURLResponse *)cyl_cachedResponseWithHTTPURLResponse:(NSHTTPURLResponse *)response
                                                                    data:(NSData *)data
                                                              requestURL:(NSURL *)requestURL
                                                             httpVersion:(NSString *)httpVersion
                                                         originalRequest:(NSURLRequest *)originalRequest;

/**
 * 指示此特定缓存条目是否包含Cache-Control: must-revalidate指令。
 */
- (BOOL)cyl_mustRevalidate;

/**
 * 指示此特定缓存条目是否包含Cache-Control: no-cache指令。
 * no-cache意味着它可以被存储，但每次使用前必须与服务器重新验证。
 */
- (BOOL)cyl_requiresRevalidation;

/**
 * 检查此缓存响应的Vary头是否与给定请求匹配。
 * 根据RFC 7234，如果响应包含Vary头，则只有当请求的对应头值与缓存时的值相同时，
 * 才能使用该缓存响应。
 *
 * @param request 要验证的请求
 * @return 如果Vary头匹配或不存在Vary头，返回YES；否则返回NO。
 */
- (BOOL)cyl_matchesVaryHeadersForRequest:(NSURLRequest *)request;

@end

NS_ASSUME_NONNULL_END
