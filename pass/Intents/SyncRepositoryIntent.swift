//
//  SyncRepositoryIntent.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import AppIntents
import PassServices
import PassStorage
import UIKit

/// Syncs the password repository from Shortcuts and Siri, in the background and without asking for anything.
struct SyncRepositoryIntent: AppIntent, CustomIntentMigratedAppIntent {
    /// Class name of the SiriKit intent this one replaces. Existing shortcuts refer to it, so it must not change.
    static let intentClassName = "SyncRepositoryIntent"

    static let title: LocalizedStringResource = "Sync Repository"
    static let description = IntentDescription("Sync the password repository.")
    static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication

    static var parameterSummary: some ParameterSummary {
        Summary("Sync repository with server")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard Globals.startupError == nil else {
            throw UnattendedSyncError.unavailable
        }
        let environment = (UIApplication.shared.delegate as! AppDelegate).environment
        try await UnattendedSync(environment: environment).run()
        return .result(dialog: "Syncing was successful.")
    }
}

extension UnattendedSyncError: @retroactive CustomLocalizedStringResourceConvertible {
    public var localizedStringResource: LocalizedStringResource {
        switch self {
        case .unavailable:
            "Syncing failed."
        case .noRepository:
            "There is no local repository."
        case .noPassphrase:
            "There is no saved passphrase to communicate with the remote repository."
        case .pullFailed:
            "Pulling changes from the remote repository failed."
        case .pushFailed:
            "Pushing changes to the remote repository failed."
        }
    }
}
