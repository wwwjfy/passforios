//
//  TestPassphraseProvider.swift
//  PassTestSupport
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation
import PassCore
import PassTestKeys

/// Answers passphrase requests with `answer` and records them.
public final class TestPassphraseProvider: PassphraseProvider {
    public struct Request: Equatable {
        public let request: PassphraseRequest
        public let prefill: String?

        public init(request: PassphraseRequest, prefill: String?) {
            self.request = request
            self.prefill = prefill
        }
    }

    private let lock = NSLock()
    private let answer: (PassphraseRequest) -> String?
    private var recordedRequests: [Request] = []

    public init(answer: @escaping (PassphraseRequest) -> String?) {
        self.answer = answer
    }

    /// Answers PGP key requests with the test passphrase of the key.
    public static var testKeys: TestPassphraseProvider {
        TestPassphraseProvider { request in
            guard case let .pgpKey(keyID) = request else {
                return nil
            }
            return requestPGPKeyPassphrase(keyID: keyID)
        }
    }

    public var requests: [Request] {
        lock.withLock { recordedRequests }
    }

    public func passphrase(for request: PassphraseRequest, prefill: String?) -> String? {
        lock.withLock {
            recordedRequests.append(Request(request: request, prefill: prefill))
        }
        return answer(request)
    }
}
