//
//  PasswordDetailModelTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassGit
import PassServices
import PassStorage
import XCTest

@testable import Pass

@MainActor
final class PasswordDetailModelTest: XCTestCase {
    private struct FixedPassphrase: PassphraseProvider {
        let passphrase: String

        func passphrase(for _: PassphraseRequest, prefill _: String?) -> String? {
            passphrase
        }
    }

    /// Counts the prompts and answers them only when told to.
    @MainActor
    private final class HeldPassphrase: PassphraseProvider {
        private(set) var prompts = 0
        private var pending: [CheckedContinuation<String?, Never>] = []

        nonisolated init() {}

        func passphrase(for _: PassphraseRequest, prefill _: String?) async -> String? {
            prompts += 1
            return await withCheckedContinuation { pending.append($0) }
        }

        func answer(_ passphrase: String?) {
            pending.forEach { $0.resume(returning: passphrase) }
            pending = []
        }
    }

    /// A pull that stops in the middle, keeping the repository queue busy, until it is released.
    private final class HeldPull: Sendable {
        private let started = DispatchSemaphore(value: 0)
        private let released = DispatchSemaphore(value: 0)
        private let task: Task<Void, any Error>

        init(into store: PasswordStore) {
            self.task = Task { [started, released] in
                try await store.pullRepository(options: GitCredentialOptions()) { _, _ in
                    started.signal()
                    released.wait()
                    released.signal()
                }
            }
        }

        func waitUntilStarted() async {
            await withCheckedContinuation { continuation in
                DispatchQueue.global().async { [started] in
                    XCTAssertEqual(started.wait(timeout: .now() + 5), .success)
                    continuation.resume()
                }
            }
        }

        func finish() async throws {
            released.signal()
            try await task.value
        }
    }

    private final class Navigation {
        var edited: [Password] = []
        var shownRaw: [Password] = []
        var opened: [URL] = []
        var leaves = 0
        var leavesToRoot = 0
    }

    private static let totp = "otpauth://totp/test?secret=JBSWY3DPEHPK3PXP"
    private static let hotp = "otpauth://hotp/test?secret=JBSWY3DPEHPK3PXP&counter=1"

    private var test: TestEnvironment!
    private var progress: RecordingProgressPresenter!
    private var navigation: Navigation!
    private var remote: TestEnvironment?

    override func setUp() async throws {
        try await super.setUp()
        test = TestEnvironment(withRepository: true)
        progress = RecordingProgressPresenter()
        navigation = Navigation()
        try await test.environment.pgpAgent.importKeys(publicArmoredKey: PGP_RSA2048_PUBLIC_KEY, privateArmoredKey: PGP_RSA2048_PRIVATE_KEY)
    }

    override func tearDown() async throws {
        test.removeRepository()
        test = nil
        remote?.removeRepository()
        remote = nil
        try await super.tearDown()
    }

    private func makeModel(
        plainText: String,
        passphrase: String = "passforios",
        passphraseProvider: PassphraseProvider? = nil,
        supportsYubiKey: Bool = false,
        yubiKeyDecrypt: @escaping PasswordDetailModel.YubiKeyDecrypt = { _, _ in Data() }
    ) async throws -> PasswordDetailModel {
        let password = Password(name: "github", path: "github.gpg", plainText: plainText)
        let added = try await test.environment.passwordStore.add(password: password)
        let entity = try XCTUnwrap(added)
        let model = PasswordDetailModel(
            environment: test.environment,
            entity: entity,
            progressPresenter: progress,
            makePassphraseProvider: { passphraseProvider ?? FixedPassphrase(passphrase: passphrase) },
            supportsYubiKey: supportsYubiKey,
            yubiKeyDecrypt: yubiKeyDecrypt
        )
        var modelNavigation = PasswordDetailModel.Navigation()
        modelNavigation.edit = { [navigation] in navigation?.edited.append($0) }
        modelNavigation.showRaw = { [navigation] in navigation?.shownRaw.append($0) }
        modelNavigation.open = { [navigation] in navigation?.opened.append($0) }
        modelNavigation.leave = { [navigation] in navigation?.leaves += 1 }
        modelNavigation.leaveToRoot = { [navigation] in navigation?.leavesToRoot += 1 }
        model.navigation = modelNavigation
        return model
    }

    private func titles(_ section: PasswordDetailModel.Section) -> [String] {
        section.fields.map(\.title)
    }

    private func field(_ title: String, in model: PasswordDetailModel) throws -> PasswordDetailModel.Field {
        try XCTUnwrap(model.sections.flatMap(\.fields).first { $0.title == title })
    }

    private func decryptAgain(_ model: PasswordDetailModel) async throws -> String {
        let entity = try XCTUnwrap(model.entity)
        return try await test.environment.passwordStore.decrypt(passwordEntity: entity, passphraseProvider: FixedPassphrase(passphrase: "passforios")).plainText
    }

    func testDecryptShowsTheFieldsInSections() async throws {
        let model = try await makeModel(plainText: "secret\nusername: octocat\nurl: https://github.com\nnote: hi\n")
        XCTAssertNil(model.password)

        await model.decrypt()

        XCTAssertEqual(model.sections.map(\.id), ["main", "additions"])
        XCTAssertEqual(titles(model.sections[0]), ["username", "password"])
        XCTAssertEqual(model.sections[0].fields.map(\.content), ["octocat", "secret"])
        XCTAssertEqual(titles(model.sections[1]), ["url", "note"])
        XCTAssertEqual(model.sections[1].header, "Additions".localize())
        XCTAssertEqual(model.name, "github ↻")
        XCTAssertEqual(model.lastUpdated, "JustNow".localize())
        XCTAssertEqual(model.numberOfHiddenFields, 0)
    }

