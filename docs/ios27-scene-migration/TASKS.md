# iOS 27 Scene Migration — Task Breakdown

Spec: [SPEC.md](SPEC.md) · Branch: `iOS27` · One commit per task.

**Rules for every task**
- Build must pass: `xcodebuild build -project pass.xcodeproj -scheme pass -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO`
- Touch only the listed files. Match surrounding style (SwiftFormat/SwiftLint run in build).
- New `.swift` files must be registered in `pass.xcodeproj/project.pbxproj` (PBXFileReference, PBXBuildFile, group child, target Sources phase).

## Progress

| # | Task | Phase | Runtime change? | Status |
|---|---|---|---|---|
| T0 | Commit local changes, create `iOS27` | 0 | no | ✅ done (`990cee4`) |
| T1 | Scene-aware `PasscodeLockPresenter` | 1 prep | no | ✅ done |
| T2 | Extract privacy cover → `UIWindow+PrivacyCover` | 1 prep | no | ✅ done |
| T3 | Extract Search shortcut → `SearchShortcut` | 1 prep | no | ✅ done |
| T4 | Add dormant `SceneDelegate` | 1 prep | no (not wired) | ✅ done |
| T5 | **Switch** to scene life cycle | 2 | **yes** | ✅ done |
| T6 | Cleanup deprecated APIs | 3 | no | ✅ done |
| T7 | Verify (sim + tests + manual checklist) | 4 | — | 🟡 automated ✅, manual pending |

```
 T1 ─┐
 T2 ─┼─► T4 ─► T5 ─► T6 ─► T7
 T3 ─┘
```
T1–T3 are independent but run sequentially (shared `project.pbxproj`).

---

## T1 — Scene-aware `PasscodeLockPresenter`

**Why:** under scenes a `UIWindow(frame:)` without a scene is invisible → lock screen would disappear.

**Files:** `passKit/Controllers/PasscodeLockPresenter.swift`

**Change**
```swift
// before
passcodeLockWindow = UIWindow(frame: mainWindow!.frame)

// after
if let windowScene = mainWindow?.windowScene {
    passcodeLockWindow = UIWindow(windowScene: windowScene)
} else {
    passcodeLockWindow = UIWindow(frame: mainWindow!.frame)
}
```
Today `windowScene` is `nil` → fallback path → identical behaviour.

**Review:** ~6 lines, one file.

---

## T2 — Extract privacy cover into `UIWindow+PrivacyCover`

**Why:** the blur/icon code must be callable from both `AppDelegate` (now) and `SceneDelegate` (T4).

**Files:** new `pass/Helpers/UIWindow+PrivacyCover.swift`, `pass/AppDelegate.swift`, `project.pbxproj`

```
 AppDelegate.applicationWillResignActive          UIWindow+PrivacyCover
 ┌────────────────────────────────┐               ┌──────────────────────────┐
 │ 20 lines blur + icon setup     │  ── move ──►  │ func showPrivacyCover()  │
 │ PersistenceController.save()   │               │ func hidePrivacyCover()  │
 └────────────────────────────────┘               │ (owns ViewTag enum)      │
 AppDelegate.applicationDidBecomeActive           └──────────────────────────┘
 ┌────────────────────────────────┐
 │ 2× viewWithTag.remove…         │  ── move ──►
 └────────────────────────────────┘
```
AppDelegate becomes:
```swift
func applicationWillResignActive(_: UIApplication) {
    window?.showPrivacyCover()
    PersistenceController.shared.save()
}
func applicationDidBecomeActive(_: UIApplication) {
    window?.hidePrivacyCover()
}
```
`ViewTag` moves from `AppDelegate` into the extension file (private).

**Review:** pure move; diff = −25 in AppDelegate, +~35 new file.

---

## T3 — Extract Search shortcut into `SearchShortcut`

**Files:** new `pass/Helpers/SearchShortcut.swift`, `pass/AppDelegate.swift`, `project.pbxproj`

```swift
enum SearchShortcut {
    static func matches(_ item: UIApplicationShortcutItem) -> Bool   // type == bundleId + ".search"
    static func postSearchNotification(afterDelay: TimeInterval = 0.4) // replaces perform(#selector…)
    static func handle(in window: UIWindow?)                           // select tab 0, pop to root, post
}
```
```
 AppDelegate                                   SearchShortcut
 didFinishLaunching: if shortcut == search ─►  matches() + postSearchNotification()
 performActionFor:   tab/nav juggling      ─►  handle(in: window)
 @objc postSearchNotification()            ─►  (deleted)
```
Delay implemented with `DispatchQueue.main.asyncAfter` (same 0.4 s).

