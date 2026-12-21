//
//  IntentHandler.swift
//  passShortcuts
//
//  Created by Danny Moesch on 03.03.20.
//  Copyright © 2020 Bob Sun. All rights reserved.
//

import Intents
import PassServices

class IntentHandler: INExtension {
    /// The composition root of the extension: one per process, built only after checking `Globals.startupError`.
    private static let environment = AppEnvironment.makeLive()

    override func handler(for intent: INIntent) -> Any {
        guard intent is SyncRepositoryIntent else {
            fatalError("Unhandled intent type \(intent).")
        }
        return SyncRepositoryIntentHandler { Self.environment }
    }
}
