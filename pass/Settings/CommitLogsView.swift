//
//  CommitLogsView.swift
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

/// The 20 most recent commits, reloaded when the store changes.
@MainActor
@Observable
final class CommitLogsModel {
    private(set) var commits: [GitCommit] = []
    var alert: MessageAlert?

    @ObservationIgnored private let passwordStore: PasswordStore
    @ObservationIgnored private var storeObservation: AnyCancellable?

    init(passwordStore: PasswordStore) {
        self.passwordStore = passwordStore
        self.storeObservation = passwordStore.observeEvents { [weak self] event in
            if event == .updated {
                Task { await self?.load() }
            }
        }
    }

    func load() async {
        do {
            commits = try await passwordStore.getRecentCommits(count: 20)
        } catch {
            commits = []
            alert = .error(error)
        }
    }
}

struct CommitLogsView: View {
    @Bindable var model: CommitLogsModel

    var body: some View {
        List(model.commits, id: \.sha) { commit in
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(commit.author?.name ?? "")
                    Spacer()
                    Text(commit.date.formatted(date: .abbreviated, time: .standard))
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
                Text(commit.message?.trimmed ?? "")
            }
        }
        .listStyle(.plain)
        .navigationTitle("RecentCommitLog".localize())
        .task { await model.load() }
        .messageAlert($model.alert)
    }
}
