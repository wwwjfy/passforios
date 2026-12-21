//
//  CommitLogsTableViewController.swift
//  pass
//
//  Created by Mingshen Sun on 28/2/2017.
//  Copyright © 2017 Bob Sun. All rights reserved.
//

import Combine
import PassCore
import PassGit
import PassServices
import PassUI
import UIKit

class CommitLogsTableViewController: UITableViewController, EnvironmentReceiving {
    var environment: AppEnvironment!

    var commits: [GitCommit] = []
    private var storeObservation: AnyCancellable?
    private var passwordStore: PasswordStore {
        environment.passwordStore
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        storeObservation = passwordStore.observeEvents { [weak self] event in
            if event == .updated {
                self?.updateCommitLogs()
            }
        }
        updateCommitLogs()
        tableView.estimatedRowHeight = 50
        tableView.rowHeight = UITableView.automaticDimension
    }

    override func tableView(_: UITableView, numberOfRowsInSection _: Int) -> Int {
        commits.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "commitLogCell", for: indexPath)
        let formatter = DateFormatter()
        formatter.dateStyle = DateFormatter.Style.medium
        formatter.timeStyle = .medium
        let dateString = formatter.string(from: commits[indexPath.row].date)

        let author = cell.contentView.viewWithTag(200) as? UILabel
        let dateLabel = cell.contentView.viewWithTag(201) as? UILabel
        let messageLabel = cell.contentView.viewWithTag(202) as? UILabel
        author?.text = commits[indexPath.row].author?.name
        dateLabel?.text = dateString
        messageLabel?.text = commits[indexPath.row].message?.trimmed
        return cell
    }

    private func updateCommitLogs() {
        Task {
            do {
                commits = try await passwordStore.getRecentCommits(count: 20)
            } catch {
                commits = []
                Utils.alert(title: "Error".localize(), message: error.localizedDescription, controller: self, completion: nil)
            }
            tableView.reloadData()
        }
    }
}
