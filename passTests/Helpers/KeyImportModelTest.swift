//
//  KeyImportModelTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassServices
import PassStorage
import SwiftUI
import XCTest

@testable import Pass

@MainActor
final class KeyImportModelTest: XCTestCase {
    private var test: TestEnvironment!
    private var settings: InMemorySettings { test.settings }

    override func setUp() async throws {
        try await super.setUp()
        test = TestEnvironment()
    }

    override func tearDown() async throws {
        test.removeRepository()
        test = nil
        try await super.tearDown()
    }

    // MARK: - PGP key URLs

    func testPGPURLFormStartsWithTheStoredURLs() {
        settings.pgpPublicKeyURL = URL(string: "https://example.com/public.asc")
        settings.pgpPrivateKeyURL = URL(string: "https://example.com/private.asc")

        let model = PGPKeyURLImportModel(environment: test.environment)

        XCTAssertEqual(model.publicKeyURL, "https://example.com/public.asc")
        XCTAssertEqual(model.privateKeyURL, "https://example.com/private.asc")
    }

    func testPGPURLFormNeedsHTTPURLs() {
        let model = PGPKeyURLImportModel(environment: test.environment)

        XCTAssertFalse(model.isReadyToUse())
        XCTAssertEqual(model.alert?.message, "SetPgpKeyUrlsFirst.".localize())

        model.publicKeyURL = "ftp://example.com/public.asc"
        model.privateKeyURL = "https://example.com/private.asc"
        XCTAssertFalse(model.isReadyToUse())
        XCTAssertEqual(model.alert?.message, "UseEitherHttpsOrHttp.".localize())

        model.publicKeyURL = "http://example.com/public.asc"
        model.privateKeyURL = ""
        XCTAssertFalse(model.isReadyToUse())

        model.privateKeyURL = "https://example.com/private.asc"
        XCTAssertTrue(model.isReadyToUse())
    }

    func testPGPURLFormNeedsNoPrivateKeyURLWithAYubiKey() {
        settings.isYubiKeyEnabled = true
        let model = PGPKeyURLImportModel(environment: test.environment)
        model.publicKeyURL = "https://example.com/public.asc"

        XCTAssertTrue(model.isReadyToUse())
    }

    func testPGPURLFormDownloadsBothKeysAndRemembersTheURLs() async throws {
        let model = PGPKeyURLImportModel(environment: test.environment) { url in "key from \(url.lastPathComponent)" }
        model.publicKeyURL = "https://example.com/public.asc"
        model.privateKeyURL = "https://example.com/private.asc"

        let keys = try await model.readKeys()

        XCTAssertEqual(keys.publicKey, "key from public.asc")
        XCTAssertEqual(keys.privateKey, "key from private.asc")
        XCTAssertEqual(settings.pgpPublicKeyURL, URL(string: "https://example.com/public.asc"))
        XCTAssertEqual(settings.pgpPrivateKeyURL, URL(string: "https://example.com/private.asc"))
    }

    func testPGPURLFormKeepsTheStoredPrivateKeyWithAYubiKey() async throws {
        settings.isYubiKeyEnabled = true
        let model = PGPKeyURLImportModel(environment: test.environment) { _ in "key" }
        model.publicKeyURL = "https://example.com/public.asc"
        model.privateKeyURL = "https://example.com/private.asc"

        let keys = try await model.readKeys()

        XCTAssertNil(keys.privateKey)
        XCTAssertNil(settings.pgpPrivateKeyURL)
    }

    // MARK: - PGP key armor

    func testPGPArmorFormNeedsBothKeys() {
        let model = PGPKeyArmorImportModel(environment: test.environment)

        XCTAssertFalse(model.isReadyToUse())
        XCTAssertEqual(model.alert?.message, "SetPublicKey.".localize())
        model.publicKey = "public"
        XCTAssertFalse(model.isReadyToUse())
        XCTAssertEqual(model.alert?.message, "SetPrivateKey.".localize())
        model.privateKey = "private"
        XCTAssertTrue(model.isReadyToUse())
        XCTAssertTrue(model.readKeys() == ("public", "private"))
    }

    func testPGPArmorFormNeedsNoPrivateKeyWithAYubiKey() {
        settings.isYubiKeyEnabled = true
        let model = PGPKeyArmorImportModel(environment: test.environment)
        model.publicKey = "public"

        XCTAssertTrue(model.isReadyToUse())
        XCTAssertTrue(model.readKeys() == ("public", ""))
    }

