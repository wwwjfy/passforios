//
//  PasswordListModelTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import PassCore
import PassServices
import PassStorage
import XCTest

@testable import Pass

@MainActor
final class PasswordListModelTest: XCTestCase {
    private struct NoPassphrase: PassphraseProvider {
        func passphrase(for _: PassphraseRequest, prefill _: String?) -> String? {
            nil
        }
    }

    private var test: TestEnvironment!
    private let progress = RecordingProgressPresenter()

    override func setUp() async throws {
        try await super.setUp()
        test = TestEnvironment()
        test.settings.isShowFolderOn = true
    }

    override func tearDown() async throws {
        test.removeRepository()
        test = nil
        try await super.tearDown()
    }

    @discardableResult
    private func add(_ path: String) async throws -> PasswordEntity? {
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        return try await test.environment.passwordStore.index.insert(Password(name: name, path: path, plainText: "secret"))
    }

    private func makeModel(folder: String? = nil) -> PasswordListModel {
        let folder = folder.flatMap(test.environment.passwordStore.fetchPasswordEntity(with:))
        return PasswordListModel(environment: test.environment, folder: folder, progressPresenter: progress) { _ in NoPassphrase() }
    }

    private func titles(_ model: PasswordListModel) -> [[String]] {
        model.groups.map { $0.entries.map(\.title) }
    }

    func testGroupsEntriesByTheirFirstLetterInOrder() async throws {
        for path in ["gitlab.gpg", "amazon.gpg", "github.gpg"] {
            try await add(path)
        }

        let model = makeModel()

        XCTAssertEqual(model.groups.map(\.title), ["A", "G"])
        XCTAssertEqual(titles(model), [["amazon"], ["github", "gitlab"]])
        XCTAssertFalse(model.showsGroupTitles)
    }

    func testShowsGroupTitlesForMoreThanSixGroupsWhileNotSearching() async throws {
        for letter in "abcdefg" {
            try await add("\(letter)site.gpg")
        }

        let model = makeModel()
        XCTAssertTrue(model.showsGroupTitles)

        model.isSearchPresented = true
        XCTAssertFalse(model.showsGroupTitles)
    }

    func testRootListsFoldersAndAFolderListsItsChildren() async throws {
        try await add("github.gpg")
        try await add("email/work.gpg")

        XCTAssertEqual(titles(makeModel()), [["email"], ["github"]])
        let folder = makeModel(folder: "email")
        XCTAssertEqual(titles(folder), [["work"]])
        XCTAssertEqual(folder.title, "email")
        XCTAssertFalse(folder.isRoot)
        XCTAssertEqual(makeModel().title, "PasswordStore".localize())
    }

    func testListsAllPasswordsWithoutFoldersWhenFoldersAreHidden() async throws {
        test.settings.isShowFolderOn = false
        try await add("github.gpg")
        try await add("email/work.gpg")

        let model = makeModel()

        XCTAssertEqual(titles(model), [["github"], ["work"]])
        XCTAssertEqual(model.searchScopes, [])
    }

    func testSearchFindsPasswordsInAllFoldersByDefault() async throws {
        test.settings.searchDefault = .all
        try await add("github.gpg")
        try await add("email/work.gpg")
        let model = makeModel()
        XCTAssertEqual(model.searchScopes, [.current, .all])

        model.isSearchPresented = true
        XCTAssertEqual(model.searchScope, .all)
        XCTAssertEqual(titles(model), [["github"], ["work"]])
        model.searchText = "work"

        XCTAssertEqual(titles(model), [["work"]])
    }

    func testSearchInTheCurrentFolderWhenThatIsTheDefault() async throws {
        test.settings.searchDefault = .current
        try await add("github.gpg")
        try await add("email/work.gpg")
        let model = makeModel()

        model.isSearchPresented = true
        XCTAssertEqual(model.searchScope, .current)
        model.searchText = "work"
        XCTAssertEqual(titles(model), [])
        model.searchText = "git"
        XCTAssertEqual(titles(model), [["github"]])

        model.searchScope = .all
        model.searchText = "work"
        XCTAssertEqual(titles(model), [["work"]])
    }

    func testEndingTheSearchClearsTheTextAndShowsTheFolderAgain() async throws {
        try await add("github.gpg")
        try await add("email/work.gpg")
        let model = makeModel()
        model.isSearchPresented = true
        model.searchText = "work"

        model.isSearchPresented = false

        XCTAssertEqual(model.searchText, "")
        XCTAssertEqual(titles(model), [["email"], ["github"]])
    }

