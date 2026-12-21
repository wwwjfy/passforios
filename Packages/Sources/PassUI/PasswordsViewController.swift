//
//  PasswordsViewController.swift
//  PassUI
//
//  Created by Sun, Mingshen on 12/31/20.
//  Copyright © 2020 Bob Sun. All rights reserved.
//

import PassServices
import UIKit

public class PasswordsViewController: UIViewController {
    @IBOutlet public var tableView: UITableView!

    public var dataSource: PasswordsTableDataSource!
    public weak var selectionDelegate: PasswordSelectionDelegate?

    public lazy var searchController: UISearchController = {
        let uiSearchController = UISearchController(searchResultsController: nil)
        uiSearchController.searchBar.isTranslucent = true
        uiSearchController.obscuresBackgroundDuringPresentation = false
        uiSearchController.searchBar.sizeToFit()
        uiSearchController.searchBar.searchTextField.clearButtonMode = .whileEditing
        return uiSearchController
    }()

    public lazy var searchBar: UISearchBar = self.searchController.searchBar

    override public func viewDidLoad() {
        super.viewDidLoad()

        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false

        searchBar.delegate = self

        tableView.delegate = self
        tableView.dataSource = dataSource
    }

    public func showPasswordsWithSuggestion(matching text: String) {
        dataSource.showTableEntriesWithSuggestion(matching: text)
        tableView.reloadData()
    }
}

extension PasswordsViewController: UISearchBarDelegate {
    public func searchBar(_: UISearchBar, textDidChange searchText: String) {
        dataSource.showTableEntries(matching: searchText)
        tableView.reloadData()
    }

    public func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
    }

    public func searchBarCancelButtonClicked(_: UISearchBar) {
        dataSource.showTableEntries(matching: "")
        tableView.reloadData()
    }
}

extension PasswordsViewController: UITableViewDelegate {
    public func tableView(_: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let entry = dataSource.tableEntry(at: indexPath)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        selectionDelegate?.selected(password: entry)
    }
}
