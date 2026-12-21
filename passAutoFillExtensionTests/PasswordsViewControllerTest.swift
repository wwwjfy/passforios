//
//  PasswordsViewControllerTest.swift
//  passAutoFillExtensionTests
//

import PassServices
import PassUI
import UIKit
import XCTest

@MainActor
final class PasswordsViewControllerTest: XCTestCase {
    private final class SelectionSpy: PasswordSelectionDelegate {
        var selected: [PasswordTableEntry] = []

        func selected(password: PasswordTableEntry) {
            selected.append(password)
        }
    }

    private var factory: PasswordEntryFactory!
    private var viewController: PasswordsViewController!
    private var selectionSpy: SelectionSpy!

    override func setUp() async throws {
        try await super.setUp()
        factory = PasswordEntryFactory()
        selectionSpy = SelectionSpy()
        let tableView = UITableView()
        tableView.register(PasswordTableViewCell.self, forCellReuseIdentifier: "passwordTableViewCell")
        viewController = PasswordsViewController()
        viewController.tableView = tableView
        viewController.dataSource = PasswordsTableDataSource(entries: factory.entries("github.gpg", "email/work.gpg", "bank.gpg"))
        viewController.selectionDelegate = selectionSpy
        viewController.loadViewIfNeeded()
    }

    private var tableView: UITableView {
        viewController.tableView
    }

    func testViewDidLoadWiresTableAndSearch() {
        XCTAssertTrue(tableView.dataSource === viewController.dataSource)
        XCTAssertTrue(tableView.delegate === viewController)
        XCTAssertTrue(viewController.navigationItem.searchController === viewController.searchController)
        XCTAssertTrue(viewController.searchBar.delegate === viewController)
        XCTAssertFalse(viewController.navigationItem.hidesSearchBarWhenScrolling)
        XCTAssertFalse(viewController.searchController.obscuresBackgroundDuringPresentation)
    }

    func testShowPasswordsWithSuggestionReloadsTable() {
        viewController.showPasswordsWithSuggestion(matching: "github.com")

        XCTAssertEqual(tableView.numberOfSections, 2)
        XCTAssertEqual(tableView.numberOfRows(inSection: 0), 1)
        XCTAssertEqual(tableView.numberOfRows(inSection: 1), 2)
    }

    func testTypingInSearchBarFiltersTable() {
        viewController.searchBar(viewController.searchBar, textDidChange: "bank")

        XCTAssertEqual(tableView.numberOfSections, 1)
        XCTAssertEqual(tableView.numberOfRows(inSection: 0), 1)
    }

    func testCancellingSearchShowsAllEntries() {
        viewController.searchBar(viewController.searchBar, textDidChange: "bank")

        viewController.searchBarCancelButtonClicked(viewController.searchBar)

        XCTAssertEqual(tableView.numberOfRows(inSection: 0), 3)
    }

    func testSelectingRowNotifiesDelegate() {
        viewController.showPasswordsWithSuggestion(matching: "github.com")

        viewController.tableView(tableView, didSelectRowAt: IndexPath(row: 1, section: 1))

        XCTAssertEqual(selectionSpy.selected.map(\.passwordEntity.path), ["bank.gpg"])
    }
}
