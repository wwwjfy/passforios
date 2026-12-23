//
//  CredentialProviderTest.swift
//  passAutoFillExtensionTests
//

import AuthenticationServices
import PassCore
import PassGit
import PassServices
import PassStorage
import UIKit
import XCTest

@MainActor
final class CredentialProviderTest: XCTestCase {
    private final class RequestSpy: CredentialRequestCompleting {
        var credentials: [ASPasswordCredential] = []
        var cancelErrors: [Error] = []

        func completeRequest(withSelectedCredential credential: ASPasswordCredential, completionHandler _: ((Bool) -> Void)?) {
            credentials.append(credential)
        }

        func cancelRequest(withError error: Error) {
            cancelErrors.append(error)
        }
    }

    private final class IdentityStoreSpy: CredentialIdentityStoring {
        var saved: [[ASPasswordCredentialIdentity]] = []

        func saveIfEnabled(_ identities: [ASPasswordCredentialIdentity]) {
            saved.append(identities)
        }
    }

    private let viewController = UIViewController()
    private let request = RequestSpy()
    private let identityStore = IdentityStoreSpy()
    private let service = ASCredentialServiceIdentifier(identifier: "https://github.com/login", type: .URL)
    private var decryptedPaths: [String] = []
    private var decryptControllers: [UIViewController] = []
    private var decryptInteractions: [Bool] = []
    private var afterDecryption: [Password] = []

    private func makeProvider(plainText: String = "secret\nusername: alice", fails: Bool = false) -> CredentialProvider {
        CredentialProvider(
            viewController: viewController,
            extensionContext: request,
            identityStore: identityStore,
            decrypt: { controller, path, allowsUserInteraction, completion, failure in
                self.decryptControllers.append(controller)
                self.decryptedPaths.append(path)
                self.decryptInteractions.append(allowsUserInteraction)
                if fails {
                    failure()
                } else {
                    completion(Password(name: "login", path: path, plainText: plainText))
                }
            },
            afterDecryption: { self.afterDecryption.append($0) }
        )
    }

    func testCredentialsForIdentityDecryptsRecordAndCompletesRequest() throws {
        let provider = makeProvider()
        let identity = ASPasswordCredentialIdentity(serviceIdentifier: service, user: "alice", recordIdentifier: "web/github.gpg")

        provider.credentials(for: identity, allowsUserInteraction: true)

        XCTAssertEqual(decryptedPaths, ["web/github.gpg"])
        XCTAssertTrue(decryptControllers.first === viewController)
        let credential = try XCTUnwrap(request.credentials.first)
        XCTAssertEqual(request.credentials.count, 1)
        XCTAssertEqual(credential.user, "alice")
        XCTAssertEqual(credential.password, "secret")
        XCTAssertEqual(afterDecryption.map(\.path), ["web/github.gpg"])
        XCTAssertTrue(identityStore.saved.isEmpty)
    }

    func testCredentialsForIdentityWithoutRecordCancelsRequest() throws {
        let provider = makeProvider()
        let identity = ASPasswordCredentialIdentity(serviceIdentifier: service, user: "alice", recordIdentifier: nil)

        provider.credentials(for: identity, allowsUserInteraction: true)

        XCTAssertTrue(decryptedPaths.isEmpty)
        XCTAssertTrue(request.credentials.isEmpty)
        XCTAssertTrue(afterDecryption.isEmpty)
        let error = try XCTUnwrap(request.cancelErrors.first as? ASExtensionError)
        XCTAssertEqual(request.cancelErrors.count, 1)
        XCTAssertEqual(error.code, .credentialIdentityNotFound)
    }

    func testAFailureWithoutUserInteractionAsksForIt() throws {
        let provider = makeProvider(fails: true)
        let identity = ASPasswordCredentialIdentity(serviceIdentifier: service, user: "alice", recordIdentifier: "web/github.gpg")

        provider.credentials(for: identity, allowsUserInteraction: false)

        XCTAssertEqual(decryptInteractions, [false])
        XCTAssertTrue(request.credentials.isEmpty)
        XCTAssertTrue(afterDecryption.isEmpty)
        let error = try XCTUnwrap(request.cancelErrors.first as? ASExtensionError)
        XCTAssertEqual(request.cancelErrors.count, 1)
        XCTAssertEqual(error.code, .userInteractionRequired)
    }

    func testAFailureWithUserInteractionEndsTheRequest() throws {
        let provider = makeProvider(fails: true)
        let identity = ASPasswordCredentialIdentity(serviceIdentifier: service, user: "alice", recordIdentifier: "web/github.gpg")

        provider.credentials(for: identity, allowsUserInteraction: true)

        XCTAssertEqual(decryptInteractions, [true])
        XCTAssertTrue(request.credentials.isEmpty)
        let error = try XCTUnwrap(request.cancelErrors.first as? ASExtensionError)
        XCTAssertEqual(request.cancelErrors.count, 1)
        XCTAssertEqual(error.code, .failed)
    }

    func testAFailureFromTheListLeavesTheRequestOpen() {
        let provider = makeProvider(fails: true)
        provider.identifier = service

        provider.persistAndProvideCredentials(with: "web/github.gpg")

        XCTAssertEqual(decryptInteractions, [true])
        XCTAssertTrue(request.credentials.isEmpty)
        XCTAssertTrue(request.cancelErrors.isEmpty)
        XCTAssertTrue(identityStore.saved.isEmpty)
    }

    func testPersistAndProvideSavesIdentityForServiceAndCompletesRequest() throws {
        let provider = makeProvider()
        provider.identifier = service

        provider.persistAndProvideCredentials(with: "web/github.gpg")

        XCTAssertEqual(decryptedPaths, ["web/github.gpg"])
        let saved = try XCTUnwrap(identityStore.saved.first)
        XCTAssertEqual(identityStore.saved.count, 1)
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved.first?.serviceIdentifier.identifier, "https://github.com/login")
        XCTAssertEqual(saved.first?.serviceIdentifier.type, .URL)
        XCTAssertEqual(saved.first?.user, "alice")
        XCTAssertEqual(saved.first?.recordIdentifier, "web/github.gpg")
        XCTAssertEqual(request.credentials.map(\.user), ["alice"])
        XCTAssertEqual(request.credentials.map(\.password), ["secret"])
        XCTAssertEqual(afterDecryption.count, 1)
    }

    func testPersistAndProvideWithoutServiceOnlyCompletesRequest() {
        let provider = makeProvider()

        provider.persistAndProvideCredentials(with: "web/github.gpg")

        XCTAssertTrue(identityStore.saved.isEmpty)
        XCTAssertEqual(request.credentials.map(\.password), ["secret"])
        XCTAssertEqual(afterDecryption.count, 1)
    }

    func testUsernameFallsBackToPasswordName() {
        let provider = makeProvider(plainText: "secret")
        provider.identifier = service

        provider.persistAndProvideCredentials(with: "web/github.gpg")

        XCTAssertEqual(request.credentials.map(\.user), ["github"])
        XCTAssertEqual(identityStore.saved.first?.first?.user, "github")
    }

    func testCredentialFromPasswordUsesLoginField() {
        let password = Password(name: "site", path: "site.gpg", plainText: "pw\nlogin: bob")

        let credential = ASPasswordCredential.from(password)

        XCTAssertEqual(credential.user, "bob")
        XCTAssertEqual(credential.password, "pw")
    }
}
