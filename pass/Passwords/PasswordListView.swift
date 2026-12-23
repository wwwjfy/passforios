//
//  PasswordListView.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import Combine
import Observation
import PassCore
import PassGit
import PassServices
import PassStorage
import SwiftUI
import UIKit

/// The passwords of a folder (or of the whole store when folders are hidden): search, the unsynced filter and syncing.
@MainActor
@Observable
final class PasswordListModel {
    typealias PassphraseProviderFactory = (_ willPresent: @escaping @MainActor () -> Void) -> PassphraseProvider

    struct Group: Identifiable {
        let title: String
        let entries: [PasswordTableEntry]

        var id: String { title }
    }

    /// What the list asks its coordinator to do.
    struct Navigation {
        var showFolder: (PasswordEntity) -> Void = { _ in }
        var showPassword: (PasswordEntity) -> Void = { _ in }
        var addPassword: (_ folderPath: String?) -> Void = { _ in }
        var copyPassword: (_ path: String) -> Void = { _ in }
        /// The shown folder no longer exists.
        var leaveFolder: () -> Void = {}
        var onAppear: () -> Void = {}
    }

    static let hideGroupTitlesThreshold = 6
    /// Leaves time for the progress overlay to disappear.
    static let errorAlertDelay = Duration.milliseconds(800)

    @ObservationIgnored private let environment: AppEnvironment
    @ObservationIgnored private let progressPresenter: ProgressPresenting
    @ObservationIgnored private let makePassphraseProvider: PassphraseProviderFactory
    @ObservationIgnored private var observations: [AnyCancellable] = []
    /// Kept so the list can be reloaded after the store re-created its entities.
    @ObservationIgnored private let folderPath: String?
    @ObservationIgnored var navigation = Navigation()

    private var settings: Settings { environment.settings }
    private var passwordStore: PasswordStore { environment.passwordStore }

    private(set) var folder: PasswordEntity?
    private(set) var groups: [Group] = []
    private(set) var hasLocalCommits = false
    private(set) var showsGroupTitles = false
    private(set) var searchScopes: [SearchBarScope] = []
    private(set) var scrollToTopRequests = 0
    var alert: MessageAlert?

    var isViewingUnsynced = false {
        didSet { rebuild() }
    }

    var searchText = "" {
        didSet { rebuild() }
    }

    var searchScope = SearchBarScope.all {
        didSet { rebuild() }
    }

    var isSearchPresented = false {
        didSet {
            guard isSearchPresented != oldValue else {
                return
            }
            if isSearchPresented {
                searchScope = settings.searchDefault == .all ? .all : .current
            } else {
                searchText = ""
            }
            rebuild()
        }
    }

    init(
        environment: AppEnvironment,
        folder: PasswordEntity?,
        progressPresenter: ProgressPresenting,
        makePassphraseProvider: @escaping PassphraseProviderFactory
    ) {
        self.environment = environment
        self.folder = folder
        self.folderPath = folder?.path
        self.progressPresenter = progressPresenter
        self.makePassphraseProvider = makePassphraseProvider
        observeChanges()
        reload()
    }

    var isRoot: Bool {
        folderPath == nil
    }

    var title: String {
        if isViewingUnsynced {
            return "Unsynced"
        }
        return folder?.name ?? "PasswordStore".localize()
    }

    /// The All/Unsynced menu is offered while there are local commits, and to leave the unsynced view.
    var offersUnsyncedFilter: Bool {
        hasLocalCommits || isViewingUnsynced
    }

    func reload() {
        if let folderPath {
            folder = passwordStore.fetchPasswordEntity(with: folderPath)
            if folder == nil {
                navigation.leaveFolder()
            }
        }
        searchScopes = settings.isShowFolderOn ? SearchBarScope.allCases : []
        rebuild()
        Task { hasLocalCommits = await passwordStore.numberOfLocalCommits != 0 }
    }

    func scrollToTop() {
        scrollToTopRequests += 1
    }

    /// Shows the entry; choosing it ends the search.
    func select(_ entry: PasswordTableEntry) {
        defer { isSearchPresented = false }
        if entry.isDir {
            navigation.showFolder(entry.passwordEntity)
            return
        }
        guard settings.isYubiKeyEnabled || environment.pgpAgent.isPrepared else {
            alert = MessageAlert(title: "CannotShowPassword".localize(), message: "PgpKeyNotSet.".localize())
            return
        }
        navigation.showPassword(entry.passwordEntity)
    }

