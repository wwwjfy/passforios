//
//  TestPassphraseProvider.swift
//  passKitTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation
import PassTestKeys

@testable import passKit

/// Answers passphrase requests with `answer` and records them.
final class TestPassphraseProvider: PassphraseProvider {
    struct Request: Equatable {
        let request: PassphraseRequest
        let prefill: String?
    }

    private let lock = NSLock()
    private let answer: (PassphraseRequest) -> String?
    private var recordedRequests: [Request] = []

    init(answer: @escaping (PassphraseRequest) -> String?) {
        self.answer = answer
    }

    /// Answers PGP key requests with the test passphrase of the key.
    static var testKeys: TestPassphraseProvider {
        TestPassphraseProvider { request in
            guard case let .pgpKey(keyID) = request else {
                return nil
            }
            return requestPGPKeyPassphrase(keyID: keyID)
        }
    }

    var requests: [Request] {
        lock.withLock { recordedRequests }
    }

    func passphrase(for request: PassphraseRequest, prefill: String?) -> String? {
        lock.withLock {
            recordedRequests.append(Request(request: request, prefill: prefill))
        }
        return answer(request)
    }
}
