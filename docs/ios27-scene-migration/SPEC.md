# iOS 27 — UIScene Life Cycle Migration

Branch: `iOS27` · Status: **Draft — awaiting review**

## 1. Problem

Built with the iOS 27 SDK, Pass crashes at launch:

```
Application failed to launch: UIScene life cycle is required for apps built with this SDK.
```

The check is keyed on the **linked SDK**, not the deployment target. Pass still uses the
pre-iOS 13 app life cycle: `AppDelegate` owns the window and handles foreground/background,
and `Info.plist` declares a scene manifest with an empty `UISceneConfigurations`.

## 2. Goal / Non-goals

**Goal:** Pass launches and behaves identically on iOS 27 when built with Xcode 27.

**Non-goals**
- Multi-window / iPad multiple scenes (`UIApplicationSupportsMultipleScenes` stays `false`).
- SwiftUI life cycle.
- Extensions (`passExtension`, `passAutoFillExtension`, `passShortcuts`) — they are not
  `UIApplication`s and are unaffected.
- Lowering the deployment target (stays as committed: 27.0).

## 3. Current vs target architecture

### Before (app life cycle)

```
 UIApplication
      │
      ▼
 ┌──────────────────────────── AppDelegate ─────────────────────────────┐
 │ window: UIWindow?            ◄── Main.storyboard (UIMainStoryboardFile)│
 │ passcodeLockPresenter                                                 │
 │ didFinishLaunching      → HUD setup, passcode, cold shortcut, notif   │
 │ performActionFor        → warm Search shortcut                        │
 │ willResignActive        → blur + icon cover, CoreData save            │
 │ willEnterForeground     → passcode lock                               │
 │ didBecomeActive         → remove cover                                │
 │ willTerminate           → CoreData save                               │
 │ supportedOrientations   → passcode window frame fix                   │
 └───────────────────────────────────────────────────────────────────────┘
```

### After (scene life cycle)

```
 UIApplication                                   UIWindowScene (one)
      │                                                │
      ▼                                                ▼
 ┌──── AppDelegate (process) ────┐      ┌──────── SceneDelegate (UI) ─────────────┐
 │ didFinishLaunching            │      │ window  ◄── Main.storyboard (scene cfg) │
 │   → HUD setup, notif delegate │      │ passcodeLockPresenter                   │
 │ willTerminate → CoreData save │      │ willConnectTo  → passcode, cold shortcut│
 │ supportedOrientations         │      │ performActionFor → warm shortcut        │
 └───────────────────────────────┘      │ sceneWillResignActive → cover + save    │
                                        │ sceneWillEnterForeground → passcode     │
          shared helpers                │ sceneDidBecomeActive → remove cover     │
 ┌───────────────────────────────┐      └─────────────────────────────────────────┘
 │ UIWindow+PrivacyCover         │◄──────────────── uses ──────────┘
 │ SearchShortcut                │
 │ PasscodeLockPresenter (scene- │
 │   aware window creation)      │
 └───────────────────────────────┘
```

### Callback mapping

| Old (`AppDelegate`) | New | Notes |
|---|---|---|
| `window` | `SceneDelegate.window` | Set by UIKit from the scene's storyboard before `willConnectTo`. |
| `didFinishLaunching` – passcode | `scene(_:willConnectTo:options:)` | |
| `didFinishLaunching` – `launchOptions[.shortcutItem]` | `connectionOptions.shortcutItem` | Under scenes `launchOptions` has no shortcut. |
| `application(_:performActionFor:)` | `windowScene(_:performActionFor:)` | |
| `applicationWillResignActive` | `sceneWillResignActive` | |
| `applicationWillEnterForeground` | `sceneWillEnterForeground` | |
| `applicationDidBecomeActive` | `sceneDidBecomeActive` | |
| `applicationDidEnterBackground` (empty) | — | Dropped. |
| `applicationWillTerminate` | stays in `AppDelegate` | |
| `supportedInterfaceOrientationsFor` | stays in `AppDelegate` | `UIScreen.main` → `window.windowScene?.screen`. |

## 4. Key risk: passcode lock window

`PasscodeLockPresenter` builds its overlay with `UIWindow(frame:)`. Under scenes, a window
with no `windowScene` is **never displayed** — the lock screen would silently vanish, a
security regression. It must use `UIWindow(windowScene:)`.

```
 before:  UIWindow(frame: main.frame)        → orphan window, invisible under scenes ✗
 after:   UIWindow(windowScene: main.windowScene) (fallback: frame) → visible ✓
```

## 5. Strategy — incremental, always compilable

Every task builds and leaves the app working. Logic is first **extracted** into helpers
while still on the old life cycle, then a dormant `SceneDelegate` is added, then a single
small **switch** commit flips `Info.plist` and deletes the old callbacks.

```
 Phase 1: prepare (old life cycle, behaviour unchanged)
   T1 presenter scene-aware ─┐
   T2 PrivacyCover helper ───┼──► T4 dormant SceneDelegate ──► Phase 2: T5 SWITCH ──► Phase 3: T6 cleanup ──► T7 verify
   T3 SearchShortcut helper ─┘
```

Only T5 changes runtime behaviour (and makes the app launch on iOS 27).

## 6. Acceptance criteria

1. `xcodebuild build -scheme pass -destination 'generic/platform=iOS Simulator'` succeeds after every task, no new warnings in touched files.
2. App launches on the iOS 27 simulator without the scene runtime error.
3. With a passcode set: lock shown at cold launch and when returning from background.
4. App switcher shows blur + Pass icon; cover removed when active again.
5. Home-screen "Search" shortcut works from both cold and warm launch.
6. Notifications delegate, CoreData save on resign/terminate unchanged.
7. Existing unit tests (`passTests`, `passKitTests`) pass.

Tasks: see [TASKS.md](TASKS.md).