    func copyPassword(of entry: PasswordTableEntry) {
        guard !entry.isDir else {
            return
        }
        navigation.copyPassword(entry.passwordEntity.path)
    }

    func addPassword() {
        guard environment.pgpAgent.isPrepared, passwordStore.isRepositoryOpen else {
            alert = MessageAlert(title: "CannotAddPassword".localize(), message: "MakeSurePgpAndGitProperlySet.".localize())
            return
        }
        navigation.addPassword(folderPath)
    }

    /// Pulls, then pushes local commits; the progress overlay shows how far it got.
    func sync() async {
        guard passwordStore.repositoryExists() else {
            try? await Task.sleep(for: Self.errorAlertDelay)
            alert = MessageAlert(title: "Error".localize(), message: "NoPasswordStore.".localize())
            return
        }
        let progressPresenter = progressPresenter
        let passwordStore = passwordStore
        progressPresenter.setAppearance(.light)
        progressPresenter.show(status: "SyncingPasswordStore".localize())
        let gitCredential = GitCredential.from(
            authenticationMethod: settings.gitAuthenticationMethod,
            userName: settings.gitUsername,
            keyStore: environment.keychain,
            settings: settings
        )
        let passphraseProvider = makePassphraseProvider { progressPresenter.dismiss() }
        do {
            try await gitCredential.withCredentialOptions(passphraseProvider: passphraseProvider) { options in
                try await passwordStore.pullRepository(options: options) { progress, _ in
                    Task { @MainActor in
                        progressPresenter.showProgress(progress.receivedFraction, status: "PullingFromRemoteRepository".localize())
                    }
                }
            }
            if await passwordStore.numberOfLocalCommits > 0 {
                try await gitCredential.withCredentialOptions(passphraseProvider: passphraseProvider) { options in
                    try await passwordStore.pushRepository(options: options) { progress, _ in
                        Task { @MainActor in
                            progressPresenter.showProgress(progress.fractionCompleted, status: "PushingToRemoteRepository".localize())
                        }
                    }
                }
            }
            progressPresenter.flashSuccess("Done".localize())
        } catch {
            progressPresenter.dismiss()
            var message = error.localizedDescription
            if error.isWrongSSHKeyPassphrase {
                message = message | "RecoverySuggestion.".localize()
            }
            try? await Task.sleep(for: Self.errorAlertDelay)
            alert = MessageAlert(title: "Error".localize(), message: message)
        }
    }

    private func observeChanges() {
        observations.append(passwordStore.observeEvents { [weak self] event in
            if event == .updated {
                self?.reload()
            } else if event == .pushed {
                self?.refreshLocalCommits()
            }
        })
        let center = NotificationCenter.default
        let reloadingNotifications: [Notification.Name] = [.passwordDisplaySettingChanged, UIApplication.willEnterForegroundNotification]
        for name in reloadingNotifications {
            observations.append(center.publisher(for: name).sink { [weak self] _ in
                MainActor.assumeIsolated { self?.reload() }
            })
        }
        observations.append(center.publisher(for: .passwordSearch).sink { [weak self] _ in
            MainActor.assumeIsolated {
                if self?.isRoot == true {
                    self?.isSearchPresented = true
                }
            }
        })
    }

    private func refreshLocalCommits() {
        Task { hasLocalCommits = await passwordStore.numberOfLocalCommits != 0 }
    }

    private func rebuild() {
        let showsFolder = isSearchPresented ? searchScope == .current : settings.isShowFolderOn
        let entries = showsFolder ? passwordStore.fetchPasswordEntityCoreData(parent: folder) : passwordStore.fetchPasswordEntityCoreData(withDir: false)
        var all = Self.groups(of: entries.map(PasswordTableEntry.init))
        if isViewingUnsynced {
            all = Self.filter(all) { !$0.isSynced }
        }
        if isSearchPresented, !searchText.isEmpty {
            all = Self.filter(all) { $0.matches(searchText) }
        }
        groups = all
        showsGroupTitles = !isSearchPresented && groups.count > Self.hideGroupTitlesThreshold
    }

