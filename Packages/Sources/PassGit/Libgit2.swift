//
//  Libgit2.swift
//  PassGit
//
//  Created by Mingshen Sun on 8/2/26.
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Foundation

// libgit2 is built by scripts/libgit2_build.sh into an xcframework holding it, libssh2 and the OpenSSL libcrypto
// libssh2 needs.
import Libgit2
import PassCore

// MARK: - Library lifecycle

private let libgit2Initialization: Int32 = git_libgit2_init()

/// Initializes libgit2 once per process. Every entry point into the library has to call this first.
func initializeLibgit2() {
    _ = libgit2Initialization
}

// MARK: - Errors

/// An error reported by libgit2. For network and authentication failures the message includes the one of the underlying
/// library, for instance libssh2.
struct Libgit2Error: LocalizedError {
    let code: Int32
    let category: Int32
    let message: String
    /// Set when the SSH key in use is known not to be encrypted, so that failing to read it is not blamed on the passphrase.
    var isPrivateKeyUnencrypted = false

    var errorDescription: String? { message }

    /// Whether the SSH private key could not be read, which is what a wrong passphrase leads to. libssh2 reports this
    /// before the server is asked, and libgit2 only passes on the message.
    var isUnreadablePrivateKey: Bool {
        category == Int32(GIT_ERROR_SSH.rawValue)
            && message.contains("failed to authenticate SSH session")
            && message.contains("private key")
    }

    /// Whether the passphrase does not unlock the SSH key. libssh2 words this the same as a key it cannot parse at all
    /// (for an encrypted PEM key both read "Unsupported private key file format"), so a key that is not encrypted rules
    /// it out.
    var isWrongPassphrase: Bool {
        isUnreadablePrivateKey && !isPrivateKeyUnencrypted
    }

    static func last(code: Int32) -> Self {
        guard let error = git_error_last(), error.pointee.klass != Int32(GIT_ERROR_NONE.rawValue),
              let message = gitString(error.pointee.message) else {
            return Self(code: code, category: 0, message: "Git error \(code)")
        }
        return Self(code: code, category: error.pointee.klass, message: message)
    }
}

/// A merge that could not be completed automatically.
struct GitMergeConflictError: LocalizedError {
    let paths: [String]

    var errorDescription: String? {
        "MergeConflictError".localize(paths.joined(separator: ", "))
    }
}

public extension Error {
    /// Whether a git operation failed because the passphrase does not unlock the SSH key.
    var isWrongSSHKeyPassphrase: Bool {
        (self as? Libgit2Error)?.isWrongPassphrase ?? false
    }
}

/// Turns a libgit2 return code into a Swift error. Only negative codes are failures.
func gitTry(_ result: Int32) throws {
    guard result >= 0 else {
        throw Libgit2Error.last(code: result)
    }
}

// MARK: - Value conversion

func gitString(_ pointer: UnsafePointer<CChar>?) -> String? {
    pointer.map { String(cString: $0) }
}

private func gitString(_ oid: UnsafePointer<git_oid>) -> String {
    withUnsafeBytes(of: oid.pointee.id) { bytes in
        bytes.map { String(format: "%02x", $0) }.joined()
    }
}

extension GitTransferProgress {
    init(_ progress: git_indexer_progress) {
        self.init(
            receivedObjects: progress.received_objects,
            indexedObjects: progress.indexed_objects,
            totalObjects: progress.total_objects,
            receivedBytes: progress.received_bytes
        )
    }
}

extension GitSignature {
    init?(_ signature: UnsafePointer<git_signature>?) {
        guard let signature = signature?.pointee, let name = gitString(signature.name), let email = gitString(signature.email) else {
            return nil
        }
        self.init(name: name, email: email, time: Date(timeIntervalSince1970: TimeInterval(signature.when.time)))
    }

