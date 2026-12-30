//
//  ShortcutLibrary.swift
//  widgetHub
//
//  Created by Mark  on 31/12/2026.
//

import AppKit
import Observation
import ShelfKit

/// The app window's view of the person's Shortcuts library: names, cached icons and icon access.
@Observable
final class ShortcutLibrary {
    enum Phase: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    enum IconAccess: Equatable {
        /// The person hasn't been asked yet (or the app hasn't checked this session).
        case notRequested
        case granted
        case denied
        case failed(String)
    }

    private(set) var shortcuts: [ShortcutEntity] = []
    private(set) var icons: [String: NSImage] = [:]
    private(set) var phase: Phase = .loading
    private(set) var iconAccess: IconAccess = ShortcutIcons.isAccessGranted ? .granted : .notRequested
    /// The shortcut that was just started from the window, for brief feedback on its tile.
    private(set) var recentlyRunID: String?
    private(set) var isRefreshing = false

    /// Reloads the list and, if allowed (or `requestIconAccess`), the icons. Asking for access
    /// shows the system Automation prompt the first time.
    func reload(requestIconAccess: Bool = false) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        do {
            shortcuts = try await ShortcutsCLI.list()
            phase = .loaded
        } catch {
            phase = .failed(error.localizedDescription)
        }

        if requestIconAccess || ShortcutIcons.isAccessGranted {
            do {
                try ShortcutIcons.refresh()
                iconAccess = .granted
            } catch ShortcutIcons.RefreshError.accessDenied {
                iconAccess = .denied
            } catch {
                iconAccess = .failed(error.localizedDescription)
            }
        }
        loadCachedIcons()
    }

    func run(_ shortcut: ShortcutEntity) {
        do {
            try ShortcutsCLI.run(id: shortcut.id)
        } catch {
            return
        }
        recentlyRunID = shortcut.id
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if recentlyRunID == shortcut.id { recentlyRunID = nil }
        }
    }

    private func loadCachedIcons() {
        var loaded: [String: NSImage] = [:]
        for shortcut in shortcuts {
            if let data = ShortcutIcons.pngData(for: shortcut.id), let image = NSImage(data: data) {
                loaded[shortcut.id] = image
            }
        }
        icons = loaded
    }
}
