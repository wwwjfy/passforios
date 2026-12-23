//
//  PasscodeLockPresenterTest.swift
//  passTests
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import os
import PassStorage
import UIKit
import XCTest
@testable import PassUI

@MainActor
final class PasscodeLockPresenterTest: XCTestCase {
    private struct KeyStoreError: Error {}

    /// A keychain that cannot be read until `isReadable` is set.
    private final class LockableKeyStore: KeyStore {
        let store = InMemoryAppKeychain()
        private let readable = OSAllocatedUnfairLock(initialState: false)

        var isReadable: Bool {
            get { readable.withLock(\.self) }
            set { readable.withLock { $0 = newValue } }
        }

        func add(string: String?, for key: String) { store.add(string: string, for: key) }
        func contains(key: String) -> Bool { isReadable && store.contains(key: key) }

        func exists(key: String) throws -> Bool {
            guard isReadable else {
                throw KeyStoreError()
            }
            return store.exists(key: key)
        }

        func get(for key: String) -> String? { isReadable ? store.get(for: key) : nil }
        func removeContent(for key: String) { store.removeContent(for: key) }
        func removeAllContent() { store.removeAllContent() }
        func removeAllContent(withPrefix prefix: String) { store.removeAllContent(withPrefix: prefix) }
    }

    private let test = TestEnvironment()
    private let keyStore = LockableKeyStore()
    private var scene: UIWindowScene!
    private var window: UIWindow!
    private var presenter: PasscodeLockPresenter!

    override func setUp() async throws {
        try await super.setUp()
        scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        presenter = PasscodeLockPresenter(
            mainWindow: window,
            passcodeLock: PasscodeLock(keyStore: keyStore),
            passwordStore: test.environment.passwordStore
        )
    }

    override func tearDown() async throws {
        presenter.dismiss()
        presenter = nil
        window.isHidden = true
        window = nil
        scene = nil
        try await super.tearDown()
    }

    func testTheLockOpensWithThePasscodeOnceTheKeychainIsReadable() async throws {
        keyStore.add(string: "1234", for: PasscodeLock.identifier)
        presenter.present(windowLevel: nil)
        let lock = try await shownLock()

        enter("1234", in: lock)
        XCTAssertNotNil(visibleLock)

        keyStore.isReadable = true
        NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        XCTAssertNotNil(visibleLock)
        enter("1234", in: lock)
        XCTAssertNil(visibleLock)
        XCTAssertEqual(keyStore.get(for: PasscodeLock.identifier), "1234")
    }

    func testTheLockOpensByItselfOnceTheKeychainTellsThereIsNoPasscode() async throws {
        for notification in [UIApplication.didBecomeActiveNotification, UIApplication.protectedDataDidBecomeAvailableNotification] {
            keyStore.isReadable = false
            presenter.present(windowLevel: nil)
            _ = try await shownLock()

            NotificationCenter.default.post(name: notification, object: nil)
            XCTAssertNotNil(visibleLock)

            keyStore.isReadable = true
            NotificationCenter.default.post(name: notification, object: nil)
            XCTAssertNil(visibleLock)
        }
    }

    func testTheLockFillsTheWindowSceneAndNotTheMainWindow() async throws {
        keyStore.isReadable = true
        keyStore.add(string: "1234", for: PasscodeLock.identifier)
        window.frame = CGRect(x: 0, y: 0, width: 200, height: 300)
        presenter.present(windowLevel: nil)

        let lock = try await shownLock()

        XCTAssertEqual(lock.view.window?.frame, scene.effectiveGeometry.coordinateSpace.bounds)
    }

    func testWithoutAPasscodeTypingOrForgettingItOpensTheLock() async throws {
        for open in [{ self.enter("1", in: $0) }, { $0.forgotPasscodeButtonPressedAction(UIButton()) }] as [(PasscodeLockViewController) -> Void] {
            keyStore.isReadable = false
            presenter.present(windowLevel: nil)
            let lock = try await shownLock()

            keyStore.isReadable = true
            open(lock)

            XCTAssertNil(visibleLock)
            XCTAssertNil(lock.presentedViewController)
        }
    }

    private var visibleLock: PasscodeLockViewController? {
        scene.windows.lazy.filter { !$0.isHidden }.compactMap { $0.rootViewController as? PasscodeLockViewController }.first
    }

    /// Waits until the lock has appeared, since it also checks for a passcode then.
    private func shownLock() async throws -> PasscodeLockViewController {
        try await Task.sleep(for: .milliseconds(500))
        return try XCTUnwrap(visibleLock)
    }

    private func enter(_ passcode: String, in lock: PasscodeLockViewController) {
        lock.passcodeTextField?.text = passcode
        lock.passcodeTextField?.sendActions(for: .editingChanged)
    }
}