    /// Hands the libgit2 signature to `body`. Throws if libgit2 rejects the name or email.
    func withLibgit2Signature<T>(_ body: (UnsafePointer<git_signature>) throws -> T) throws -> T {
        initializeLibgit2()
        var signature: UnsafeMutablePointer<git_signature>?
        let offsetInMinutes = Int32(TimeZone.current.secondsFromGMT(for: time) / 60)
        guard git_signature_new(&signature, name, email, git_time_t(time.timeIntervalSince1970), offsetInMinutes) == 0, let signature else {
            throw AppError.gitCreateSignature
        }
        defer { git_signature_free(signature) }
        return try body(signature)
    }
}

public extension GitSignature {
    /// Whether the git backend accepts this name and email.
    var isValid: Bool {
        (try? withLibgit2Signature { _ in }) != nil
    }
}

extension GitCommit {
    init(_ commit: OpaquePointer) {
        self.init(
            sha: gitString(git_commit_id(commit)),
            message: gitString(git_commit_message(commit)),
            date: Date(timeIntervalSince1970: TimeInterval(git_commit_time(commit))),
            author: GitSignature(git_commit_author(commit))
        )
    }
}

// MARK: - Callbacks

/// Carries the Swift handlers of one operation through the `void *payload` of the libgit2 callbacks. It has to be kept
/// alive by the function running the operation.
final class GitCallbackContext {
    let credentialProvider: GitCredentialProvider?
    let transferProgress: TransferProgressHandler?
    let checkoutProgress: CheckoutProgressHandler?
    let pushProgress: PushProgressHandler?

    #if DEBUG
        /// One certificate to accept besides those the system trusts, for the server of the transport tests.
        let pinnedCertificate: Data?
    #endif

    var hasProvidedCredential = false
    var isPushRejected = false

    init(
        options: GitCredentialOptions = GitCredentialOptions(),
        transferProgress: TransferProgressHandler? = nil,
        checkoutProgress: CheckoutProgressHandler? = nil,
        pushProgress: PushProgressHandler? = nil
    ) {
        self.credentialProvider = options.credentialProvider
        self.transferProgress = transferProgress
        self.checkoutProgress = checkoutProgress
        self.pushProgress = pushProgress
        #if DEBUG
            self.pinnedCertificate = options.pinnedCertificate
        #endif
    }

    var payload: UnsafeMutableRawPointer {
        Unmanaged.passUnretained(self).toOpaque()
    }

    static func from(_ payload: UnsafeMutableRawPointer?) -> GitCallbackContext? {
        payload.map { Unmanaged<GitCallbackContext>.fromOpaque($0).takeUnretainedValue() }
    }
}

private func onTransferProgress(progress: UnsafePointer<git_indexer_progress>?, payload: UnsafeMutableRawPointer?) -> Int32 {
    guard let progress, let handler = GitCallbackContext.from(payload)?.transferProgress else {
        return 0
    }
    var stop = false
    handler(GitTransferProgress(progress.pointee), &stop)
    return stop ? GIT_EUSER.rawValue : 0
}

private func onCheckoutProgress(path: UnsafePointer<CChar>?, completedSteps: Int, totalSteps: Int, payload: UnsafeMutableRawPointer?) {
    GitCallbackContext.from(payload)?.checkoutProgress?(
        GitCheckoutProgress(path: gitString(path), completedSteps: UInt(completedSteps), totalSteps: UInt(totalSteps))
    )
}

private func onPushProgress(current: UInt32, total: UInt32, bytes: Int, payload: UnsafeMutableRawPointer?) -> Int32 {
    guard let handler = GitCallbackContext.from(payload)?.pushProgress else {
        return 0
    }
    var stop = false
    handler(GitPushProgress(current: current, total: total, bytes: bytes), &stop)
    return stop ? GIT_EUSER.rawValue : 0
}

/// The remote reports a reference it refused here; the push itself still succeeds.
private func onPushUpdateReference(name _: UnsafePointer<CChar>?, rejection: UnsafePointer<CChar>?, payload: UnsafeMutableRawPointer?) -> Int32 {
    if rejection != nil {
        GitCallbackContext.from(payload)?.isPushRejected = true
    }
    return 0
}