    func testHiddenFieldsAreLeftOutAndCounted() async throws {
        test.settings.isHideUnknownOn = true
        test.settings.isHideOTPOn = true
        let model = try await makeModel(plainText: "secret\njust a line\n\(Self.totp)\nnote: hi\n")

        await model.decrypt()

        XCTAssertEqual(model.sections.map(\.id), ["main", PasswordDetailModel.Section.oneTimePasswordID, "additions"])
        XCTAssertEqual(titles(model.sections[2]), ["note"])
        XCTAssertEqual(model.numberOfHiddenFields, 2)
    }

    func testPasswordAndHOTPStayConcealedUntilRevealed() async throws {
        let model = try await makeModel(plainText: "secret\n\(Self.hotp)\n")
        await model.decrypt()
        let password = try field("password", in: model)
        let hotp = try XCTUnwrap(model.sections.first { $0.id == PasswordDetailModel.Section.oneTimePasswordID }?.fields.first)

        XCTAssertEqual(password.kind, .password)
        XCTAssertEqual(hotp.kind, .hotp)
        XCTAssertEqual(model.displayedContent(of: password), Globals.passwordDots)
        XCTAssertEqual(model.displayedContent(of: hotp), Globals.oneTimePasswordDots)

        model.toggleReveal(password)
        XCTAssertEqual(model.displayedContent(of: password), "secret")
        XCTAssertEqual(model.displayedContent(of: hotp), Globals.oneTimePasswordDots)

        model.toggleReveal(password)
        XCTAssertEqual(model.displayedContent(of: password), Globals.passwordDots)
    }

    func testFieldKinds() {
        func kind(_ title: String) -> PasswordDetailModel.FieldKind {
            PasswordDetailModel.Field(id: "", title: title, content: "").kind
        }
        XCTAssertEqual(kind("Password"), .password)
        XCTAssertEqual(kind("HmacBased".localize()), .hotp)
        XCTAssertEqual(kind("Login URL"), .url)
        XCTAssertEqual(kind("username"), .other)
    }

    func testCopyUsesThePasteboard() async throws {
        let model = try await makeModel(plainText: "secret\nusername: octocat\n")
        await model.decrypt()

        try model.copy(field("username", in: model))

        XCTAssertEqual(test.pasteboard.copied, ["octocat"])
    }

    func testOpeningALinkCopiesThePasswordAndOpensTheWebAddress() async throws {
        let model = try await makeModel(plainText: "secret\nurl: github.com\n")
        await model.decrypt()

        try model.openLink(of: field("url", in: model))

        XCTAssertEqual(test.pasteboard.copied, ["secret"])
        XCTAssertEqual(navigation.opened, [URL(string: "https://github.com")!])
        XCTAssertEqual(PasswordDetailModel.webAddress(from: "HTTP://example.com"), "HTTP://example.com")
        XCTAssertEqual(PasswordDetailModel.webAddress(from: "example.com/login"), "https://example.com/login")
    }

    func testTheTOTPRefreshesUntilItsTaskIsCancelled() async throws {
        let model = try await makeModel(plainText: "secret\n\(Self.totp)\n")
        await model.decrypt()
        let otpSection = try XCTUnwrap(model.sections.first { $0.id == PasswordDetailModel.Section.oneTimePasswordID })

        model.refreshOneTimePassword()

        let refreshed = try XCTUnwrap(model.sections.first { $0.id == PasswordDetailModel.Section.oneTimePasswordID })
        XCTAssertEqual(refreshed.fields.map(\.id), otpSection.fields.map(\.id))
        XCTAssertEqual(refreshed.fields.first?.content.count, 6)

        let refreshing = Task { await model.refreshOneTimePasswordEverySecond() }
        refreshing.cancel()
        await refreshing.value
    }

    func testNextHOTPCopiesTheCodeAndCommitsTheCounter() async throws {
        let model = try await makeModel(plainText: "secret\n\(Self.hotp)\n")
        await model.decrypt()

        await model.copyNextHOTP()

        let copied = try XCTUnwrap(test.pasteboard.copied.compactMap(\.self).last)
        XCTAssertEqual(copied.count, 6)
        XCTAssertEqual(model.sections.first { $0.id == PasswordDetailModel.Section.oneTimePasswordID }?.fields.first?.content, copied)
        XCTAssertEqual(progress.calls, [.success("PasswordCopied".localize() | "CounterUpdated".localize()), .dismiss(1, hasCompletion: false)])
        let stored = try await decryptAgain(model)
        XCTAssertTrue(stored.contains("counter=2"), stored)
    }

    func testATapWhileTheCounterIsCommittedIsIgnored() async throws {
        let model = try await makeModel(plainText: "secret\n\(Self.hotp)\n")
        await model.decrypt()

        async let first: Void = model.copyNextHOTP()
        async let second: Void = model.copyNextHOTP()
        _ = await (first, second)

        XCTAssertEqual(test.pasteboard.copied.count, 1)
        XCTAssertEqual(progress.calls.filter { $0 == .success("PasswordCopied".localize() | "CounterUpdated".localize()) }.count, 1)
        let stored = try await decryptAgain(model)
        XCTAssertTrue(stored.contains("counter=2"), stored)
    }