**Review:** pure move, small new file.

---

## T4 — Add dormant `SceneDelegate`

**Files:** new `pass/SceneDelegate.swift`, `project.pbxproj` (not `Info.plist` → UIKit never instantiates it yet).

```swift
class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    lazy var passcodeLockPresenter = PasscodeLockPresenter(mainWindow: window)

    func scene(_ scene: UIScene, willConnectTo _: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        presentPasscodeLock()
        if let item = connectionOptions.shortcutItem, SearchShortcut.matches(item) {
            SearchShortcut.postSearchNotification()
        }
    }
    func windowScene(_: UIWindowScene, performActionFor item: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        guard SearchShortcut.matches(item) else { return completionHandler(false) }
        SearchShortcut.handle(in: window); completionHandler(true)
    }
    func sceneWillResignActive(_: UIScene)    { window?.showPrivacyCover(); PersistenceController.shared.save() }
    func sceneWillEnterForeground(_: UIScene) { presentPasscodeLock() }
    func sceneDidBecomeActive(_: UIScene)     { window?.hidePrivacyCover() }

    private func presentPasscodeLock() {
        passcodeLockPresenter.present(windowLevel: window?.windowScene?.windows.last?.windowLevel.rawValue)
    }
}
```

**Review:** one new file composed entirely of T1–T3 helpers; dead code until T5.

---

## T5 — Switch to scene life cycle  ⚡

**Files:** `pass/Info.plist`, `pass/AppDelegate.swift`

**Info.plist**
```xml
<key>UISceneConfigurations</key>
<dict>
    <key>UIWindowSceneSessionRoleApplication</key>
    <array>
        <dict>
            <key>UISceneConfigurationName</key>
            <string>Default Configuration</string>
            <key>UISceneDelegateClassName</key>
            <string>$(PRODUCT_MODULE_NAME).SceneDelegate</string>
            <key>UISceneStoryboardFile</key>
            <string>Main</string>
        </dict>
    </array>
</dict>
```
(`UIMainStoryboardFile` is removed — scene config owns the storyboard now.)

**AppDelegate — delete** `window`, `passcodeLockPresenter`, passcode + shortcut code in
`didFinishLaunching`, `performActionFor`, `applicationWillResignActive`,
`applicationDidEnterBackground`, `applicationWillEnterForeground`, `applicationDidBecomeActive`.

```
 AppDelegate after T5
 ┌──────────────────────────────────────────┐
 │ didFinishLaunching → HUD, notif delegate │
 │ supportedInterfaceOrientationsFor        │
 │ applicationWillTerminate → save          │
 └──────────────────────────────────────────┘
```

**Review:** plist + deletions only. **First commit where app launches on iOS 27.**

---

## T6 — Cleanup deprecated APIs

**Files:** `pass/AppDelegate.swift`

- `@UIApplicationMain` → `@main`
- `supportedInterfaceOrientationsFor`: `UIScreen.main.bounds` → `window?.windowScene?.screen.bounds ?? window?.frame`
- Remove unused imports if any (e.g. `SwiftyUserDefaults`, `CoreData`) — only if build stays green.

**Review:** few lines.

---

## T7 — Verify

1. Build (see rules).
2. `xcodebuild test -scheme pass -destination 'platform=iOS Simulator,name=<iPhone 27-sim>'` — unit tests pass.
3. Launch on iOS 27 simulator: no scene runtime error in log.
4. Manual checklist (user):
   - [ ] Passcode lock on cold launch
   - [ ] Passcode lock after background → foreground
   - [ ] App switcher shows blur + icon; disappears on return
   - [ ] Search shortcut — cold launch
   - [ ] Search shortcut — warm launch (from another tab / pushed screen)
   - [ ] Rotation while lock visible (orientation hack)
   - [ ] YubiKey NFC / notifications unaffected

## Execution

After approval, each task is dispatched to a **Sonnet** subagent sequentially (T1 → T6).
Main session reviews diff + re-runs build after each, then commits. Status column above is
updated as tasks land.
