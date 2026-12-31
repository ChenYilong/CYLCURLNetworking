// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from
// Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlProtocol+Metrics.swift
//  CYLCurl
//
//  Metrics and observers.
//

import Foundation
import CYLCurlShim

extension CYLCurlProtocol {
    // MARK: - 性能指标

    /// The request as the app's observers get it: without the marks of this protocol, so that sending it once more goes
    /// through CYLCurl again, with the pins, CA and mapping of its configuration.
    var observedRequest: URLRequest {
        let request = (frozenRequest! as NSURLRequest).mutableCopy() as! NSMutableURLRequest
        URLProtocol.removeProperty(forKey: kCYLCurlHandledKey, in: request)
        URLProtocol.removeProperty(forKey: kCYLCurlHopMarkKey, in: request)
        return request as URLRequest
    }

    private func notifyObservers(success: Bool, error: Error?, metrics: () -> CYLCurlTransactionMetrics) {
        let global = CYLCurlGlobal.metricsObserver
        let instance = resolvedConfiguration.transactionMetricsObserver
        if global == nil && instance == nil {
            return
        }
        let value = metrics()
        let request = observedRequest
        global?(request, success, error, value)
        instance?(request, success, error, value)
    }

    // 早期错误时通知 observer，metrics 全为 0（无网络活动）
    func reportEarlyFailure(_ error: NSError) {
        notifyObservers(success: false, error: error) {
            let metrics = CYLCurlTransactionMetrics()
            metrics.request = observedRequest
            metrics.fetchStartDate = fetchStartDate
            return metrics
        }
        metricsObserverBlock?(observedRequest, false, error, 0, 0, 0, 0, 0, 0)
    }

    // 缓存命中时通知 observer，所有网络时间为 0
    func reportCacheHitMetrics(with cachedResponse: CachedURLResponse) {
        notifyObservers(success: true, error: nil) {
            let metrics = CYLCurlTransactionMetrics()
            metrics.request = observedRequest
            metrics.response = cachedResponse.response
            metrics.fetchStartDate = fetchStartDate
            metrics.responseEndDate = Date()
            return metrics
        }
        metricsObserverBlock?(observedRequest, true, nil, 0, 0, 0, 0, 0, 0)
    }

    // 使用 Manager 传入的 metrics 数据，避免访问已释放的 easyHandle
    func reportNetworkMetric(with metricsData: CYLCurlMetricsData?, success: Bool, error: NSError?) {
        guard let metricsData else {
            let fallback = error ?? NSError(domain: "CYLCurlProtocol", code: -1,
                                            userInfo: [NSLocalizedDescriptionKey: "Missing metrics data from curl"])
            cylLogError("EC-Performance", "Metrics data missing, reporting early failure: \(fallback.localizedDescription)")
            reportEarlyFailure(fallback)
            return
        }

        var nameLookupTime = metricsData.nameLookupTime
        let connectTime = metricsData.connectTime
        let appConnectTime = metricsData.appConnectTime
        let preTransferTime = metricsData.preTransferTime
        let startTransferTime = metricsData.startTransferTime
        let totalTime = metricsData.totalTime

        // 如果有自定义 DNS 解析时间，使用它
        if resolveDomainTimeInterval > 0 {
            nameLookupTime = resolveDomainTimeInterval
        }

        // 记录性能指标
        cylLogInfo("EC-Performance", String(format: "Request completed in %.0fms (DNS: %.0fms, Connect: %.0fms, Transfer: %.0fms) for URL: %@ (HTTP %ld)",
                                            totalTime * 1000, nameLookupTime * 1000, connectTime * 1000, startTransferTime * 1000,
                                            frozenURLString, transactionMetricsResponse?.statusCode ?? 0))
        logConnectionReuseSuspectIfNeeded(metricsData, success: success, error: error)

        notifyObservers(success: success, error: error) {
            createTransactionMetrics(metricsData, nameLookupTime: nameLookupTime)
        }

        // 检查简单性能指标回调（向下兼容）
        metricsObserverBlock?(observedRequest,
                              success,
                              error,
                              nameLookupTime * 1000,
                              connectTime * 1000,
                              appConnectTime * 1000,
                              preTransferTime * 1000,
                              startTransferTime * 1000,
                              totalTime * 1000)
    }

