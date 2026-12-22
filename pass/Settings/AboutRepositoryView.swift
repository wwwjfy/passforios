//
//  AboutRepositoryView.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Combine
import Observation
import PassCore
import PassGit
import PassServices
import SwiftUI

/// Statistics of the password repository. Loaded when shown, and again after the store changed.
@MainActor
@Observable
final class AboutRepositoryModel {
    struct Statistic: Equatable {
        let title: String
        let value: String
    }

    /// `nil` while loading.
    private(set) var statistics: [Statistic]?

    @ObservationIgnored private let passwordStore: PasswordStore
    @ObservationIgnored private var needsRefresh = true
    @ObservationIgnored private var storeObservation: AnyCancellable?

    init(passwordStore: PasswordStore) {
        self.passwordStore = passwordStore
        self.storeObservation = passwordStore.observeEvents { [weak self] event in
            if event == .updated {
                self?.needsRefresh = true
            }
        }
    }

    func refreshIfNeeded() async {
        guard needsRefresh else {
            return
        }
        needsRefresh = false
        statistics = nil
        let passwordStore = passwordStore
        let passwords = Self.decimal(passwordStore.numberOfPasswords)
        let byteCount = await Task.detached { passwordStore.sizeOfRepositoryByteCount }.value
        let localCommits = await String(passwordStore.numberOfLocalCommits)
        let lastSynced = Self.lastSynced(passwordStore.lastSyncedTime)
        let commits = await passwordStore.numberOfCommits.map(String.init) ?? "ValueNotAvailable".localize()
        statistics = [
            Statistic(title: "Passwords".localize(), value: passwords),
            Statistic(title: "Size".localize(), value: ByteCountFormatter.string(fromByteCount: Int64(byteCount), countStyle: .file)),
            Statistic(title: "LocalCommits".localize(), value: localCommits),
            Statistic(title: "LastSynced".localize(), value: lastSynced),
            Statistic(title: "Commits".localize(), value: commits),
        ]
    }

    private static func decimal(_ number: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: number)) ?? ""
    }

    static func lastSynced(_ date: Date?) -> String {
        guard let date else {
            return "SyncAgain?".localize()
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

struct AboutRepositoryView: View {
    let model: AboutRepositoryModel
    let showCommitLogs: () -> Void

    var body: some View {
        List {
            if let statistics = model.statistics {
                SwiftUI.Section {
                    ForEach(statistics, id: \.title) { statistic in
                        LabeledContent(statistic.title, value: statistic.value)
                    }
                    DisclosureRow(title: "CommitLogs".localize(), action: showCommitLogs)
                }
            }
        }
        .overlay {
            if model.statistics == nil {
                ProgressView()
            }
        }
        .navigationTitle("AboutRepository".localize())
        .task { await model.refreshIfNeeded() }
    }
}
