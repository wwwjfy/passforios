//
//  TestPassphraseProvider.swift
//  PassTestSupport
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation
import PassCore
import PassTestKeys
import Synchronization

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

    private let answer: @Sendable (PassphraseRequest) -> String?
    private let recordedRequests = Mutex<[Request]>([])

    public init(answer: @escaping @Sendable (PassphraseRequest) -> String?) {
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
        recordedRequests.withLock { $0 }
    }

    public func passphrase(for request: PassphraseRequest, prefill: String?) -> String? {
        recordedRequests.withLock {
            $0.append(Request(request: request, prefill: prefill))
        }
        return answer(request)
    }
}
