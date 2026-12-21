//
//  AboutRepositoryTableViewController.swift
//  pass
//
//  Created by Mingshen Sun on 9/2/2017.
//  Copyright © 2017 Bob Sun. All rights reserved.
//

import Combine
import PassCore
import PassGit
import PassServices
import PassStorage
import UIKit

class AboutRepositoryTableViewController: BasicStaticTableViewController, EnvironmentReceiving {
    var environment: AppEnvironment!

    private static let VALUE_NOT_AVAILABLE = "ValueNotAvailable".localize()

    private var needRefresh = false
    private var storeObservation: AnyCancellable?
    private var indicator = UIActivityIndicatorView(style: .medium)

    private var passwordStore: PasswordStore {
        environment.passwordStore
    }

    override func prepare(for segue: UIStoryboardSegue, sender _: Any?) {
        environment.inject(into: segue.destination)
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        indicator.center = CGPoint(x: view.bounds.midX, y: view.bounds.height * 0.382)
        tableView.addSubview(indicator)

        setTableData()

        // all password store updates (including erase, discard) will trigger the refresh
        storeObservation = passwordStore.observeEvents { [weak self] event in
            if event == .updated {
                self?.needRefresh = true
            }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if needRefresh {
            setTableData()
            needRefresh = false
        }
    }

    private func setTableData() {
        // clear current contents (if any)
        tableData.removeAll(keepingCapacity: true)
        tableView.reloadData()
        indicator.startAnimating()

        // reload the table
        Task {
            let passwords = numberOfPasswordsString()
            let size = await sizeOfRepositoryString()
            let localCommits = await String(passwordStore.numberOfLocalCommits)
            let lastSynced = lastSyncedTimeString()
            let commits = await numberOfCommitsString()

            let type = UITableViewCell.AccessoryType.none
            tableData = [
                // section 0
                [
                    [.style: CellDataStyle.value1, .accessoryType: type, .title: "Passwords".localize(), .detailText: passwords],
                    [.style: CellDataStyle.value1, .accessoryType: type, .title: "Size".localize(), .detailText: size],
                    [.style: CellDataStyle.value1, .accessoryType: type, .title: "LocalCommits".localize(), .detailText: localCommits],
                    [.style: CellDataStyle.value1, .accessoryType: type, .title: "LastSynced".localize(), .detailText: lastSynced],
                    [.style: CellDataStyle.value1, .accessoryType: type, .title: "Commits".localize(), .detailText: commits],
                    [.title: "CommitLogs".localize(), .action: "segue", .link: "showCommitLogsSegue"],
                ],
            ]
            indicator.stopAnimating()
            tableView.reloadData()
        }
    }

    private func numberOfPasswordsString() -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = NumberFormatter.Style.decimal
        return formatter.string(from: NSNumber(value: passwordStore.numberOfPasswords)) ?? ""
    }

    private func sizeOfRepositoryString() async -> String {
        let passwordStore = passwordStore
        let size = await Task.detached { passwordStore.sizeOfRepositoryByteCount }.value
        return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: ByteCountFormatter.CountStyle.file)
    }

    private func lastSyncedTimeString() -> String {
        guard let date = passwordStore.lastSyncedTime else {
            return "SyncAgain?".localize()
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    private func numberOfCommitsString() async -> String {
        if let numberOfCommits = await passwordStore.numberOfCommits {
            return String(numberOfCommits)
        }
        return Self.VALUE_NOT_AVAILABLE
    }
}
