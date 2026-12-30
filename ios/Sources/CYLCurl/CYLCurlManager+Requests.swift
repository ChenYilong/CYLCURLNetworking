// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from
// Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlManager+Requests.swift
//  CYLCurl
//
//  What the network thread does with the pool and new requests.
//

import Foundation
import CYLCurlShim

extension CYLCurlManager {
    // A connection can die without a reset (Wi-Fi to mobile data, a NAT that drops the flow), and libcurl 8.24.0 keeps a
    // multiplexed one in the pool after a transfer on it ended early: the next request would take it and time out too.
    // Running transfers go on; only idle connections are closed and busy ones are not handed out again. The DNS cache is
    // left alone: clearing it would remove the permanent entries of host mappings from under running requests.
    func dropPooledConnections() {
        cylcurl_multi_setopt_long(multiHandle, CURLMOPT_NETWORK_CHANGED, Int(CURLMNWC_CLEAR_CONNS))
    }

    // libcurl refuses curl_multi_setopt while another multi call runs, so only this thread makes it.
    func applyMaxConcurrentStreams(_ maxStreams: Int) {
        let result = cylcurl_multi_setopt_long(multiHandle, CURLMOPT_MAX_CONCURRENT_STREAMS, maxStreams)
        if result == CURLM_OK {
            condition.lock()
            acceptedMaxConcurrentStreams = maxStreams
            condition.unlock()
            cylLogInfo("EC-Manager", "Set max concurrent streams per connection to \(maxStreams)")
        } else {
            cylLogError("EC-Manager", "Failed to set max concurrent streams: \(String(cString: curl_multi_strerror(result)))")
        }
    }

    func addRequests(_ requests: [CYLCurlRequest]) {
        for request in requests {
            request.ownerTimedOutBeforeStart = request.ownerTimedOut()
            let addResult = curl_multi_add_handle(multiHandle, request.easy)
            if addResult != CURLM_OK {
                let message = String(cString: curl_multi_strerror(addResult))
                cylLogError("EC-Manager", "Failed to add easy handle: \(message)")

                let error = wrappedError(code: Int(addResult.rawValue), userInfo: [NSLocalizedDescriptionKey: message])

                curl_easy_cleanup(request.easy)

                let completion = request.completion
                DispatchQueue.global(qos: .default).async {
                    completion(false, error, nil)
                }
                continue
            }

            requestsByHandle[request.easy] = request
            cylLogDebug("EC-Manager", "Easy handle added to multi handle successfully (total running: \(requestsByHandle.count))")
        }
    }
}