    private func logConnectionReuseSuspectIfNeeded(_ metricsData: CYLCurlMetricsData, success: Bool, error: NSError?) {
        if success {
            return
        }
        guard let error else { return }

        if metricsData.numConnects != 0 {
            return
        }

        let primaryIP = metricsData.primaryIP ?? ""
        if !(metricsData.localPort > 0 || !primaryIP.isEmpty) {
            return
        }

        if !((transactionMetricsResponse?.statusCode ?? 0) <= 0 && metricsData.downloadBytes == 0) {
            return
        }

        let curlCodeValue = (error.userInfo["CYLCurlErrorCodeKey"] as? NSNumber)?.intValue ?? NSNotFound
        let timedOut = Int(CURLE_OPERATION_TIMEDOUT.rawValue)
        let aborted = Int(CURLE_ABORTED_BY_CALLBACK.rawValue)
        let requestTimeout = frozenRequest.timeoutInterval
        let isTimeout = error.code == NSURLErrorTimedOut || error.code == timedOut || curlCodeValue == timedOut
        let isNearRequestTimeout = requestTimeout > 0 && metricsData.totalTime >= max(0, requestTimeout - 1.0)
        let isTimeoutCancel = (error.code == aborted || curlCodeValue == aborted) && isNearRequestTimeout
        if !isTimeout && !isTimeoutCancel {
            return
        }

        let host = (frozenRequest.url as NSURL?)?.host ?? "unknown"
        var path = (frozenRequest.url as NSURL?)?.path ?? ""
        if path.isEmpty { path = "/" }
        let remoteAddress = primaryIP.isEmpty ? "unknown" : primaryIP
        let localIP = metricsData.localIP ?? ""
        let localAddress = localIP.isEmpty ? "unknown" : localIP

        cylLogError("EC-Performance",
                    String(format: "Connection reuse suspect timeout: host=%@ path=%@ err=%@/%ld curl=%ld reused=YES numConnects=%ld httpVersion=%ld remote=%@:%ld local=%@:%ld total=%.0fms connect=%.0fms startTransfer=%.0fms respHeaderBytes=%ld respBodyBytes=%lld timeout=%.0fs customDNS=%@",
                           host,
                           path,
                           error.domain,
                           error.code,
                           curlCodeValue,
                           metricsData.numConnects,
                           metricsData.httpVersion,
                           remoteAddress,
                           metricsData.primaryPort,
                           localAddress,
                           metricsData.localPort,
                           metricsData.totalTime * 1000,
                           metricsData.connectTime * 1000,
                           metricsData.startTransferTime * 1000,
                           metricsData.headerSize,
                           metricsData.downloadBytes,
                           requestTimeout,
                           usedCustomDNSResolverResult ? "YES" : "NO"))
    }

    // 使用 Manager 传入的 metrics 数据创建 TransactionMetrics，避免访问已释放的 easyHandle
    private func createTransactionMetrics(_ metricsData: CYLCurlMetricsData, nameLookupTime: Double) -> CYLCurlTransactionMetrics {
        let metrics = CYLCurlTransactionMetrics()

        metrics.request = observedRequest
        metrics.response = transactionMetricsResponse
        // curl 内部重定向后 URL 可能变化
        if metricsData.redirectCount > 0, let string = metricsData.effectiveURL, !string.isEmpty,
           let effectiveURL = NSURL(string: string), let stored = transactionMetricsResponse {
            metrics.response = HTTPURLResponse(url: effectiveURL as URL,
                                               statusCode: stored.statusCode,
                                               httpVersion: currentResponse.httpVersion,
                                               headerFields: cylImmutableHTTPHeaderFields(stored.allHeaderFields))
        }

        let connectTime = metricsData.connectTime
        let appConnectTime = metricsData.appConnectTime
        let preTransferTime = metricsData.preTransferTime
        let startTransferTime = metricsData.startTransferTime
        let totalTime = metricsData.totalTime

        // 计算时间戳（基于fetchStartDate）
        let baseTime = fetchStartDate.timeIntervalSince1970
        func date(_ offset: Double) -> Date {
            return Date(timeIntervalSince1970: baseTime + offset)
        }

        metrics.fetchStartDate = fetchStartDate

        if nameLookupTime > 0 {
            metrics.domainLookupStartDate = fetchStartDate
            metrics.domainLookupEndDate = date(nameLookupTime)
        }
        if connectTime > 0 {
            metrics.connectStartDate = date(nameLookupTime)
            metrics.connectEndDate = date(connectTime)
        }
        if appConnectTime > 0 {
            metrics.secureConnectionStartDate = date(connectTime)
            metrics.secureConnectionEndDate = date(appConnectTime)
        }
        if preTransferTime > 0 {
            metrics.requestStartDate = date(appConnectTime)
            metrics.requestEndDate = date(preTransferTime)
        }
        if startTransferTime > 0 {
            metrics.responseStartDate = date(startTransferTime)
        }
        if totalTime > 0 {
            metrics.responseEndDate = date(totalTime)
        }

        populateTransactionMetrics(metricsData, metrics: metrics)

        // 自定义DNS解析信息
        metrics.usedCustomDNSResolverResult = usedCustomDNSResolverResult

        return metrics
    }

    private func populateTransactionMetrics(_ metricsData: CYLCurlMetricsData, metrics: CYLCurlTransactionMetrics) {
        // 获取HTTP版本信息
        switch metricsData.httpVersion {
        case Int(CURL_HTTP_VERSION_1_0): metrics.networkProtocolName = "http/1.0"
        case Int(CURL_HTTP_VERSION_1_1): metrics.networkProtocolName = "http/1.1"
        case Int(CURL_HTTP_VERSION_2_0): metrics.networkProtocolName = "http/2"
        case Int(CURL_HTTP_VERSION_3): metrics.networkProtocolName = "http/3"
        default: metrics.networkProtocolName = "http/1.1"
        }

        // 获取连接信息
        metrics.reusedConnection = (metricsData.numConnects == 0)
        metrics.proxyConnection = metricsData.usedProxy

        // 获取传输字节数
        metrics.requestHeaderBytesSent = metricsData.requestSize
        metrics.responseHeaderBytesReceived = metricsData.headerSize

        // 获取实际传输的字节数
        metrics.requestBodyBytesSent = Int(metricsData.uploadBytes)
        metrics.responseBodyBytesReceived = Int(metricsData.downloadBytes)

        // 获取网络地址信息
        if let localIP = metricsData.localIP, !localIP.isEmpty {
            metrics.localAddress = localIP
        }
        metrics.localPort = metricsData.localPort

        if let primaryIP = metricsData.primaryIP, !primaryIP.isEmpty {
            metrics.remoteAddress = primaryIP
        }
        metrics.remotePort = metricsData.primaryPort
    }
}