    func testUnsyncedFilterShowsOnlyUnsyncedEntries() async throws {
        try await add("github.gpg")?.isSynced = true
        try await add("gitlab.gpg")
        let model = makeModel()
        XCTAssertEqual(titles(model), [["github", "gitlab"]])

        model.isViewingUnsynced = true

        XCTAssertEqual(titles(model), [["gitlab"]])
        XCTAssertEqual(model.title, "Unsynced")
        XCTAssertTrue(model.offersUnsyncedFilter)
        model.reload()
        XCTAssertEqual(titles(model), [["gitlab"]])
    }

    func testSelectingAFolderShowsIt() async throws {
        try await add("email/work.gpg")
        let model = makeModel()
        var shown: [String] = []
        model.navigation.showFolder = { shown.append($0.path) }

        model.select(try XCTUnwrap(model.groups.first?.entries.first))

        XCTAssertEqual(shown, ["email"])
    }

    func testSelectingAPasswordNeedsAKeyOrYubiKey() async throws {
        try await add("github.gpg")
        let model = makeModel()
        var shown: [String] = []
        model.navigation.showPassword = { shown.append($0.path) }
        let entry = try XCTUnwrap(model.groups.first?.entries.first)

        model.select(entry)
        XCTAssertEqual(shown, [])
        XCTAssertEqual(model.alert?.title, "CannotShowPassword".localize())

        test.settings.isYubiKeyEnabled = true
        model.select(entry)
        XCTAssertEqual(shown, ["github.gpg"])
    }

    func testSelectingASearchResultEndsTheSearch() async throws {
        test.settings.searchDefault = .all
        test.settings.isYubiKeyEnabled = true
        try await add("github.gpg")
        try await add("email/work.gpg")
        let model = makeModel()
        var shown: [String] = []
        model.navigation.showPassword = { shown.append($0.path) }
        model.navigation.showFolder = { shown.append($0.path) }

        for (query, scope) in [("work", SearchBarScope.all), ("email", .current)] {
            model.isSearchPresented = true
            model.searchScope = scope
            model.searchText = query
            model.select(try XCTUnwrap(model.groups.first?.entries.first))

            XCTAssertFalse(model.isSearchPresented)
            XCTAssertEqual(model.searchText, "")
        }

        XCTAssertEqual(shown, ["email/work.gpg", "email"])
        XCTAssertEqual(titles(model), [["email"], ["github"]])
    }

    func testAddingAPasswordNeedsAKeyAndARepository() {
        let model = makeModel()
        var added = false
        model.navigation.addPassword = { _ in added = true }

        model.addPassword()

        XCTAssertFalse(added)
        XCTAssertEqual(model.alert?.title, "CannotAddPassword".localize())
    }

    func testCopyingIgnoresFolders() async throws {
        try await add("email/work.gpg")
        try await add("github.gpg")
        let model = makeModel()
        var copied: [String] = []
        model.navigation.copyPassword = { copied.append($0) }

        model.groups.flatMap(\.entries).forEach(model.copyPassword(of:))

        XCTAssertEqual(copied, ["github.gpg"])
    }

    func testReloadLeavesAFolderThatIsGone() async throws {
        try await add("email/work.gpg")
        let model = makeModel(folder: "email")
        var left = false
        model.navigation.leaveFolder = { left = true }

        await test.environment.passwordStore.index.deleteAll()
        model.reload()

        XCTAssertTrue(left)
        XCTAssertEqual(titles(model), [])
    }

    func testReloadsWhenTheStoreChanges() async throws {
        let model = makeModel()
        try await add("github.gpg")

        NotificationCenter.default.post(name: .passwordDisplaySettingChanged, object: nil)

        XCTAssertEqual(titles(model), [["github"]])
    }

    func testSearchShortcutPresentsTheSearchOfTheRootListOnly() async throws {
        try await add("email/work.gpg")
        let root = makeModel()
        let folder = makeModel(folder: "email")

        NotificationCenter.default.post(name: .passwordSearch, object: nil)

        XCTAssertTrue(root.isSearchPresented)
        XCTAssertFalse(folder.isSearchPresented)
    }

    func testSyncWithoutARepositoryShowsAnError() async {
        let model = makeModel()

        await model.sync()

        XCTAssertEqual(model.alert?.message, "NoPasswordStore.".localize())
        XCTAssertEqual(progress.calls, [])
    }

    func testScrollToTopIsRequestedEachTime() {
        let model = makeModel()

        model.scrollToTop()
        model.scrollToTop()

        XCTAssertEqual(model.scrollToTopRequests, 2)
    }
}
