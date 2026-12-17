// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL. See LICENSE-EMASCurl.
//
//  CYLCurlCacheConstants.h
//  CYLCurl
//
//  Created by xuyecan on 2025/5/12.
//

#ifndef CYLCurlCacheConstants_h
#define CYLCurlCacheConstants_h

// 请求相关的属性键
#define kCYLCurlCacheEnabled @"kCYLCurlCacheEnabled"
#define kCYLCurlForceRefreshKey @"kCYLCurlForceRefreshKey"

// 默认缓存容量 (50 MB)
#define kCYLCurlDefaultCacheCapacity (50 * 1024 * 1024)

// 标记用于收集响应数据
#define kCYLCurlResponseDataKey @"kCYLCurlResponseDataKey"

#define CYLHTTPHeaderCacheControl @"Cache-Control"
#define CYLHTTPHeaderPragma @"Pragma"
#define CYLHTTPHeaderExpires @"Expires"
#define CYLHTTPHeaderDate @"Date"
#define CYLHTTPHeaderETag @"ETag"
#define CYLHTTPHeaderLastModified @"Last-Modified"
#define CYLHTTPHeaderAge @"Age"
#define CYLHTTPHeaderVary @"Vary"

#define CYLCacheControlNoCache @"no-cache"
#define CYLCacheControlNoStore @"no-store"
#define CYLCacheControlMaxAge @"max-age"
#define CYLCacheControlSMaxAge @"s-maxage"
#define CYLCacheControlMustRevalidate @"must-revalidate"
#define CYLCacheControlPublic @"public"
#define CYLCacheControlPrivate @"private"

#define CYLUserInfoKeyStorageTimestamp @"CYLUserInfoKeyStorageTimestamp"
#define CYLUserInfoKeyOriginalDateHeader @"CYLUserInfoKeyOriginalDateHeader"
#define CYLUserInfoKeyOriginalExpiresHeader @"CYLUserInfoKeyOriginalExpiresHeader"
#define CYLUserInfoKeyOriginalHTTPVersion @"CYLUserInfoKeyOriginalHTTPVersion"
#define CYLUserInfoKeyOriginalStatusCode @"CYLUserInfoKeyOriginalStatusCode"
#define CYLUserInfoKeyVaryHeader @"CYLUserInfoKeyVaryHeader"
#define CYLUserInfoKeyVaryValues @"CYLUserInfoKeyVaryValues"

#endif /* CYLCurlCacheConstants_h */
