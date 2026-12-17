// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlCacheConstants.swift
//  CYLCurl
//
//  Created by xuyecan on 2025/5/12.
//

// 请求相关的属性键
let kCYLCurlCacheEnabled = "kCYLCurlCacheEnabled"
let kCYLCurlForceRefreshKey = "kCYLCurlForceRefreshKey"

// 默认缓存容量 (50 MB)
let kCYLCurlDefaultCacheCapacity = 50 * 1024 * 1024

// 标记用于收集响应数据
let kCYLCurlResponseDataKey = "kCYLCurlResponseDataKey"

let kCYLHTTPHeaderCacheControl = "Cache-Control"
let kCYLHTTPHeaderPragma = "Pragma"
let kCYLHTTPHeaderExpires = "Expires"
let kCYLHTTPHeaderDate = "Date"
let kCYLHTTPHeaderETag = "ETag"
let kCYLHTTPHeaderLastModified = "Last-Modified"
let kCYLHTTPHeaderAge = "Age"
let kCYLHTTPHeaderVary = "Vary"

let kCYLCacheControlNoCache = "no-cache"
let kCYLCacheControlNoStore = "no-store"
let kCYLCacheControlMaxAge = "max-age"
let kCYLCacheControlSMaxAge = "s-maxage"
let kCYLCacheControlMustRevalidate = "must-revalidate"
let kCYLCacheControlPublic = "public"
let kCYLCacheControlPrivate = "private"

let kCYLUserInfoKeyStorageTimestamp = "CYLUserInfoKeyStorageTimestamp"
let kCYLUserInfoKeyOriginalDateHeader = "CYLUserInfoKeyOriginalDateHeader"
let kCYLUserInfoKeyOriginalExpiresHeader = "CYLUserInfoKeyOriginalExpiresHeader"
let kCYLUserInfoKeyOriginalHTTPVersion = "CYLUserInfoKeyOriginalHTTPVersion"
let kCYLUserInfoKeyOriginalStatusCode = "CYLUserInfoKeyOriginalStatusCode"
let kCYLUserInfoKeyVaryHeader = "CYLUserInfoKeyVaryHeader"
let kCYLUserInfoKeyVaryValues = "CYLUserInfoKeyVaryValues"
