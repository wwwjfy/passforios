//
//  StoredSettingsTest.swift
//  PassStorageTests
//

import PassCore
import XCTest

@testable import PassStorage

/// Checks `UserDefaultsSettings` against `Fixtures/StoredSettings.plist`, a suite written by SwiftyUserDefaults 5.3.0,
/// which earlier versions of the app used. Every key is present with a value other than its default.
final class StoredSettingsTest: XCTestCase {
    private static let suiteName = "StoredSettingsTest"

    private var userDefaults: UserDefaults!
    private var settings: UserDefaultsSettings!

    override func setUp() {
        super.setUp()
        UserDefaults().removePersistentDomain(forName: Self.suiteName)
        userDefaults = UserDefaults(suiteName: Self.suiteName)
        settings = UserDefaultsSettings(defaults: userDefaults)
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: Self.suiteName)
        super.tearDown()
    }

    func testReadsStoredValues() throws {
        try userDefaults.setPersistentDomain(storedDomain(), forName: Self.suiteName)

        XCTAssertEqual(settings.pgpKeySource, .armor)
        XCTAssertEqual(settings.pgpPublicKeyURL, URL(string: "https://example.com/public.asc"))
        XCTAssertEqual(settings.pgpPrivateKeyURL, URL(fileURLWithPath: "/keys/private key.asc"))
        XCTAssertTrue(settings.isYubiKeyEnabled)
        XCTAssertEqual(settings.pgpPublicKeyArmor, "public armor")
        XCTAssertEqual(settings.pgpPrivateKeyArmor, "private armor")
        XCTAssertEqual(settings.gitSSHPrivateKeyArmor, "ssh armor")
        XCTAssertEqual(settings.passcodeKey, "0123")
        XCTAssertEqual(settings.gitURL, URL(string: "ssh://git@example.com:2222/repo.git"))
        XCTAssertEqual(settings.gitAuthenticationMethod, .key)
        XCTAssertEqual(settings.gitUsername, "user")
        XCTAssertEqual(settings.gitBranchName, "main")
        XCTAssertEqual(settings.gitSSHPrivateKeyURL, URL(string: "https://example.com/id_ed25519?a=b%20c"))
        XCTAssertEqual(settings.gitSSHKeySource, .itunes)
        XCTAssertEqual(settings.gitSignatureName, "Jürgen")
        XCTAssertEqual(settings.gitSignatureEmail, "name@example.com")
        XCTAssertEqual(settings.lastSyncedTime, Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(settings.migrationVersion, 2)
        XCTAssertTrue(settings.isHideUnknownOn)
        XCTAssertTrue(settings.isHideOTPOn)
        XCTAssertTrue(settings.isRememberPGPPassphraseOn)
        XCTAssertTrue(settings.isRememberGitCredentialPassphraseOn)
        XCTAssertTrue(settings.isEnableGPGIDOn)
        XCTAssertFalse(settings.isShowFolderOn)
        XCTAssertTrue(settings.isHidePasswordImagesOn)
        XCTAssertEqual(settings.searchDefault, .current)
        XCTAssertTrue(settings.encryptInArmored)
        XCTAssertTrue(settings.autoCopyOTP)
        let generator = settings.passwordGenerator
        XCTAssertEqual(generator.flavor, .xkcd)
        XCTAssertEqual(generator.length, 5)
        XCTAssertFalse(generator.varyCases)
        XCTAssertFalse(generator.useDigits)
        XCTAssertFalse(generator.useSpecialSymbols)
        XCTAssertEqual(generator.groups, 2)
    }

    func testWritesTheSameEncoding() throws {
        settings.pgpKeySource = .armor
        settings.pgpPublicKeyURL = URL(string: "https://example.com/public.asc")
        settings.pgpPrivateKeyURL = URL(fileURLWithPath: "/keys/private key.asc")
        settings.isYubiKeyEnabled = true
        settings.pgpPublicKeyArmor = "public armor"
        settings.pgpPrivateKeyArmor = "private armor"
        settings.gitSSHPrivateKeyArmor = "ssh armor"
        settings.passcodeKey = "0123"
        settings.gitURL = URL(string: "ssh://git@example.com:2222/repo.git")!
        settings.gitAuthenticationMethod = .key
        settings.gitUsername = "user"
        settings.gitBranchName = "main"
        settings.gitSSHPrivateKeyURL = URL(string: "https://example.com/id_ed25519?a=b%20c")
        settings.gitSSHKeySource = .itunes
        settings.gitSignatureName = "Jürgen"
        settings.gitSignatureEmail = "name@example.com"
        settings.lastSyncedTime = Date(timeIntervalSince1970: 1_700_000_000)
        settings.migrationVersion = 2
        settings.isHideUnknownOn = true
        settings.isHideOTPOn = true
        settings.isRememberPGPPassphraseOn = true
        settings.isRememberGitCredentialPassphraseOn = true
        settings.isEnableGPGIDOn = true
        settings.isShowFolderOn = false
        settings.isHidePasswordImagesOn = true
        settings.searchDefault = .current
        settings.encryptInArmored = true
        settings.autoCopyOTP = true
        settings.passwordGenerator = PasswordGenerator(
            flavor: .xkcd,
            length: 5,
            varyCases: false,
            useDigits: false,
            useSpecialSymbols: false,
            groups: 2
        )

        let written = try XCTUnwrap(userDefaults.persistentDomain(forName: Self.suiteName))
        XCTAssertEqual(try comparableXML(written), try comparableXML(storedDomain()))
    }

    func testUnreadableValuesGiveDefaults() {
        userDefaults.set("unknown", forKey: "pgpKeySource")
        userDefaults.set("unknown", forKey: "gitAuthenticationMethod")
        userDefaults.set(99, forKey: "searchDefault")
        userDefaults.set(Data("{}".utf8), forKey: "passwordGenerator")
        userDefaults.set("yesterday", forKey: "lastSyncedTime")

        XCTAssertNil(settings.pgpKeySource)
        XCTAssertEqual(settings.gitAuthenticationMethod, .password)
        XCTAssertEqual(settings.searchDefault, .all)
        XCTAssertEqual(settings.passwordGenerator.length, PasswordGenerator().length)
        XCTAssertNil(settings.lastSyncedTime)
    }

    func testSettingSearchDefaultToNilRestoresAll() {
        settings.searchDefault = .current

        settings.searchDefault = nil

        XCTAssertNil(userDefaults.object(forKey: "searchDefault"))
        XCTAssertEqual(settings.searchDefault, .all)
    }

    private func storedDomain() throws -> [String: Any] {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "StoredSettings", withExtension: "plist", subdirectory: "Fixtures"))
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        return try XCTUnwrap(plist as? [String: Any])
    }

    /// The domain as XML, which tells booleans from numbers. Archived URLs and JSON are decoded first, because their bytes
    /// can differ between OS versions and runs.
    private func comparableXML(_ domain: [String: Any]) throws -> String {
        let comparable = try domain.mapValues { value -> Any in
            guard let data = value as? Data else {
                return value
            }
            if let url = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSURL.self, from: data) {
                return ["archivedURL": url.absoluteString]
            }
            return ["json": try JSONSerialization.jsonObject(with: data)]
        }
        let data = try PropertyListSerialization.data(fromPropertyList: comparable, format: .xml, options: 0)
        return try XCTUnwrap(String(bytes: data, encoding: .utf8))
    }
}
