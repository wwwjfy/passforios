//
//  SettingsTest.swift
//  PassStorageTests
//

import PassCore
import XCTest

@testable import PassStorage

final class SettingsTest: XCTestCase {
    private static let suiteName = "SettingsTest"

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

    func testEmptySuiteMatchesInMemoryDefaults() {
        assertSameValues(settings, InMemorySettings())
    }

    func testValuesAreStoredUnderExistingKeys() throws {
        let date = Date(timeIntervalSince1970: 1000)
        settings.pgpKeySource = .armor
        settings.pgpPublicKeyURL = URL(string: "https://example.com/public.asc")
        settings.pgpPrivateKeyURL = URL(string: "https://example.com/private.asc")
        settings.isYubiKeyEnabled = true
        settings.passcodeKey = "1234"
        settings.gitURL = URL(string: "ssh://git@example.com/repo.git")!
        settings.gitAuthenticationMethod = .key
        settings.gitUsername = "user"
        settings.gitBranchName = "main"
        settings.gitSSHPrivateKeyURL = URL(string: "https://example.com/id_ed25519")
        settings.gitSSHKeySource = .file
        settings.gitSignatureName = "Name"
        settings.gitSignatureEmail = "name@example.com"
        settings.lastSyncedTime = date
        settings.migrationVersion = 3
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
        var generator = PasswordGenerator()
        generator.length = 42
        settings.passwordGenerator = generator

        XCTAssertEqual(userDefaults.string(forKey: "pgpKeySource"), "armor")
        XCTAssertEqual(userDefaults.url(forKey: "pgpPublicKeyURL"), URL(string: "https://example.com/public.asc"))
        XCTAssertEqual(userDefaults.url(forKey: "pgpPrivateKeyURL"), URL(string: "https://example.com/private.asc"))
        XCTAssertTrue(userDefaults.bool(forKey: "isYubiKeyEnabled"))
        XCTAssertEqual(userDefaults.string(forKey: "passcodeKey"), "1234")
        XCTAssertEqual(userDefaults.url(forKey: "gitURL"), URL(string: "ssh://git@example.com/repo.git"))
        XCTAssertEqual(userDefaults.string(forKey: "gitAuthenticationMethod"), "key")
        XCTAssertEqual(userDefaults.string(forKey: "gitUsername"), "user")
        XCTAssertEqual(userDefaults.string(forKey: "gitBranchName"), "main")
        XCTAssertEqual(userDefaults.url(forKey: "gitSSHPrivateKeyURL"), URL(string: "https://example.com/id_ed25519"))
        XCTAssertEqual(userDefaults.string(forKey: "gitSSHKeySource"), "file")
        XCTAssertEqual(userDefaults.string(forKey: "gitSignatureName"), "Name")
        XCTAssertEqual(userDefaults.string(forKey: "gitSignatureEmail"), "name@example.com")
        XCTAssertEqual(userDefaults.object(forKey: "lastSyncedTime") as? Date, date)
        XCTAssertEqual(userDefaults.integer(forKey: "migrationVersion"), 3)
        let enabledKeys = [
            "isHideUnknownOn", "isHideOTPOn", "isRememberPGPPassphraseOn", "isRememberGitCredentialPassphraseOn",
            "isEnableGPGIDOn", "isHidePasswordImagesOn", "encryptInArmored", "autoCopyOTP",
        ]
        for key in enabledKeys {
            XCTAssertTrue(userDefaults.bool(forKey: key), key)
        }
        XCTAssertNotNil(userDefaults.object(forKey: "isShowFolderOn"))
        XCTAssertFalse(userDefaults.bool(forKey: "isShowFolderOn"))
        XCTAssertEqual(userDefaults.object(forKey: "searchDefault") as? Int, SearchBarScope.current.rawValue)
        let generatorData = try XCTUnwrap(userDefaults.data(forKey: "passwordGenerator"))
        XCTAssertEqual(try JSONDecoder().decode(PasswordGenerator.self, from: generatorData).length, 42)
    }

    func testReadsValuesWrittenByEarlierVersions() throws {
        var generator = PasswordGenerator()
        generator.groups = 6
        userDefaults.set("url", forKey: "pgpKeySource")
        userDefaults.set(URL(string: "https://example.com/repo.git"), forKey: "gitURL")
        userDefaults.set("key", forKey: "gitAuthenticationMethod")
        userDefaults.set("itunes", forKey: "gitSSHKeySource")
        userDefaults.set("legacy", forKey: "pgpPrivateKeyArmor")
        userDefaults.set(true, forKey: "isEnableGPGIDOn")
        userDefaults.set(SearchBarScope.current.rawValue, forKey: "searchDefault")
        userDefaults.set(try JSONEncoder().encode(generator), forKey: "passwordGenerator")

        XCTAssertEqual(settings.pgpKeySource, .url)
        XCTAssertEqual(settings.gitURL, URL(string: "https://example.com/repo.git"))
        XCTAssertEqual(settings.gitAuthenticationMethod, .key)
        XCTAssertEqual(settings.gitSSHKeySource, .itunes)
        XCTAssertEqual(settings.pgpPrivateKeyArmor, "legacy")
        XCTAssertTrue(settings.isEnableGPGIDOn)
        XCTAssertEqual(settings.searchDefault, .current)
        XCTAssertEqual(settings.passwordGenerator.groups, 6)
    }

