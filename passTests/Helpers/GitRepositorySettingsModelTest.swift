//
//  GitRepositorySettingsModelTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassGit
import PassStorage
import SwiftUI
import XCTest

@testable import Pass

@MainActor
final class GitRepositorySettingsModelTest: XCTestCase {
    private struct NoPassphrase: PassphraseProvider {
        func passphrase(for _: PassphraseRequest, prefill _: String?) -> String? {
            nil
        }
    }

    private struct TestSSHKeyImporter: SSHKeyImporter {
        static let keySource = KeySource.armor
        static let label = "test"
        let keychain: InMemoryAppKeychain

        func isReadyToUse() -> Bool {
            true
        }

        func importKeys() {
            keychain.add(string: "key", for: SSHKey.PRIVATE.getKeychainKey())
        }
    }

    private typealias Model = GitRepositorySettingsModel

    private var test: TestEnvironment!
    private let progress = RecordingProgressPresenter()

    override func setUp() async throws {
        try await super.setUp()
        test = TestEnvironment()
    }

    override func tearDown() async throws {
        test.removeRepository()
        test = nil
        try await super.tearDown()
    }

    private func makeModel() -> Model {
        Model(environment: test.environment, progressPresenter: progress) { _ in NoPassphrase() }
    }

    func testCloneRequestTrimsAndTakesTheUserFromTheURL() throws {
        let request = try Model.cloneRequest(url: " https://alice@example.com/repo.git ", branch: " main ", username: "alice").get()

        XCTAssertEqual(request, Model.CloneRequest(url: URL(string: "https://alice@example.com/repo.git")!, branch: "main", username: "alice"))
        XCTAssertEqual(try Model.cloneRequest(url: "git@example.com:repo.git", branch: "main", username: " bob ").get().username, "bob")
        XCTAssertEqual(try Model.cloneRequest(url: "file:///tmp/repo", branch: "main", username: "").get().url.scheme, "file")
    }

    func testCloneRequestRejectsIncompleteForms() {
        XCTAssertEqual(Model.cloneRequest(url: "", branch: "main", username: "a"), .failure(CloneRequestError("SetGitRepositoryUrl".localize())))
        XCTAssertEqual(Model.cloneRequest(url: "https://example.com/r", branch: "  ", username: "a"), .failure(CloneRequestError("SpecifyBranchName.".localize())))
        XCTAssertEqual(
            Model.cloneRequest(url: "ssh://alice@example.com/r", branch: "main", username: "bob"),
            .failure(CloneRequestError("CheckEnteredUsername.".localize()))
        )
        XCTAssertEqual(Model.cloneRequest(url: "ftp://example.com/r", branch: "main", username: "a"), .failure(CloneRequestError("Protocol is not supported")))
    }

    func testStartsWithTheStoredSettings() {
        test.settings.gitURL = URL(string: "https://example.com/repo.git")!
        test.settings.gitBranchName = "dev"
        test.settings.gitUsername = "alice"
        test.settings.gitAuthenticationMethod = .password

        let model = makeModel()

        XCTAssertEqual(model.url, "https://example.com/repo.git")
        XCTAssertEqual(model.branch, "dev")
        XCTAssertEqual(model.username, "alice")
        XCTAssertEqual(model.authenticationMethod, .password)
        XCTAssertFalse(model.hasSSHKey)
    }

    func testSavingAnIncompleteFormShowsWhy() {
        let model = makeModel()
        model.branch = ""

        model.save()

        XCTAssertEqual(model.alert?.title, "CannotSave".localize())
        XCTAssertNil(model.prompt)
    }

    func testSSHKeyCannotBeSelectedWithoutAKey() {
        test.settings.gitAuthenticationMethod = .key
        let model = makeModel()

        model.select(.key)

        XCTAssertEqual(model.alert?.title, "CannotSelectSshKey".localize())
        XCTAssertEqual(model.authenticationMethod, .password)
        XCTAssertEqual(test.settings.gitAuthenticationMethod, .password)
    }

    func testImportingAnSSHKeySelectsIt() async {
        let model = makeModel()

        await model.importSSHKey(using: TestSSHKeyImporter(keychain: test.keychain))

        XCTAssertTrue(model.hasSSHKey)
        XCTAssertEqual(model.authenticationMethod, .key)
        XCTAssertEqual(test.settings.gitSSHKeySource, .armor)
        XCTAssertTrue(model.canRemoveSSHKey)
        XCTAssertEqual(progress.calls.first, .success("Imported".localize()))
    }

    func testRemovingTheSSHKeySelectsThePassword() async {
        let model = makeModel()
        await model.importSSHKey(using: TestSSHKeyImporter(keychain: test.keychain))

        model.removeSSHKey()

        XCTAssertFalse(model.hasSSHKey)
        XCTAssertEqual(model.authenticationMethod, .password)
        XCTAssertNil(test.settings.gitSSHKeySource)
        XCTAssertFalse(model.canRemoveSSHKey)
    }

    func testNotSavingTheCredentialForgetsIt() {
        let model = makeModel()
        var saved = false
        model.onSave = { saved = true }
        test.environment.passwordStore.gitPassword = "secret"

        model.saveCredential(false)

        XCTAssertTrue(saved)
        XCTAssertFalse(test.settings.isRememberGitCredentialPassphraseOn)
        XCTAssertNil(test.environment.passwordStore.gitPassword)
    }

    func testSavingTheCredentialKeepsIt() {
        let model = makeModel()
        test.environment.passwordStore.gitPassword = "secret"

        model.saveCredential(true)

        XCTAssertTrue(test.settings.isRememberGitCredentialPassphraseOn)
        XCTAssertEqual(test.environment.passwordStore.gitPassword, "secret")
    }

    func testClosingAPromptKeepsTheOneThatFollowedIt() {
        let model = makeModel()
        let request = Model.CloneRequest(url: URL(fileURLWithPath: "/repo"), branch: "main", username: "git")
        let prompt = Binding(get: { model.prompt }, set: { model.prompt = $0 })

        model.prompt = .overwrite(request)
        let overwriteShown = isPresented(prompt)
        model.prompt = .saveCredential
        overwriteShown.wrappedValue = false
        XCTAssertEqual(model.prompt, .saveCredential)

        let credentialShown = isPresented(prompt)
        credentialShown.wrappedValue = false
        XCTAssertNil(model.prompt)
    }

    func testFailedCloneShowsTheErrorAndKeepsTheForm() async {
        let model = makeModel()
        var saved = false
        model.onSave = { saved = true }
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

        await model.clone(Model.CloneRequest(url: missing, branch: "main", username: "git"))

        XCTAssertFalse(saved)
        XCTAssertEqual(model.alert?.title, "Error".localize())
        XCTAssertNil(model.prompt)
        XCTAssertEqual(test.settings.gitURL, missing)
        XCTAssertEqual(test.settings.gitBranchName, "main")
        XCTAssertFalse(test.environment.passwordStore.repositoryExists())
    }
}