    func testPGPArmorFormAppendsScannedKeys() {
        let model = PGPKeyArmorImportModel(environment: test.environment)
        model.publicKey = "a"

        model.scanned("b", as: .pgpPublic)
        model.scanned("c", as: .pgpPrivate)
        model.scanned("d", as: .sshPrivate)

        XCTAssertEqual(model.publicKey, "ab")
        XCTAssertEqual(model.privateKey, "c")
    }

    // MARK: - PGP key files

    func testPGPFileFormReadsThePickedFiles() throws {
        let model = PGPKeyFileImportModel(environment: test.environment) { url in "content of \(url.lastPathComponent)" }

        model.pick(.public)
        XCTAssertTrue(model.showsFilePicker)
        model.picked(.success(URL(fileURLWithPath: "/keys/public.asc")))
        model.pick(.private)
        model.picked(.success(URL(fileURLWithPath: "/keys/private.asc")))

        XCTAssertEqual(model.publicKeyFileName, "public.asc")
        XCTAssertEqual(model.privateKeyFileName, "private.asc")
        XCTAssertTrue(model.isReadyToUse())
        let keys = try model.readKeys()
        XCTAssertEqual(keys.publicKey, "content of public.asc")
        XCTAssertEqual(keys.privateKey, "content of private.asc")
    }

    func testPGPFileFormShowsUnreadableFiles() {
        let model = PGPKeyFileImportModel(environment: test.environment) { url in
            throw AppError.readingFile(fileName: url.lastPathComponent)
        }

        model.pick(.public)
        model.picked(.success(URL(fileURLWithPath: "/keys/public.asc")))

        XCTAssertEqual(model.alert?.title, "CannotImportFile".localize())
        XCTAssertNil(model.publicKeyFileName)
    }

    func testPGPFileFormNeedsBothFilesUnlessAYubiKeyIsUsed() {
        let model = PGPKeyFileImportModel(environment: test.environment) { _ in "key" }
        XCTAssertFalse(model.isReadyToUse())
        XCTAssertEqual(model.alert?.message, "KeyFileNotSet.".localize())
        XCTAssertThrowsError(try model.readKeys())

        model.pick(.public)
        model.picked(.success(URL(fileURLWithPath: "/keys/public.asc")))
        XCTAssertFalse(model.isReadyToUse())

        settings.isYubiKeyEnabled = true
        XCTAssertTrue(model.isReadyToUse())
    }

    // MARK: - SSH key URL

    func testSSHURLFormSavesAnHTTPSURL() {
        let model = SSHKeyURLImportModel(environment: test.environment)
        var saved = false
        model.onSave = { saved = true }
        XCTAssertFalse(model.isReadyToUse())

        model.privateKeyURL = "https://example.com/id_ed25519"
        model.save()

        XCTAssertTrue(saved)
        XCTAssertTrue(model.isReadyToUse())
    }

    func testSSHURLFormAsksBeforeUsingHTTP() {
        let model = SSHKeyURLImportModel(environment: test.environment)
        var saved = false
        model.onSave = { saved = true }
        model.privateKeyURL = "HTTP://example.com/id_ed25519"

        model.save()
        XCTAssertTrue(model.confirmsHTTP)
        XCTAssertFalse(saved)

        model.useHTTP()
        XCTAssertTrue(saved)
    }

    func testSSHURLFormRejectsOtherSchemes() {
        let model = SSHKeyURLImportModel(environment: test.environment)
        model.privateKeyURL = "ftp://example.com/id_ed25519"
        model.save()

        XCTAssertFalse(model.isReadyToUse())
        XCTAssertEqual(model.alert?.message, "UseEitherHttpsOrHttp.".localize())
    }

    func testSSHURLFormImportsTheKeyAndRemembersTheURL() async throws {
        let file = test.repositoryURL.appendingPathComponent("id_ed25519")
        try FileManager.default.createDirectory(at: test.repositoryURL, withIntermediateDirectories: true)
        try "ssh key".write(to: file, atomically: true, encoding: .ascii)
        let model = SSHKeyURLImportModel(environment: test.environment)
        model.privateKeyURL = file.absoluteString
        model.save()

        try await model.importKeys()

        XCTAssertEqual(settings.gitSSHPrivateKeyURL, file)
        XCTAssertEqual(test.keychain.get(for: SSHKey.PRIVATE.getKeychainKey()), "ssh key")
    }

    // MARK: - SSH key armor and file