/// libgit2 refuses an SSH host key that is not in a known_hosts file, and iOS has none. The app has never verified host
/// keys, so they are accepted. For TLS certificates, passing through keeps the verdict of the system's trust store.
private func onCertificateCheck(
    certificate: UnsafeMutablePointer<git_cert>?,
    isValid _: Int32,
    host _: UnsafePointer<CChar>?,
    payload: UnsafeMutableRawPointer?
) -> Int32 {
    guard let certificate else {
        return GIT_PASSTHROUGH.rawValue
    }
    if certificate.pointee.cert_type == GIT_CERT_HOSTKEY_LIBSSH2 {
        return 0
    }
    #if DEBUG
        if certificate.pointee.cert_type == GIT_CERT_X509, let pinned = GitCallbackContext.from(payload)?.pinnedCertificate {
            let presented = UnsafeRawPointer(certificate).assumingMemoryBound(to: git_cert_x509.self).pointee
            if Data(bytes: presented.data, count: presented.len) == pinned {
                return 0
            }
        }
    #endif
    return GIT_PASSTHROUGH.rawValue
}

private func onCredentialRequest(
    credential: UnsafeMutablePointer<UnsafeMutablePointer<git_credential>?>?,
    url _: UnsafePointer<CChar>?,
    userName _: UnsafePointer<CChar>?,
    allowedTypes: UInt32,
    payload: UnsafeMutableRawPointer?
) -> Int32 {
    guard let context = GitCallbackContext.from(payload), let provider = context.credentialProvider else {
        return failCredentialRequest(message: "GitAuthenticationRequired.")
    }
    // Asked for on its own, before the credential, when an SSH URL has no user name.
    if allowedTypes == GIT_CREDENTIAL_USERNAME.rawValue, let userName = provider.userName {
        return git_credential_username_new(credential, userName)
    }
    guard let spec = provider.nextCredential() else {
        return failCredentialRequest(message: context.hasProvidedCredential ? "GitAuthenticationFailed." : "GitAuthenticationRequired.")
    }
    context.hasProvidedCredential = true
    switch spec {
    case let .userPassPlaintext(userName, password):
        return git_credential_userpass_plaintext_new(credential, userName, password)
    case let .sshKeyMemory(userName, publicKey, privateKey, passphrase):
        return git_credential_ssh_key_memory_new(credential, userName, publicKey, privateKey, passphrase)
    }
}

/// Sets the message libgit2 reports, which would otherwise be left over from something else.
private func failCredentialRequest(message: String) -> Int32 {
    git_error_set_str(Int32(GIT_ERROR_CALLBACK.rawValue), message.localize())
    return GIT_EUSER.rawValue
}

// MARK: - Options

func gitCheckoutOptions(strategy: git_checkout_strategy_t, context: GitCallbackContext? = nil) throws -> git_checkout_options {
    var options = git_checkout_options()
    try gitTry(git_checkout_options_init(&options, UInt32(GIT_CHECKOUT_OPTIONS_VERSION)))
    options.checkout_strategy = strategy.rawValue
    if let context {
        options.progress_cb = onCheckoutProgress
        options.progress_payload = context.payload
    }
    return options
}

func gitFetchOptions(context: GitCallbackContext) throws -> git_fetch_options {
    var options = git_fetch_options()
    try gitTry(git_fetch_options_init(&options, UInt32(GIT_FETCH_OPTIONS_VERSION)))
    options.callbacks.transfer_progress = onTransferProgress
    options.callbacks.certificate_check = onCertificateCheck
    options.callbacks.credentials = onCredentialRequest
    options.callbacks.payload = context.payload
    return options
}

func gitPushOptions(context: GitCallbackContext) throws -> git_push_options {
    var options = git_push_options()
    try gitTry(git_push_options_init(&options, UInt32(GIT_PUSH_OPTIONS_VERSION)))
    options.callbacks.push_transfer_progress = onPushProgress
    options.callbacks.push_update_reference = onPushUpdateReference
    options.callbacks.certificate_check = onCertificateCheck
    options.callbacks.credentials = onCredentialRequest
    options.callbacks.payload = context.payload
    return options
}