    /// Sorts the entries into the alphabet's sections of the current locale; empty sections are left out.
    static func groups(of entries: [PasswordTableEntry]) -> [Group] {
        let collation = UILocalizedIndexedCollation.current()
        var sections = Array(repeating: [PasswordTableEntry](), count: collation.sectionIndexTitles.count)
        for entry in entries {
            sections[collation.section(for: entry, collationStringSelector: #selector(getter: PasswordTableEntry.title))].append(entry)
        }
        return zip(collation.sectionIndexTitles, sections).compactMap { title, entries in
            guard !entries.isEmpty else {
                return nil
            }
            let sorted = collation.sortedArray(from: entries, collationStringSelector: #selector(getter: PasswordTableEntry.title))
            return Group(title: title, entries: sorted as! [PasswordTableEntry])
        }
    }

    private static func filter(_ groups: [Group], _ isIncluded: (PasswordTableEntry) -> Bool) -> [Group] {
        groups.compactMap { group in
            let entries = group.entries.filter(isIncluded)
            return entries.isEmpty ? nil : Group(title: group.title, entries: entries)
        }
    }
}

struct PasswordListView: View {
    @Bindable var model: PasswordListModel

    var body: some View {
        ScrollViewReader { proxy in
            List {
                ForEach(model.groups) { group in
                    SwiftUI.Section {
                        ForEach(group.entries, id: \.passwordEntity.objectID) { entry in
                            PasswordRow(entry: entry)
                                .onTapGesture { model.select(entry) }
                                .accessibilityAddTraits(.isButton)
                                .onLongPressGesture(minimumDuration: 0.6) { model.copyPassword(of: entry) }
                        }
                    } header: {
                        if model.showsGroupTitles {
                            Text(group.title)
                        }
                    }
                    .sectionIndexLabel(model.showsGroupTitles ? group.title : nil)
                }
            }
            .listStyle(.insetGrouped)
            .listSectionIndexVisibility(model.showsGroupTitles ? .visible : .hidden)
            .onChange(of: model.scrollToTopRequests) {
                if let first = model.groups.first?.entries.first {
                    withAnimation { proxy.scrollTo(first.passwordEntity.objectID, anchor: .top) }
                }
            }
        }
        .navigationTitle(model.title)
        .navigationBarTitleDisplayMode(model.isRoot ? .large : .inline)
        .modifier(UnsyncedFilterMenu(isOffered: model.offersUnsyncedFilter, isViewingUnsynced: $model.isViewingUnsynced))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: model.addPassword) {
                    // swiftlint:disable:next accessibility_label_for_image
                    Image(systemName: "plus.circle")
                }
                .accessibilityIdentifier("add")
            }
        }
        .searchable(text: $model.searchText, isPresented: $model.isSearchPresented, placement: .navigationBarDrawer(displayMode: .always))
        .modifier(SearchScopes(scopes: model.searchScopes, selection: $model.searchScope))
        .refreshable {
            Task { await model.sync() }
        }
        .onAppear {
            model.reload()
            model.navigation.onAppear()
        }
        .messageAlert($model.alert)
    }
}

private struct SearchScopes: ViewModifier {
    let scopes: [SearchBarScope]
    @Binding var selection: SearchBarScope

    func body(content: Content) -> some View {
        if scopes.isEmpty {
            content
        } else {
            content.searchScopes($selection, activation: .onSearchPresentation) {
                ForEach(scopes, id: \.self) { scope in
                    Text(scope.localizedName).tag(scope)
                }
            }
        }
    }
}

/// Tapping the title offers all or only the unsynced passwords.
private struct UnsyncedFilterMenu: ViewModifier {
    let isOffered: Bool
    @Binding var isViewingUnsynced: Bool

    func body(content: Content) -> some View {
        if isOffered {
            content.toolbarTitleMenu {
                Button("All Passwords") { isViewingUnsynced = false }
                Button("Unsynced Passwords") { isViewingUnsynced = true }
            }
        } else {
            content
        }
    }
}

private struct PasswordRow: View {
    let entry: PasswordTableEntry

    var body: some View {
        HStack {
            Text(entry.isSynced ? entry.title : "↻ \(entry.title)")
                .fontWeight(entry.isDir ? .medium : nil)
            Spacer()
            if entry.isDir {
                Text("\(entry.passwordEntity.children.count)")
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            } else {
                Text(entry.categoryText)
                    .font(.footnote)
                    .foregroundStyle(Color(uiColor: .lightGray))
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
