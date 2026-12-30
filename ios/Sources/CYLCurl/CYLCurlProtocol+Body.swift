// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from
// Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlProtocol+Body.swift
//  CYLCurl
//
//  The request body, the client thread and cleanup.
//

import Foundation
import CYLCurlShim

extension CYLCurlProtocol {
    /// libcurl is about to send a request: the first one, a redirect target or a retry. A pause of the body it sent
    /// before is over, as after a 303 the body is never asked for again.
    func willSendRequest() {
        bodyPaused = false
        hopAnswered = false
    }

    func readBody(into buffer: UnsafeMutableRawPointer, maxLength: Int) -> Int {
        bodyPaused = false
        guard let inputStream, !shouldCancel.value else {
            return Int(CURL_READFUNC_ABORT)
        }

        // After a rewind (`seekBody`) the bytes that were read already come from the copy.
        if bodyPosition < bodyReplay.count {
            let count = min(maxLength, bodyReplay.count - bodyPosition)
            bodyReplay.copyBytes(to: buffer.assumingMemoryBound(to: UInt8.self), from: bodyPosition..<(bodyPosition + count))
            bodyPosition += count
            if !bodyReplayable, bodyPosition >= bodyReplay.count {  // sent: the copy is not needed any more
                bodyReplay = Data()
                bodyPosition = 0
            }
            totalBytesSent += Int64(count)
            uploadProgressUpdateBlock?(observedRequest, Int64(count), totalBytesSent, totalBytesExpected)
            return count
        }

        if inputStream.streamStatus == .notOpen {
            inputStream.open()
        }

        // `read` would block the network thread, and with it every transfer, until the stream has something.
        if !Self.canRead(inputStream) {
            bodyPaused = true
            lastMoved = .now()
            return Int(CURL_READFUNC_PAUSE)
        }

        let bytesRead = inputStream.read(buffer.assumingMemoryBound(to: UInt8.self), maxLength: maxLength)
        if bytesRead < 0 {
            // The request ends with the error of the stream, not with the abort (-999) that stopping the transfer causes.
            redirectFailure = inputStream.streamError as NSError?
                ?? NSError(domain: NSURLErrorDomain, code: NSURLErrorRequestBodyStreamExhausted)
            return Int(CURL_READFUNC_ABORT)
        }
        if bytesRead == 0 {
            bodyReached = true
        } else if bodyReplayable {
            if bodyReplay.count + bytesRead <= kCYLCurlMaxReplayBodyBytes {
                bodyReplay.append(buffer.assumingMemoryBound(to: UInt8.self), count: bytesRead)
                bodyPosition = bodyReplay.count
                // With a declared length libcurl never asks for the end of data: the last byte is the end.
                if totalBytesExpected >= 0, bodyReplay.count >= totalBytesExpected { bodyReached = true }
            } else {
                bodyReplayable = false
                bodyReplay = Data()
                bodyPosition = 0
            }
        }

        totalBytesSent += Int64(bytesRead)

        uploadProgressUpdateBlock?(observedRequest, Int64(bytesRead), totalBytesSent, totalBytesExpected)

        return bytesRead
    }

    static func hasControlCharacter(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0.value < 32 && $0 != "\t" || $0.value == 127 }
    }

    // At its end or after a failure a stream has no bytes, and `read` returns at once with that answer.
    private static func canRead(_ stream: InputStream) -> Bool {
        stream.hasBytesAvailable || [.atEnd, .closed, .error].contains(stream.streamStatus)
    }

    /// For the network thread.
    var bodyState: CYLCurlBodyState {
        guard bodyPaused, let inputStream else { return .flowing }
        // After a rewind the bytes of the copy can be sent whatever the stream has.
        if bodyPosition < bodyReplay.count || Self.canRead(inputStream) { return .ready }
        let silent = Double(DispatchTime.now().uptimeNanoseconds - lastMoved.uptimeNanoseconds) / 1e9
        return idleLimit > 0 && silent >= Double(idleLimit) ? .expired : .waiting
    }

    /// [EN] libcurl rewinds the body (307/308 redirect, retry on a new connection): possible as far as it was kept.
    /// [CN] libcurl 需要回退请求体（307/308 重定向、在新连接上重试）：只要请求体仍保留着就可以。
    func seekBody(offset: Int64, origin: Int32) -> Int32 {
        guard origin == SEEK_SET, bodyReplayable, offset >= 0, offset <= Int64(bodyReplay.count) else {
            return Int32(CURL_SEEKFUNC_CANTSEEK)
        }
        bodyPosition = Int(offset)
        totalBytesSent = offset
        return Int32(CURL_SEEKFUNC_OK)
    }

    var isCancelRequested: Bool {
        return shouldCancel.value
    }

    // MARK: - 调度线程封装与清理

    @objc(_invokeBlockOnClientThread:)
    func invokeBlockOnClientThread(_ box: Any) {
        (box as? CYLCurlBox<() -> Void>)?.value()
    }

    func invokeOnClientThread(_ block: @escaping () -> Void) {
        guard let clientThread else { return }
        if Thread.current === clientThread {
            block()
            return
        }
        // 必须在协议调度线程/RunLoop模式下执行所有 client 回调，避免CFNetwork内部状态被跨线程访问导致竞态
        perform(#selector(invokeBlockOnClientThread(_:)),
                on: clientThread,
                with: CYLCurlBox(block),
                waitUntilDone: false,
                modes: clientRunLoopModes.isEmpty ? [RunLoop.Mode.default.rawValue] : clientRunLoopModes)
    }

    func cleanupIfNeeded() {
        if !cleanedUp.setIfNeeded() {
            return
        }
        // easy 句柄由 Manager 在 curl_multi_remove_handle 之后统一销毁
        if let inputStream {
            if inputStream.streamStatus == .open {
                inputStream.close()
            }
            self.inputStream = nil
        }
        if requestHeaderFields != nil {
            curl_slist_free_all(requestHeaderFields)
            requestHeaderFields = nil
        }
        if resolveList != nil {
            curl_slist_free_all(resolveList)
            resolveList = nil
        }
        if mappedResolveList != nil {
            curl_slist_free_all(mappedResolveList)
            mappedResolveList = nil
        }
        easyHandle = nil
    }
}