    func testAFailedCounterCommitKeepsTheCounterAndCopiesNothing() async throws {
        let model = try await makeModel(plainText: "secret\n\(Self.hotp)\n")
        await model.decrypt()
        let lock = test.repositoryURL.appendingPathComponent(".git/index.lock")
        try Data().write(to: lock)

        await model.copyNextHOTP()

        XCTAssertEqual(test.pasteboard.copied, [])
        XCTAssertTrue(try XCTUnwrap(model.password).plainText.contains("counter=1"))
        XCTAssertFalse(progress.calls.contains(.success("PasswordCopied".localize() | "CounterUpdated".localize())), "\(progress.calls)")
        XCTAssertEqual(progress.calls.count, 2, "error and dismiss: \(progress.calls)")

        try FileManager.default.removeItem(at: lock)
        await model.copyNextHOTP()

        XCTAssertEqual(test.pasteboard.copied.count, 1)
        let stored = try await decryptAgain(model)
        XCTAssertTrue(stored.contains("counter=2"), stored)
    }

    func testAnEditAfterAFailedCounterCommitDoesNotAskAboutTheOwnChange() async throws {
        let model = try await makeModel(plainText: "secret\n\(Self.hotp)\n")
        await model.decrypt()
        try await failToCommitTheNextCounter(model)
        let password = try XCTUnwrap(model.password)
        password.updatePassword(name: "github", path: "github.gpg", plainText: "mine\n\(Self.hotp)\n")

        await model.saveEdited(password)

        XCTAssertNil(model.alert)
        let stored = try await decryptAgain(model)
        XCTAssertEqual(stored, "mine\n\(Self.hotp)\n")

        await model.copyNextHOTP()

        XCTAssertEqual(test.pasteboard.copied.count, 1)
        let advanced = try await decryptAgain(model)
        XCTAssertTrue(advanced.contains("counter=2"), advanced)
    }

    func testAFailedCounterCommitStillAsksAboutAnEarlierChangeByTheStore() async throws {
        let model = try await makeModel(plainText: "secret\n\(Self.hotp)\n")
        await model.decrypt()
        let editor = NSObject()
        model.editor = editor
        try await changeInTheStore(to: "remote\n")
        try await failToCommitTheNextCounter(model)
        let password = try XCTUnwrap(model.password)
        password.updatePassword(name: "github", path: "github.gpg", plainText: "mine\n")

        await model.saveEdited(password)

        XCTAssertEqual(model.alert?.title, "Overwrite?".localize())
    }

    func testNextHOTPOnAStaleDetailReloadsItAndWritesNothing() async throws {
        let model = try await makeModel(plainText: "secret\n\(Self.hotp)\n")
        await model.decrypt()
        let remote = "remote\n\(Self.hotp.replacingOccurrences(of: "counter=1", with: "counter=5"))\n"
        try await changeInTheStoreUnnoticed(by: model, to: remote)

        await model.copyNextHOTP()

        XCTAssertEqual(test.pasteboard.copied, [])
        XCTAssertEqual(progress.calls, [])
        XCTAssertEqual(model.password?.plainText, remote)
        let untouched = try await decryptAgain(model)
        XCTAssertEqual(untouched, remote)

        await model.copyNextHOTP()

        XCTAssertEqual(test.pasteboard.copied.count, 1)
        let stored = try await decryptAgain(model)
        XCTAssertTrue(stored.hasPrefix("remote\n"), stored)
        XCTAssertTrue(stored.contains("counter=6"), stored)
    }

    func testNextHOTPWorksAfterTheReloadOfAStaleDetailWasCancelled() async throws {
        let held = HeldPassphrase()
        let model = try await makeModel(plainText: "secret\n\(Self.hotp)\n", passphraseProvider: held)
        await answer(held, with: "passforios") { await model.decrypt() }
        let remote = "remote\n\(Self.hotp)\n"
        try await changeInTheStoreUnnoticed(by: model, to: remote)

        await answer(held, with: nil) { await model.copyNextHOTP() }

        XCTAssertNil(model.alert)
        XCTAssertEqual(navigation.leaves, 0)
        XCTAssertEqual(model.password?.plainText, "secret\n\(Self.hotp)\n")

        await answer(held, with: "passforios") { await model.copyNextHOTP() }

        XCTAssertEqual(model.password?.plainText, remote)
        XCTAssertEqual(test.pasteboard.copied, [])
        XCTAssertEqual(progress.calls, [])

        await model.copyNextHOTP()

        XCTAssertEqual(test.pasteboard.copied.count, 1)
        let stored = try await decryptAgain(model)
        XCTAssertTrue(stored.hasPrefix("remote\n"), stored)
        XCTAssertTrue(stored.contains("counter=2"), stored)
    }

    func testNextHOTPWaitingForAPullThatChangesThePasswordReloadsItAndWritesNothing() async throws {
        let model = try await makeModelOfAClone(plainText: "secret\n\(Self.hotp)\n")
        let remote = "remote\n\(Self.hotp.replacingOccurrences(of: "counter=1", with: "counter=5"))\n"

        try await duringAPull(thatChangesItTo: remote) { await model.copyNextHOTP() }

        XCTAssertEqual(test.pasteboard.copied, [])
        XCTAssertEqual(progress.calls, [])
        await waitUntil { model.password?.plainText == remote }
        let untouched = try await decryptAgain(model)
        XCTAssertEqual(untouched, remote)
        let localCommits = await test.environment.passwordStore.numberOfLocalCommits
        XCTAssertEqual(localCommits, 0)

        await model.copyNextHOTP()

        XCTAssertEqual(test.pasteboard.copied.count, 1)
        let stored = try await decryptAgain(model)
        XCTAssertTrue(stored.contains("counter=6"), stored)
    }

