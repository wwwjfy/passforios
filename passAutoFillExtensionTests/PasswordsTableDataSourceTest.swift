//
//  PasswordsTableDataSourceTest.swift
//  passAutoFillExtensionTests
//

import PassServices
import PassStorage
import PassUI
import UIKit
import XCTest

@MainActor
final class PasswordsTableDataSourceTest: XCTestCase {
    private var factory: PasswordEntryFactory!
    private let tableView = UITableView()

    override func setUp() async throws {
        try await super.setUp()
        factory = PasswordEntryFactory()
        tableView.register(PasswordTableViewCell.self, forCellReuseIdentifier: "passwordTableViewCell")
    }

    private func makeDataSource() -> PasswordsTableDataSource {
        PasswordsTableDataSource(entries: factory.entries("github.gpg", "work/github.com.gpg", "email/work.gpg", "bank.gpg"))
    }

    private func titles(_ dataSource: PasswordsTableDataSource, section: Int) -> [String] {
        dataSource.tableEntries(at: section).map(\.title)
    }

    func testInitiallyShowsAllEntriesInOneSectionWithoutHeader() {
        let dataSource = makeDataSource()

        XCTAssertEqual(dataSource.numberOfSections(in: tableView), 1)
        XCTAssertEqual(dataSource.tableView(tableView, numberOfRowsInSection: 0), 4)
        XCTAssertNil(dataSource.tableView(tableView, titleForHeaderInSection: 0))
    }

    func testEmptyDataSource() {
        let dataSource = PasswordsTableDataSource()

        XCTAssertEqual(dataSource.numberOfSections(in: tableView), 1)
        XCTAssertEqual(dataSource.tableView(tableView, numberOfRowsInSection: 0), 0)
    }

    func testSearchFiltersEntries() {
        let dataSource = makeDataSource()

        dataSource.showTableEntries(matching: "github")

        XCTAssertEqual(dataSource.numberOfSections(in: tableView), 1)
        XCTAssertEqual(titles(dataSource, section: 0), ["github", "github.com"])
    }

    func testSearchMatchesFolderName() {
        let dataSource = makeDataSource()

        dataSource.showTableEntries(matching: "email")

        XCTAssertEqual(titles(dataSource, section: 0), ["work"])
    }

    func testSearchWithoutMatchShowsNothing() {
        let dataSource = makeDataSource()

        dataSource.showTableEntries(matching: "nothing")

        XCTAssertEqual(dataSource.tableView(tableView, numberOfRowsInSection: 0), 0)
    }

    func testEmptySearchRestoresAllEntries() {
        let dataSource = makeDataSource()
        dataSource.showTableEntries(matching: "github")

        dataSource.showTableEntries(matching: "")

        XCTAssertEqual(dataSource.tableView(tableView, numberOfRowsInSection: 0), 4)
    }

    func testSuggestionSplitsEntriesIntoSuggestedAndOther() {
        let dataSource = makeDataSource()

        dataSource.showTableEntriesWithSuggestion(matching: "www.github.com")

        XCTAssertEqual(dataSource.numberOfSections(in: tableView), 2)
        XCTAssertEqual(titles(dataSource, section: 0), ["github", "github.com"])
        XCTAssertEqual(titles(dataSource, section: 1), ["work", "bank"])
        XCTAssertEqual(dataSource.tableView(tableView, titleForHeaderInSection: 0), "Suggested Passwords")
        XCTAssertEqual(dataSource.tableView(tableView, titleForHeaderInSection: 1), "Other Passwords")
        XCTAssertEqual(dataSource.tableEntry(at: IndexPath(row: 1, section: 1)).title, "bank")
    }

    func testSuggestionWithoutMatchShowsAllEntriesInOneSection() {
        let dataSource = makeDataSource()

        dataSource.showTableEntriesWithSuggestion(matching: "example.org")

        XCTAssertEqual(dataSource.numberOfSections(in: tableView), 1)
        XCTAssertEqual(dataSource.tableView(tableView, numberOfRowsInSection: 0), 4)
        XCTAssertNil(dataSource.tableView(tableView, titleForHeaderInSection: 0))
    }

    func testSuggestionForEmptyHostShowsAllEntries() {
        let dataSource = makeDataSource()

        dataSource.showTableEntriesWithSuggestion(matching: "")

        XCTAssertEqual(dataSource.numberOfSections(in: tableView), 1)
        XCTAssertEqual(dataSource.tableView(tableView, numberOfRowsInSection: 0), 4)
    }

    func testSuggestionIsComputedOnlyOnce() {
        let dataSource = makeDataSource()
        dataSource.showTableEntriesWithSuggestion(matching: "github.com")

        dataSource.showTableEntriesWithSuggestion(matching: "bank")

        XCTAssertEqual(titles(dataSource, section: 0), ["github", "github.com"])
        XCTAssertEqual(titles(dataSource, section: 1), ["work", "bank"])
    }

    func testSearchHidesSuggestionsAndShowsAllPasswordsHeader() {
        let dataSource = makeDataSource()
        dataSource.showTableEntriesWithSuggestion(matching: "github.com")

        dataSource.showTableEntries(matching: "bank")

        XCTAssertEqual(dataSource.numberOfSections(in: tableView), 1)
        XCTAssertEqual(titles(dataSource, section: 0), ["bank"])
        XCTAssertEqual(dataSource.tableView(tableView, titleForHeaderInSection: 0), "All Passwords")
    }

    func testClearingSearchBringsSuggestionsBack() {
        let dataSource = makeDataSource()
        dataSource.showTableEntriesWithSuggestion(matching: "github.com")
        dataSource.showTableEntries(matching: "bank")

        dataSource.showTableEntries(matching: "")

        XCTAssertEqual(dataSource.numberOfSections(in: tableView), 2)
        XCTAssertEqual(titles(dataSource, section: 0), ["github", "github.com"])
    }

    func testCellShowsTitleAndSyncMarker() throws {
        let dataSource = PasswordsTableDataSource(entries: [factory.entry("synced.gpg"), factory.entry("pending.gpg", isSynced: false)])

        let synced = dataSource.tableView(tableView, cellForRowAt: IndexPath(row: 0, section: 0))
        let pending = dataSource.tableView(tableView, cellForRowAt: IndexPath(row: 1, section: 0))

        XCTAssertEqual(synced.textLabel?.text, "synced")
        XCTAssertEqual(pending.textLabel?.text, "↻ pending")
        XCTAssertEqual(synced.accessoryType, .none)
    }
}
