//
//  SecurePasteboard.swift
//  pass
//
//  Created by Yishi Lin on 2017/7/27.
//  Copyright © 2017 Bob Sun. All rights reserved.
//

import PassServices
import UIKit

/// Asks for background time so that the pasteboard is also cleared when the app is suspended.
final class SecurePasteboard: Pasteboard {
    private var backgroundTaskID = UIBackgroundTaskIdentifier.invalid

    func copy(textToCopy: String?, expirationTime: Double) {
        // copy to the pasteboard
        UIPasteboard.general.string = textToCopy ?? ""

        // clean the pasteboard after expirationTime
        guard expirationTime > 0 else {
            return
        }

        // exit the existing background task, if any
        endBackgroundTask()

        backgroundTaskID = UIApplication.shared.beginBackgroundTask { [weak self] in
            UIPasteboard.general.string = ""
            self?.endBackgroundTask()
        }

        let taskID = backgroundTaskID
        DispatchQueue.main.asyncAfter(deadline: .now() + expirationTime) { [weak self] in
            UIPasteboard.general.string = ""
            MainActor.assumeIsolated {
                guard let self, self.backgroundTaskID == taskID else {
                    return
                }
                self.endBackgroundTask()
            }
        }
    }

    private func endBackgroundTask() {
        guard backgroundTaskID != .invalid else {
            return
        }
        UIApplication.shared.endBackgroundTask(backgroundTaskID)
        backgroundTaskID = .invalid
    }
}
