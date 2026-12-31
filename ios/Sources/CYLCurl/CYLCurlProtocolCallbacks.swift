// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from
// Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlProtocolCallbacks.swift
//  CYLCurl
//
//  libcurl C callbacks and the client of a followed hop.
//

import Foundation
import CYLCurlShim

// MARK: - libcurl C callbacks

private func cylCurlProtocol(_ userdata: UnsafeMutableRawPointer) -> CYLCurlProtocol {
    return Unmanaged<CYLCurlProtocol>.fromOpaque(userdata).takeUnretainedValue()
}

// header回调函数，用于处理收到的header
func cylCurlHeaderCallback(_ buffer: UnsafeMutablePointer<CChar>?, _ size: Int, _ nitems: Int,
                           _ userdata: UnsafeMutableRawPointer?) -> Int {
    let totalSize = size * nitems
    guard let buffer, let userdata else { return totalSize }
    autoreleasepool {
        cylCurlProtocol(userdata).didReceiveHeader(Data(bytes: buffer, count: totalSize))
    }
    return totalSize
}

// write回调函数，用于处理收到的body
func cylCurlWriteCallback(_ contents: UnsafeMutablePointer<CChar>?, _ size: Int, _ nmemb: Int,
                          _ userp: UnsafeMutableRawPointer?) -> Int {
    let totalSize = size * nmemb
    guard let contents, let userp else { return totalSize }
    autoreleasepool {
        cylCurlProtocol(userp).didReceiveBody(Data(bytes: contents, count: totalSize))
    }
    return totalSize
}

func cylCurlPrereqCallback(userp: UnsafeMutableRawPointer?, remoteIP _: UnsafeMutablePointer<CChar>?,
                           localIP _: UnsafeMutablePointer<CChar>?, remotePort _: Int32,
                           localPort _: Int32) -> Int32 {
    if let userp { cylCurlProtocol(userp).willSendRequest() }
    return CURL_PREREQFUNC_OK
}

// read回调函数，用于post等需要设置body数据的方法
func cylCurlReadCallback(_ buffer: UnsafeMutablePointer<CChar>?, _ size: Int, _ nitems: Int,
                         _ userp: UnsafeMutableRawPointer?) -> Int {
    guard let buffer, let userp else { return Int(CURL_READFUNC_ABORT) }
    return autoreleasepool {
        cylCurlProtocol(userp).readBody(into: UnsafeMutableRawPointer(buffer), maxLength: size * nitems)
    }
}

// seek回调：libcurl 重发请求体前回退
func cylCurlSeekCallback(_ userp: UnsafeMutableRawPointer?, _ offset: curl_off_t, _ origin: Int32) -> Int32 {
    guard let userp else { return Int32(CURL_SEEKFUNC_FAIL) }
    return cylCurlProtocol(userp).seekBody(offset: Int64(offset), origin: origin)
}

// progress回调：检查是否取消传输
func cylCurlProgressCallback(_ clientp: UnsafeMutableRawPointer?, _: curl_off_t, _: curl_off_t,
                             _: curl_off_t, _: curl_off_t) -> Int32 {
    guard let clientp else { return 0 }
    return cylCurlProtocol(clientp).isCancelRequested ? 1 : 0
}

/// [EN] The client of a hop that a `CYLCurlProtocol` follows inside itself: everything the hop reports goes to the client of the
/// request that started it, under the identity of that request.
/// [CN] 由 `CYLCurlProtocol` 在内部跟随的那一跳的 client：这一跳的所有回调都以发起请求的身份转给原来的 client。
final class CYLCurlHopClient: NSObject, URLProtocolClient, @unchecked Sendable {
    private weak var owner: CYLCurlProtocol?
    init(owner: CYLCurlProtocol) { self.owner = owner }
    private var target: (CYLCurlProtocol, URLProtocolClient)? { owner.flatMap { owner in owner.client.map { (owner, $0) } } }

    func urlProtocol(_: URLProtocol, wasRedirectedTo request: URLRequest, redirectResponse: URLResponse) {
        target.map { $1.urlProtocol($0, wasRedirectedTo: request, redirectResponse: redirectResponse) }
    }
    func urlProtocol(_: URLProtocol, cachedResponseIsValid cachedResponse: CachedURLResponse) {
        target.map { $1.urlProtocol($0, cachedResponseIsValid: cachedResponse) }
    }
    func urlProtocol(_: URLProtocol, didReceive response: URLResponse, cacheStoragePolicy policy: URLCache.StoragePolicy) {
        target.map { $1.urlProtocol($0, didReceive: response, cacheStoragePolicy: policy) }
    }
    func urlProtocol(_: URLProtocol, didLoad data: Data) {
        target.map { $1.urlProtocol($0, didLoad: data) }
    }
    func urlProtocolDidFinishLoading(_: URLProtocol) {
        target.map { $1.urlProtocolDidFinishLoading($0) }
    }
    func urlProtocol(_: URLProtocol, didFailWithError error: Error) {
        target.map { $1.urlProtocol($0, didFailWithError: error) }
    }
    func urlProtocol(_: URLProtocol, didReceive challenge: URLAuthenticationChallenge) {
        target.map { $1.urlProtocol($0, didReceive: challenge) }
    }
    func urlProtocol(_: URLProtocol, didCancel challenge: URLAuthenticationChallenge) {
        target.map { $1.urlProtocol($0, didCancel: challenge) }
    }
}
