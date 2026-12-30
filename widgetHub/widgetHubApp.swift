//
//  widgetHubApp.swift
//  widgetHub
//
//  Created by Mark  on 31/12/2026.
//

import SwiftUI
import AppIntents
import os
import ShelfKit

/// Pulls the shared intents and entities from ShelfKit into the app's App Intents metadata,
/// so the system can perform `RunShortcutIntent` and `ShortcutQuery` in this process.
struct WidgetHubPackage: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] { [ShelfKitPackage.self] }
}

enum AppSettings {
    static let showMenuBarIconKey = "showMenuBarIcon"
}

/// widgetHub never shows a Dock icon (`LSUIElement`). The menu bar icon is optional: with it
/// hidden the app runs with no UI at all, and opening it from Spotlight or Finder brings up the
/// window.
@main
struct widgetHubApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage(AppSettings.showMenuBarIconKey) private var showMenuBarIcon = true

    var body: some Scene {
        MenuBarExtra("widgetHub", systemImage: "square.grid.2x2", isInserted: $showMenuBarIcon) {
            Button("Open widgetHub…") {
                appDelegate.showMainWindow()
            }
            Divider()
            Button("Quit widgetHub") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let library = ShortcutLibrary()
    private var window: NSWindow?
    private let logger = Logger(subsystem: "com.marksstuff.widgetHub", category: "launch")

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The system launches widgetHub in the background to run a shortcut from the widget or
        // to look shortcuts up for it; those launches must stay invisible. Someone opening the app
        // from Spotlight, Finder or the Dock sends a plain "open application" Apple Event instead.
        let event = NSAppleEventManager.shared().currentAppleEvent
        let isOpenApplicationEvent = event?.eventClass == kCoreEventClass && event?.eventID == kAEOpenApplication
        let launchKind = event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue
        let isLoginOrServiceLaunch = launchKind == keyAELaunchedAsLogInItem || launchKind == keyAELaunchedAsServiceItem
        let isDefaultLaunch = notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool ?? false

        logger.info("Launch: openApplication=\(isOpenApplicationEvent), loginOrService=\(isLoginOrServiceLaunch), default=\(isDefaultLaunch)")

        guard isOpenApplicationEvent, !isLoginOrServiceLaunch, isDefaultLaunch else { return }

        // Belt and braces: if an intent arrives right after launch, this was a background launch.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            if ShelfActivity.hasHandledIntent {
                logger.info("Launch: intent arrived, keeping the window closed")
            } else {
                showMainWindow()
            }
        }
    }

    /// Opening the app again from Spotlight or Finder while it's already running in the background.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return false
    }

    /// Closing the window leaves the app running in the background so the widget keeps working.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func showMainWindow() {
        if window == nil {
            let hosting = NSHostingController(rootView: ContentView().environment(library))
            hosting.sizingOptions = [.minSize]

            let window = NSWindow(contentViewController: hosting)
            window.title = "widgetHub"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.toolbarStyle = .unified
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 540, height: 680))
            window.center()
            window.setFrameAutosaveName("MainWindow")
            self.window = window
        }

        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
