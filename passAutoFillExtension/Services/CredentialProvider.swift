//
//  CredentialProvider.swift
//  passAutoFillExtension
//
//  Created by Sun, Mingshen on 1/2/21.
//  Copyright © 2021 Bob Sun. All rights reserved.
//

import AuthenticationServices
import PassCore
import PassServices
import UIKit

/// Calls `completion` with the decrypted password, or `failure` when it can't (after the user dismissed the error, if shown).
typealias PasswordDecrypting = @MainActor (
    _ controller: UIViewController,
    _ passwordPath: String,
    _ allowsUserInteraction: Bool,
    _ completion: @escaping @MainActor (Password) -> Void,
    _ failure: @escaping @MainActor () -> Void
) -> Void

protocol CredentialRequestCompleting: AnyObject {
    func completeRequest(withSelectedCredential credential: ASPasswordCredential, completionHandler: ((Bool) -> Void)?)
    func cancelRequest(withError error: Error)
}

extension ASCredentialProviderExtensionContext: CredentialRequestCompleting {}

protocol CredentialIdentityStoring {
    func saveIfEnabled(_ identities: [ASPasswordCredentialIdentity])
}

struct SystemCredentialIdentityStore: CredentialIdentityStoring {
    func saveIfEnabled(_ identities: [ASPasswordCredentialIdentity]) {
        ASCredentialIdentityStore.shared.getState { state in
            guard state.isEnabled else {
                return
            }
            ASCredentialIdentityStore.shared.saveCredentialIdentities(identities)
        }
    }
}

@MainActor
class CredentialProvider {
    private let viewController: UIViewController
    private let extensionContext: CredentialRequestCompleting
    private let identityStore: CredentialIdentityStoring
    private let decrypt: PasswordDecrypting
    private let afterDecryption: @MainActor (Password) -> Void

    var identifier: ASCredentialServiceIdentifier?

    init(
        viewController: UIViewController,
        extensionContext: CredentialRequestCompleting,
        identityStore: CredentialIdentityStoring = SystemCredentialIdentityStore(),
        decrypt: @escaping PasswordDecrypting,
        afterDecryption: @escaping @MainActor (Password) -> Void
    ) {
        self.viewController = viewController
        self.extensionContext = extensionContext
        self.identityStore = identityStore
        self.decrypt = decrypt
        self.afterDecryption = afterDecryption
    }

    /// Without user interaction, any failure asks the system to retry with UI, where the user sees the prompt or error.
    func credentials(for identity: ASPasswordCredentialIdentity, allowsUserInteraction: Bool) {
        guard let recordIdentifier = identity.recordIdentifier else {
            extensionContext.cancelRequest(withError: ASExtensionError(.credentialIdentityNotFound))
            return
        }

        decrypt(viewController, recordIdentifier, allowsUserInteraction) { password in
            self.extensionContext.completeRequest(withSelectedCredential: .from(password), completionHandler: nil)
            self.afterDecryption(password)
        } _: {
            self.extensionContext.cancelRequest(withError: ASExtensionError(allowsUserInteraction ? .failed : .userInteractionRequired))
        }
    }

    /// A failure leaves the request open: the user is still on the list and can pick another password or cancel.
    func persistAndProvideCredentials(with passwordPath: String) {
        decrypt(viewController, passwordPath, true) { password in
            if let identifier = self.identifier {
                let credentialIdentity = ASPasswordCredentialIdentity(
                    serviceIdentifier: identifier,
                    user: password.getUsernameForCompletion(),
                    recordIdentifier: passwordPath
                )
                self.identityStore.saveIfEnabled([credentialIdentity])
            }
            self.extensionContext.completeRequest(withSelectedCredential: .from(password), completionHandler: nil)
            self.afterDecryption(password)
        } _: {}
    }
}

extension ASPasswordCredential {
    static func from(_ password: Password) -> ASPasswordCredential {
        ASPasswordCredential(user: password.getUsernameForCompletion(), password: password.password)
    }
}