    func testSSHArmorFormImportsThePastedKey() throws {
        let model = SSHKeyArmorImportModel(environment: test.environment)
        XCTAssertFalse(model.isReadyToUse())
        XCTAssertEqual(model.alert?.message, "SetPrivateKey.".localize())

        model.privateKey = "ssh key"
        XCTAssertTrue(model.isReadyToUse())
        try model.importKeys()

        XCTAssertEqual(test.keychain.get(for: SSHKey.PRIVATE.getKeychainKey()), "ssh key")
    }

    func testSSHFileFormImportsThePickedFile() throws {
        let model = SSHKeyFileImportModel(environment: test.environment) { _ in "ssh key" }
        XCTAssertFalse(model.isReadyToUse())

        model.picked(.success(URL(fileURLWithPath: "/keys/id_ed25519")))
        XCTAssertEqual(model.fileName, "id_ed25519")
        XCTAssertTrue(model.isReadyToUse())
        try model.importKeys()

        XCTAssertEqual(test.keychain.get(for: SSHKey.PRIVATE.getKeychainKey()), "ssh key")
    }

    func testSSHFileFormShowsUnreadableFiles() {
        let model = SSHKeyFileImportModel(environment: test.environment) { url in
            throw AppError.readingFile(fileName: url.lastPathComponent)
        }

        model.picked(.success(URL(fileURLWithPath: "/keys/id_ed25519")))

        XCTAssertEqual(model.alert?.title, "CannotImportFile".localize())
        XCTAssertFalse(model.isReadyToUse())
    }

    // MARK: - Shared parts

    func testPastedKeyTextIsCopiedAgainSoItExpires() {
        let pasteboard = CopyRecorder()
        let watcher = PastedKeyWatcher(pasteboard: pasteboard) { "-----BEGIN KEY-----" }

        watcher.textChanged(from: "", to: "-----BEGIN KEY-----")
        watcher.textChanged(from: "-----BEGIN KEY-----", to: "-----BEGIN KEY-----x")
        watcher.textChanged(from: "", to: "other text")

        XCTAssertEqual(pasteboard.copied, ["-----BEGIN KEY-----"])
    }

    func testInsertedText() {
        XCTAssertEqual(PastedKeyWatcher.insertedText(from: "ad", to: "abcd"), "bc")
        XCTAssertEqual(PastedKeyWatcher.insertedText(from: "", to: "key"), "key")
        XCTAssertEqual(PastedKeyWatcher.insertedText(from: "aa", to: "aaaa"), "aa")
        XCTAssertNil(PastedKeyWatcher.insertedText(from: "ab", to: "abc"))
        XCTAssertNil(PastedKeyWatcher.insertedText(from: "abc", to: "a"))
    }

    func testExplanationShowsCodeLinesInMonospace() {
        let text = KeyImportExplanation.highlightingCode(in: "Run\n  gpg -a\nthen")

        XCTAssertEqual(String(text.characters), "Run\n  gpg -a\nthen")
        let fonts = text.runs.map { (String(text[$0.range].characters), $0.font) }
        XCTAssertEqual(fonts.first { $0.0.contains("gpg") }?.1, .custom("Menlo-Regular", size: 12))
        XCTAssertNil(fonts.first { $0.0.contains("Run") }?.1)
    }

    func testQRScannerShowsProgressUntilACodeIsAccepted() {
        var accepted: [String] = []
        let model = QRScannerModel(cameraAuthorization: .authorized) { code in (code == "last", "checked \(code)") }
        model.onAccept = { accepted.append($0) }
        XCTAssertFalse(model.showsCameraSettings)

        model.detected(.unreadable)
        XCTAssertEqual(model.message, "NoStringValue".localize())
        model.detected(.code("first"))
        XCTAssertEqual(model.message, "checked first")
        model.detected(.nothing)
        XCTAssertEqual(model.message, "NoQrCodeDetected.".localize())
        model.detected(.code("last"))
        model.detected(.code("after"))

        XCTAssertTrue(model.isFinished)
        XCTAssertEqual(model.message, "checked last")
        XCTAssertEqual(accepted, ["last"])
    }

    func testQRScannerOffersTheSettingsWhenCameraAccessIsDenied() {
        XCTAssertTrue(QRScannerModel(cameraAuthorization: .denied) { _ in (false, "") }.showsCameraSettings)
    }
}

private final class CopyRecorder: Pasteboard {
    private(set) var copied: [String?] = []

    func copy(textToCopy: String?, expirationTime _: Double) {
        copied.append(textToCopy)
    }
}
