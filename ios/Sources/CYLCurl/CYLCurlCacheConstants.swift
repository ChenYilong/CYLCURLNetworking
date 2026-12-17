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

let CYLHTTPHeaderCacheControl = "Cache-Control"
let CYLHTTPHeaderPragma = "Pragma"
let CYLHTTPHeaderExpires = "Expires"
let CYLHTTPHeaderDate = "Date"
let CYLHTTPHeaderETag = "ETag"
let CYLHTTPHeaderLastModified = "Last-Modified"
let CYLHTTPHeaderAge = "Age"
let CYLHTTPHeaderVary = "Vary"

let CYLCacheControlNoCache = "no-cache"
let CYLCacheControlNoStore = "no-store"
let CYLCacheControlMaxAge = "max-age"
let CYLCacheControlSMaxAge = "s-maxage"
let CYLCacheControlMustRevalidate = "must-revalidate"
let CYLCacheControlPublic = "public"
let CYLCacheControlPrivate = "private"

let CYLUserInfoKeyStorageTimestamp = "CYLUserInfoKeyStorageTimestamp"
let CYLUserInfoKeyOriginalDateHeader = "CYLUserInfoKeyOriginalDateHeader"
let CYLUserInfoKeyOriginalExpiresHeader = "CYLUserInfoKeyOriginalExpiresHeader"
let CYLUserInfoKeyOriginalHTTPVersion = "CYLUserInfoKeyOriginalHTTPVersion"
let CYLUserInfoKeyOriginalStatusCode = "CYLUserInfoKeyOriginalStatusCode"
let CYLUserInfoKeyVaryHeader = "CYLUserInfoKeyVaryHeader"
let CYLUserInfoKeyVaryValues = "CYLUserInfoKeyVaryValues"