    func testNextHOTPWaitingForAPullThatDeletesThePasswordLeaves() async throws {
        let model = try await makeModelOfAClone(plainText: "secret\n\(Self.hotp)\n")

        try await duringAPull(thatChangesItTo: nil) { await model.copyNextHOTP() }

        XCTAssertGreaterThan(navigation.leavesToRoot, 0)
        XCTAssertNil(model.alert)
        XCTAssertEqual(test.pasteboard.copied, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: test.repositoryURL.appendingPathComponent("github.gpg").path))
    }

    func testAnEditWaitingForAPullThatChangesThePasswordAsksBeforeOverwriting() async throws {
        let model = try await makeModelOfAClone(plainText: "secret\n")

        try await duringAPull(thatChangesItTo: "remote\n") {
            await self.saveEdit(of: model, plainText: "mine\n")
        }

        let stored = try await decryptAgain(model)
        XCTAssertEqual(stored, "remote\n")
        let alert = try XCTUnwrap(model.alert)
        XCTAssertEqual(alert.title, "Overwrite?".localize())
        XCTAssertEqual(progress.calls.count, 2, "saving and dismiss: \(progress.calls)")

        model.alert = nil
        alert.actions[1].perform()

        await waitUntil { self.progress.calls.contains(.success("Success".localize())) }
        let overwritten = try await decryptAgain(model)
        XCTAssertEqual(overwritten, "mine\n")
        XCTAssertEqual(model.password?.plainText, "mine\n")
    }

    func testAnOverwriteAsksAgainIfThePasswordChangedSinceTheQuestion() async throws {
        let model = try await makeModel(plainText: "secret\n")
        try await editWhileTheStoreChanges(model)
        let question = try XCTUnwrap(model.alert)
        try await changeInTheStore(to: "newer\n")

        model.alert = nil
        question.actions[1].perform()

        await waitUntil { model.alert != nil }
        XCTAssertEqual(model.alert?.title, "Overwrite?".localize())
        let stored = try await decryptAgain(model)
        XCTAssertEqual(stored, "newer\n")
    }

    func testAnEditWaitingForAPullThatDeletesThePasswordIsRefused() async throws {
        let model = try await makeModelOfAClone(plainText: "secret\n")

        try await duringAPull(thatChangesItTo: nil) { await self.saveEdit(of: model, plainText: "mine\n") }

        XCTAssertFalse(FileManager.default.fileExists(atPath: test.repositoryURL.appendingPathComponent("github.gpg").path))
        XCTAssertEqual(model.alert?.title, "CannotSave".localize())
        XCTAssertEqual(model.alert?.message, "PasswordDoesNotExist".localize())
    }

    func testNextHOTPThatFailsBeforeWritingShowsWhatThePullBrought() async throws {
        let model = try await makeModelOfAClone(plainText: "secret\n\(Self.hotp)\n")
        let remote = "remote\n\(Self.hotp)\n"
        test.settings.gitSignatureName = "<>"

        try await duringAPull(thatChangesItTo: remote) { await model.copyNextHOTP() }

        XCTAssertEqual(progress.calls.count, 2, "error and dismiss: \(progress.calls)")
        XCTAssertEqual(test.pasteboard.copied, [])
        await waitUntil { model.password?.plainText == remote }
        let untouched = try await decryptAgain(model)
        XCTAssertEqual(untouched, remote)
    }

    func testAnEditThatFailsBeforeWritingStillAsksAboutWhatThePullBrought() async throws {
        let model = try await makeModelOfAClone(plainText: "secret\n")
        test.settings.gitSignatureName = "<>"
        try await duringAPull(thatChangesItTo: "remote\n") { await self.saveEdit(of: model, plainText: "mine\n") }
        XCTAssertEqual(model.alert?.title, "Error".localize())
        XCTAssertEqual(model.sections.first?.fields.map(\.content), ["secret"])

        model.alert = nil
        test.settings.gitSignatureName = nil
        try await model.saveEdited(XCTUnwrap(model.password))

        XCTAssertEqual(model.alert?.title, "Overwrite?".localize())
        let stored = try await decryptAgain(model)
        XCTAssertEqual(stored, "remote\n")
    }

    func testNextHOTPOfAPasswordDeletedMeanwhileLeaves() async throws {
        let model = try await makeModel(plainText: "secret\n\(Self.hotp)\n")
        await model.decrypt()
        var editor: NSObject? = NSObject()
        model.editor = editor
        let store = test.environment.passwordStore
        try await store.delete(passwordEntity: XCTUnwrap(store.fetchPasswordEntity(with: "github.gpg")))
        try await Task.sleep(for: .milliseconds(300))
        editor = nil
        XCTAssertNil(model.editor)

        await model.copyNextHOTP()

        XCTAssertEqual(navigation.leavesToRoot, 1)
        XCTAssertEqual(test.pasteboard.copied, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: test.repositoryURL.appendingPathComponent("github.gpg").path))
    }

    func testNextHOTPOfAnotherPasswordShowsAnError() async throws {
        let model = try await makeModel(plainText: "secret\n\(Self.totp)\n")
        await model.decrypt()

        await model.copyNextHOTP()

        XCTAssertEqual(model.alert?.message, "GetNextPasswordOfNonHotp.".localize())
        XCTAssertEqual(test.pasteboard.copied, [])
    }

    func testSavingAnEditCommitsIt() async throws {
        let model = try await makeModel(plainText: "secret\n")
        await model.decrypt()
        let password = try XCTUnwrap(model.password)
        password.updatePassword(name: "github", path: "github.gpg", plainText: "changed\nusername: octocat\n")

        await model.saveEdited(password)

        XCTAssertEqual(progress.calls, [.show("Saving".localize()), .success("Success".localize()), .dismiss(1, hasCompletion: false)])
        XCTAssertEqual(titles(model.sections[0]), ["username", "password"])
        let stored = try await decryptAgain(model)
        XCTAssertEqual(stored, "changed\nusername: octocat\n")
    }

    func testSavingARenameFollowsTheNewEntity() async throws {
        let model = try await makeModel(plainText: "secret\n")
        await model.decrypt()
        let password = try XCTUnwrap(model.password)
        password.updatePassword(name: "gitlab", path: "gitlab.gpg", plainText: "secret\n")

        await model.saveEdited(password)

        XCTAssertEqual(model.entity?.path, "gitlab.gpg")
        XCTAssertNil(test.environment.passwordStore.fetchPasswordEntity(with: "github.gpg"))
    }

    func testASavedRenameCanBeEditedAgain() async throws {
        let model = try await makeModel(plainText: "secret\n")
        await model.decrypt()
        let password = try XCTUnwrap(model.password)
        password.updatePassword(name: "gitlab", path: "gitlab.gpg", plainText: "secret\n")
        await model.saveEdited(password)
        password.updatePassword(name: "gitlab", path: "gitlab.gpg", plainText: "changed\n")

        await model.saveEdited(password)

        XCTAssertNil(model.alert)
        let stored = try await decryptAgain(model)
        XCTAssertEqual(stored, "changed\n")
    }

    func testSavingAnUnchangedPasswordDoesNothing() async throws {
        let model = try await makeModel(plainText: "secret\n")
        await model.decrypt()

        try await model.saveEdited(XCTUnwrap(model.password))

        XCTAssertEqual(progress.calls, [])
    }

    func testDeleteRemovesThePasswordAndLeaves() async throws {
        let model = try await makeModel(plainText: "secret\n")
        await model.decrypt()

        await model.delete()

        XCTAssertEqual(navigation.leaves, 1)
        XCTAssertNil(test.environment.passwordStore.fetchPasswordEntity(with: "github.gpg"))
    }

    func testAFailedDecryptionOffersToTryAgainOrLeave() async throws {
        let model = try await makeModel(plainText: "secret\n", passphrase: "wrong")

        await model.decrypt()

        let alert = try XCTUnwrap(model.alert)
        XCTAssertEqual(alert.title, "CannotShowPassword".localize())
        XCTAssertEqual(alert.actions.map(\.title), ["Cancel".localize(), "TryAgain".localize()])
        XCTAssertNil(model.password)
        alert.actions[0].perform()
        XCTAssertEqual(navigation.leaves, 1)
    }

    func testChoosingAKeyRetriesWithIt() async throws {
        let model = try await makeModel(plainText: "secret\n")
        var chosen: [String] = []

        await model.chooseKey { chosen.append($0) }

        let choice = try XCTUnwrap(model.keyChoice)
        XCTAssertEqual(choice.keyIDs.count, 1)
        choice.choose(choice.keyIDs[0])
        let retried = expectation(for: NSPredicate { _, _ in chosen == choice.keyIDs }, evaluatedWith: nil)
        await fulfillment(of: [retried], timeout: 5)
        choice.cancel()
        XCTAssertEqual(navigation.leaves, 1)
    }

    func testTheYubiKeyDecryptsWithTheEnteredPIN() async throws {
        test.settings.isYubiKeyEnabled = true
        let received = Received()
        let model = try await makeModel(plainText: "secret\n", supportsYubiKey: true) { data, pin in
            await received.record(data: data, pin: pin)
            return Data("yubi-secret\nusername: octocat\n".utf8)
        }

        await model.load()
        XCTAssertTrue(model.isRequestingYubiKeyPIN)
        model.yubiKeyPIN = "123456"
        await model.submitYubiKeyPIN()

        XCTAssertEqual(model.sections[0].fields.map(\.content), ["octocat", "yubi-secret"])
        let pin = await received.pin
        let data = await received.data
        XCTAssertEqual(pin, "123456")
        XCTAssertEqual(data, try Data(contentsOf: test.repositoryURL.appendingPathComponent("github.gpg")))
    }

    func testAYubiKeyFailureLeavesAfterTheAlert() async throws {
        test.settings.isYubiKeyEnabled = true
        let model = try await makeModel(plainText: "secret\n", supportsYubiKey: true) { _, _ in
            throw AppError.yubiKey(.connection(message: "lost"))
        }

        await model.load()
        await model.submitYubiKeyPIN()

        let alert = try XCTUnwrap(model.alert)
        XCTAssertEqual(alert.actions.map(\.title), ["Ok".localize()])
        alert.actions[0].perform()
        XCTAssertEqual(navigation.leaves, 1)
        XCTAssertNil(model.password)
    }

    func testCancellingThePINLeaves() async throws {
        test.settings.isYubiKeyEnabled = true
        let model = try await makeModel(plainText: "secret\n", supportsYubiKey: true)

        await model.load()
        model.cancelYubiKeyPIN()

        XCTAssertEqual(navigation.leaves, 1)
    }

    func testReturningToTheAppLeavesWhenThePasswordIsGone() async throws {
        let model = try await makeModel(plainText: "secret\n")
        await model.decrypt()
        await test.environment.passwordStore.index.delete(path: "github.gpg")

        await model.reloadAfterPossibleUpdate()

        XCTAssertEqual(navigation.leavesToRoot, 1)
    }

    func testAStoreChangeToTheShownPasswordReloadsIt() async throws {
        let model = try await makeModel(plainText: "secret\n")
        await model.decrypt()

        try await changeInTheStore(to: "remote\n")

        await waitUntil { model.password?.plainText == "remote\n" }
        XCTAssertEqual(navigation.leavesToRoot, 0)
    }

    func testAStoreChangeWaitsUntilTheEditFormIsClosed() async throws {
        let model = try await makeModel(plainText: "secret\n")
        await model.decrypt()
        let editor = NSObject()
        model.editor = editor

        try await changeInTheStore(to: "remote\n")
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(model.password?.plainText, "secret\n")

        await model.editorCancelled()
        XCTAssertEqual(model.password?.plainText, "remote\n")
    }

    func testStoreChangesDuringADecryptionAskOnceAndAreShownAfterIt() async throws {
        let held = HeldPassphrase()
        let model = try await makeModel(plainText: "secret\n", passphraseProvider: held)
        model.appear()
        await waitUntil { held.prompts == 1 }

        try await changeInTheStore(to: "first\n")
        try await changeInTheStore(to: "second\n")
        let reloads = [Task { await model.load() }, Task { await model.reloadAfterPossibleUpdate() }]
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(held.prompts, 1)

        held.answer("passforios")
        await waitUntil { held.prompts == 2 || model.password?.plainText == "second\n" }
        held.answer("passforios")
        await waitUntil { model.password?.plainText == "second\n" }
        for reload in reloads {
            await reload.value
        }
        XCTAssertNil(model.alert)
    }

    func testAStoreChangeWaitsUntilTheRawTextIsClosed() async throws {
        let model = try await makeModel(plainText: "secret\n")
        await model.decrypt()
        let rawText = NSObject()
        model.rawText = rawText

        try await changeInTheStore(to: "remote\n")
        await model.reloadAfterPossibleUpdate()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(model.password?.plainText, "secret\n")

        await model.rawTextClosed()
        XCTAssertEqual(model.password?.plainText, "remote\n")
    }

    func testReturningToTheAppKeepsAnEditOnTheVersionItStartedFrom() async throws {
        let model = try await makeModel(plainText: "secret\n")
        await model.decrypt()
        let editor = NSObject()
        model.editor = editor
        try await changeInTheStore(to: "remote\n")

        await model.reloadAfterPossibleUpdate()
        let password = try XCTUnwrap(model.password)
        XCTAssertEqual(password.plainText, "secret\n")
        password.updatePassword(name: "github", path: "github.gpg", plainText: "mine\n")
        await model.saveEdited(password)

        XCTAssertEqual(model.alert?.title, "Overwrite?".localize())
    }

    func testReturningToTheAppKeepsTheEnteredPIN() async throws {
        test.settings.isYubiKeyEnabled = true
        let model = try await makeModel(plainText: "secret\n", supportsYubiKey: true)
        await model.load()
        model.yubiKeyPIN = "1234"

        await model.reloadAfterPossibleUpdate()

        XCTAssertEqual(model.yubiKeyPIN, "1234")
    }

    func testSavingAnUnchangedPasswordCatchesUpWithTheStore() async throws {
        let model = try await makeModel(plainText: "secret\n")
        await model.decrypt()
        let editor = NSObject()
        model.editor = editor
        try await changeInTheStore(to: "remote\n")

        try await model.saveEdited(XCTUnwrap(model.password))

        XCTAssertEqual(model.password?.plainText, "remote\n")
    }

    func testAnEditOfAPasswordTheStoreChangedMeanwhileAsksBeforeOverwriting() async throws {
        let model = try await makeModel(plainText: "secret\n")
        try await editWhileTheStoreChanges(model)

        let stored = try await decryptAgain(model)
        XCTAssertEqual(stored, "remote\n")
        let alert = try XCTUnwrap(model.alert)
        XCTAssertEqual(alert.actions.map(\.title), ["Cancel".localize(), "Overwrite".localize()])

        model.alert = nil
        alert.actions[1].perform()

        await waitUntil { self.progress.calls.contains(.success("Success".localize())) }
        let overwritten = try await decryptAgain(model)
        XCTAssertEqual(overwritten, "mine\n")
        XCTAssertEqual(model.password?.plainText, "mine\n")
    }

    func testCancellingTheOverwriteShowsTheStoredPassword() async throws {
        let model = try await makeModel(plainText: "secret\n")
        try await editWhileTheStoreChanges(model)

        let alert = try XCTUnwrap(model.alert)
        model.alert = nil
        alert.actions[0].perform()

        await waitUntil { model.password?.plainText == "remote\n" }
        XCTAssertEqual(progress.calls, [])
    }

    func testAnEditOfAPasswordDeletedMeanwhileIsRefused() async throws {
        let model = try await makeModel(plainText: "secret\n")
        await model.decrypt()
        let editor = NSObject()
        model.editor = editor
        let store = test.environment.passwordStore
        try await store.delete(passwordEntity: XCTUnwrap(store.fetchPasswordEntity(with: "github.gpg")))
        let password = try XCTUnwrap(model.password)
        password.updatePassword(name: "github", path: "github.gpg", plainText: "mine\n")

        await model.saveEdited(password)

        XCTAssertFalse(FileManager.default.fileExists(atPath: test.repositoryURL.appendingPathComponent("github.gpg").path))
        let alert = try XCTUnwrap(model.alert)
        XCTAssertEqual(alert.message, "PasswordDoesNotExist".localize())
        alert.actions[0].perform()
        XCTAssertEqual(navigation.leavesToRoot, 1)
    }

    func testARenameOfAPasswordTheStoreChangedKeepsTheStoredContent() async throws {
        let model = try await makeModel(plainText: "secret\n")
        try await editWhileTheStoreChanges(model, name: "gitlab", plainText: "secret\n")

        XCTAssertNil(model.alert)
        XCTAssertEqual(model.entity?.path, "gitlab.gpg")
        XCTAssertEqual(model.password?.plainText, "remote\n")
        XCTAssertEqual(model.sections.first?.fields.map(\.content), ["remote"])
        let stored = try await decryptAgain(model)
        XCTAssertEqual(stored, "remote\n")

        let password = try XCTUnwrap(model.password)
        password.updatePassword(name: "gitlab", path: "gitlab.gpg", plainText: "mine\n")
        await model.saveEdited(password)
        XCTAssertNil(model.alert)
    }

    func testSavingAgainAfterAFailedCommitDoesNotAskAboutTheOwnChange() async throws {
        let model = try await makeModel(plainText: "secret\n")
        await model.decrypt()
        let password = try XCTUnwrap(model.password)
        password.updatePassword(name: "github", path: "github.gpg", plainText: "mine\n")
        let lock = test.repositoryURL.appendingPathComponent(".git/index.lock")
        try Data().write(to: lock)
        await model.saveEdited(password)
        XCTAssertEqual(model.alert?.title, "Error".localize())

        model.alert = nil
        try FileManager.default.removeItem(at: lock)
        await model.saveEdited(password)

        XCTAssertNil(model.alert)
        let stored = try await decryptAgain(model)
        XCTAssertEqual(stored, "mine\n")
    }

    func testAnEditWhoseCommitFailedIsShownAndCopied() async throws {
        let model = try await makeModel(plainText: "secret\n")
        await model.decrypt()
        let password = try XCTUnwrap(model.password)
        password.updatePassword(name: "github", path: "github.gpg", plainText: "mine\nusername: octocat\n")
        try Data().write(to: test.repositoryURL.appendingPathComponent(".git/index.lock"))

        await model.saveEdited(password)

        XCTAssertEqual(model.alert?.title, "Error".localize())
        XCTAssertEqual(titles(model.sections[0]), ["username", "password"])
        try model.copy(field("password", in: model))
        XCTAssertEqual(test.pasteboard.copied, ["mine"])
    }

    func testSavingAgainAfterAFailedMoveDoesNotAskAboutTheOwnChange() async throws {
        let model = try await makeModel(plainText: "secret\n")
        await model.decrypt()
        let password = try XCTUnwrap(model.password)
        password.updatePassword(name: "gitlab", path: "blocked/gitlab.gpg", plainText: "mine\n")
        let blocker = test.repositoryURL.appendingPathComponent("blocked")
        try Data().write(to: blocker)
        await model.saveEdited(password)
        XCTAssertEqual(model.alert?.title, "Error".localize())

        model.alert = nil
        try FileManager.default.removeItem(at: blocker)
        await model.saveEdited(password)

        XCTAssertNil(model.alert)
        XCTAssertEqual(model.entity?.path, "blocked/gitlab.gpg")
        let stored = try await decryptAgain(model)
        XCTAssertEqual(stored, "mine\n")
    }

    func testAFailedEditThatWroteNothingStillAsksAboutTheStoresChange() async throws {
        let model = try await makeModel(plainText: "secret\n")
        _ = try await test.environment.passwordStore.add(password: Password(name: "gitlab", path: "gitlab.gpg", plainText: "other\n"))
        try await editWhileTheStoreChanges(model, name: "gitlab", plainText: "mine\n")
        let question = try XCTUnwrap(model.alert)
        model.alert = nil
        question.actions[1].perform()
        await waitUntil { model.alert?.title == "Error".localize() }

        model.alert = nil
        try await model.saveEdited(XCTUnwrap(model.password))

        XCTAssertEqual(model.alert?.title, "Overwrite?".localize())
    }

    func testReturningToTheAppWhileEditingADeletedPasswordKeepsTheDetailUntilTheFormCloses() async throws {
        let model = try await makeModel(plainText: "secret\n")
        await model.decrypt()
        let editor = NSObject()
        model.editor = editor
        let store = test.environment.passwordStore
        try await store.delete(passwordEntity: XCTUnwrap(store.fetchPasswordEntity(with: "github.gpg")))

        await model.reloadAfterPossibleUpdate()
        XCTAssertEqual(navigation.leavesToRoot, 0)

        let password = try XCTUnwrap(model.password)
        password.updatePassword(name: "github", path: "github.gpg", plainText: "mine\n")
        await model.saveEdited(password)
        XCTAssertEqual(model.alert?.message, "PasswordDoesNotExist".localize())
    }

    func testOwnCommitsDoNotReloadOrLeave() async throws {
        let model = try await makeModel(plainText: "secret\n")
        await model.decrypt()
        let password = try XCTUnwrap(model.password)
        password.updatePassword(name: "github", path: "github.gpg", plainText: "changed\n")

        await model.saveEdited(password)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(model.password === password)

        await model.delete()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(navigation.leaves, 1)
        XCTAssertEqual(navigation.leavesToRoot, 0)
    }

    private func editWhileTheStoreChanges(_ model: PasswordDetailModel, name: String = "github", plainText: String = "mine\n") async throws {
        await model.decrypt()
        let editor = NSObject()
        model.editor = editor
        try await changeInTheStore(to: "remote\n")
        let password = try XCTUnwrap(model.password)
        password.updatePassword(name: name, path: "\(name).gpg", plainText: plainText)
        await model.saveEdited(password)
    }

    private func failToCommitTheNextCounter(_ model: PasswordDetailModel) async throws {
        let lock = test.repositoryURL.appendingPathComponent(".git/index.lock")
        try Data().write(to: lock)
        await model.copyNextHOTP()
        try FileManager.default.removeItem(at: lock)
        XCTAssertEqual(test.pasteboard.copied, [])
    }

    private func saveEdit(of model: PasswordDetailModel, plainText: String) async {
        guard let password = model.password else {
            XCTFail("not decrypted")
            return
        }
        password.updatePassword(name: "github", path: "github.gpg", plainText: plainText)
        await model.saveEdited(password)
    }

    /// Like `makeModel`, but the store is a clone of `remote`'s repository, and the password is decrypted.
    private func makeModelOfAClone(plainText: String) async throws -> PasswordDetailModel {
        let model = try await makeModel(plainText: plainText)
        let remote = TestEnvironment(withRepository: true)
        self.remote = remote
        try await remote.environment.pgpAgent.importKeys(publicArmoredKey: PGP_RSA2048_PUBLIC_KEY, privateArmoredKey: PGP_RSA2048_PRIVATE_KEY)
        _ = try await remote.environment.passwordStore.add(password: Password(name: "github", path: "github.gpg", plainText: plainText))
        try await test.environment.passwordStore.cloneRepository(remoteRepoURL: remote.repositoryURL, branchName: "master")
        await model.reloadAfterPossibleUpdate()
        XCTAssertEqual(model.password?.plainText, plainText)
        return model
    }

    /// Runs `action` while a pull that changes the password, or deletes it for `nil`, holds the repository queue; returns
    /// after both ended.
    private func duringAPull(thatChangesItTo plainText: String?, action: @escaping @MainActor () async -> Void) async throws {
        let store = try XCTUnwrap(remote).environment.passwordStore
        if let plainText {
            try await changeInTheStore(store, to: plainText)
        } else {
            try await store.delete(passwordEntity: XCTUnwrap(store.fetchPasswordEntity(with: "github.gpg")))
        }
        let pull = HeldPull(into: test.environment.passwordStore)
        await pull.waitUntilStarted()
        let running = Task { await action() }
        // Long enough for the action to encrypt and to queue behind the pull.
        try await Task.sleep(for: .milliseconds(500))
        try await pull.finish()
        await running.value
    }

    private func changeInTheStore(to plainText: String) async throws {
        try await changeInTheStore(test.environment.passwordStore, to: plainText)
    }

    private func changeInTheStore(_ store: PasswordStore, to plainText: String) async throws {
        let changed = Password(name: "github", path: "github.gpg", plainText: "")
        changed.updatePassword(name: "github", path: "github.gpg", plainText: plainText)
        _ = try await store.edit(passwordEntity: XCTUnwrap(store.fetchPasswordEntity(with: "github.gpg")), password: changed)
    }

    /// Leaves the detail stale: the reload for the change is dropped.
    private func changeInTheStoreUnnoticed(by model: PasswordDetailModel, to plainText: String) async throws {
        let editor = NSObject()
        model.editor = editor
        try await changeInTheStore(to: plainText)
        try await Task.sleep(for: .milliseconds(300))
        model.editor = nil
    }

    /// Runs `action` and answers the one passphrase prompt it leads to.
    private func answer(_ held: HeldPassphrase, with passphrase: String?, during action: @escaping @MainActor () async -> Void) async {
        let prompts = held.prompts
        let running = Task { await action() }
        await waitUntil { held.prompts == prompts + 1 }
        held.answer(passphrase)
        await running.value
    }

    private func waitUntil(_ condition: @escaping @MainActor () -> Bool) async {
        let met = expectation(for: NSPredicate { _, _ in MainActor.assumeIsolated { condition() } }, evaluatedWith: nil)
        await fulfillment(of: [met], timeout: 5)
    }

    func testEditAndRawNeedTheDecryptedPassword() async throws {
        let model = try await makeModel(plainText: "secret\n")
        model.edit()
        model.showRaw()
        XCTAssertTrue(navigation.edited.isEmpty)
        XCTAssertTrue(navigation.shownRaw.isEmpty)

        await model.decrypt()
        model.edit()
        model.showRaw()

        XCTAssertTrue(navigation.edited.first === model.password)
        XCTAssertTrue(navigation.shownRaw.first === model.password)
    }
}

private actor Received {
    private(set) var data: Data?
    private(set) var pin: String?

    func record(data: Data, pin: String) {
        self.data = data
        self.pin = pin
    }
}