    func testSettingNilRemovesKey() {
        userDefaults.set("legacy", forKey: "gitSSHPrivateKeyArmor")
        settings.gitSSHKeySource = .url
        settings.gitSSHPrivateKeyURL = URL(string: "https://example.com/id_rsa")

        settings.gitSSHPrivateKeyArmor = nil
        settings.gitSSHKeySource = nil
        settings.gitSSHPrivateKeyURL = nil

        XCTAssertNil(userDefaults.object(forKey: "gitSSHPrivateKeyArmor"))
        XCTAssertNil(userDefaults.object(forKey: "gitSSHKeySource"))
        XCTAssertNil(userDefaults.object(forKey: "gitSSHPrivateKeyURL"))
    }

    func testRemoveAllRestoresDefaults() {
        settings.gitUsername = "user"
        settings.isShowFolderOn = false
        settings.gitSignatureName = "Name"

        settings.removeAll()

        XCTAssertNil(userDefaults.object(forKey: "gitUsername"))
        XCTAssertNil(userDefaults.object(forKey: "isShowFolderOn"))
        XCTAssertNil(userDefaults.object(forKey: "gitSignatureName"))
        assertSameValues(settings, InMemorySettings())
    }

    func testInMemoryRemoveAllRestoresDefaults() {
        let inMemory = InMemorySettings()
        inMemory.gitUsername = "user"
        inMemory.isShowFolderOn = false
        inMemory.pgpKeySource = .file
        inMemory.searchDefault = .current
        inMemory.passwordGenerator.length = 42

        inMemory.removeAll()

        assertSameValues(inMemory, InMemorySettings())
    }

    private func assertSameValues(_ actual: Settings, _ expected: Settings, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.pgpKeySource, expected.pgpKeySource, file: file, line: line)
        XCTAssertEqual(actual.pgpPublicKeyURL, expected.pgpPublicKeyURL, file: file, line: line)
        XCTAssertEqual(actual.pgpPrivateKeyURL, expected.pgpPrivateKeyURL, file: file, line: line)
        XCTAssertEqual(actual.isYubiKeyEnabled, expected.isYubiKeyEnabled, file: file, line: line)
        XCTAssertEqual(actual.pgpPublicKeyArmor, expected.pgpPublicKeyArmor, file: file, line: line)
        XCTAssertEqual(actual.pgpPrivateKeyArmor, expected.pgpPrivateKeyArmor, file: file, line: line)
        XCTAssertEqual(actual.gitSSHPrivateKeyArmor, expected.gitSSHPrivateKeyArmor, file: file, line: line)
        XCTAssertEqual(actual.passcodeKey, expected.passcodeKey, file: file, line: line)
        XCTAssertEqual(actual.gitURL, expected.gitURL, file: file, line: line)
        XCTAssertEqual(actual.gitAuthenticationMethod, expected.gitAuthenticationMethod, file: file, line: line)
        XCTAssertEqual(actual.gitUsername, expected.gitUsername, file: file, line: line)
        XCTAssertEqual(actual.gitBranchName, expected.gitBranchName, file: file, line: line)
        XCTAssertEqual(actual.gitSSHPrivateKeyURL, expected.gitSSHPrivateKeyURL, file: file, line: line)
        XCTAssertEqual(actual.gitSSHKeySource, expected.gitSSHKeySource, file: file, line: line)
        XCTAssertEqual(actual.gitSignatureName, expected.gitSignatureName, file: file, line: line)
        XCTAssertEqual(actual.gitSignatureEmail, expected.gitSignatureEmail, file: file, line: line)
        XCTAssertEqual(actual.lastSyncedTime, expected.lastSyncedTime, file: file, line: line)
        XCTAssertEqual(actual.migrationVersion, expected.migrationVersion, file: file, line: line)
        XCTAssertEqual(actual.isHideUnknownOn, expected.isHideUnknownOn, file: file, line: line)
        XCTAssertEqual(actual.isHideOTPOn, expected.isHideOTPOn, file: file, line: line)
        XCTAssertEqual(actual.isRememberPGPPassphraseOn, expected.isRememberPGPPassphraseOn, file: file, line: line)
        XCTAssertEqual(actual.isRememberGitCredentialPassphraseOn, expected.isRememberGitCredentialPassphraseOn, file: file, line: line)
        XCTAssertEqual(actual.isEnableGPGIDOn, expected.isEnableGPGIDOn, file: file, line: line)
        XCTAssertEqual(actual.isShowFolderOn, expected.isShowFolderOn, file: file, line: line)
        XCTAssertEqual(actual.isHidePasswordImagesOn, expected.isHidePasswordImagesOn, file: file, line: line)
        XCTAssertEqual(actual.searchDefault, expected.searchDefault, file: file, line: line)
        XCTAssertEqual(actual.encryptInArmored, expected.encryptInArmored, file: file, line: line)
        XCTAssertEqual(actual.autoCopyOTP, expected.autoCopyOTP, file: file, line: line)
        let actualGenerator = actual.passwordGenerator
        let expectedGenerator = expected.passwordGenerator
        XCTAssertEqual(actualGenerator.flavor, expectedGenerator.flavor, file: file, line: line)
        XCTAssertEqual(actualGenerator.length, expectedGenerator.length, file: file, line: line)
        XCTAssertEqual(actualGenerator.varyCases, expectedGenerator.varyCases, file: file, line: line)
        XCTAssertEqual(actualGenerator.useDigits, expectedGenerator.useDigits, file: file, line: line)
        XCTAssertEqual(actualGenerator.useSpecialSymbols, expectedGenerator.useSpecialSymbols, file: file, line: line)
        XCTAssertEqual(actualGenerator.groups, expectedGenerator.groups, file: file, line: line)
    }
}
