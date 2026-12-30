//
//  ShortcutIcons.swift
//  ShelfKit
//
//  Created by Mark  on 31/12/2026.
//
//  The `shortcuts` command-line tool doesn't expose icons, but Shortcuts' scripting dictionary does:
//  every shortcut has an `icon` property (its real coloured glyph tile, 256 px). The app reads all of
//  them in one Apple Event to the background "Shortcuts Events" process — the Shortcuts app itself
//  never opens — and caches small PNGs in the shared App Group container, where the sandboxed
//  widget extension can read them.
//

import Foundation
import ImageIO
import UniformTypeIdentifiers
import WidgetKit

public enum ShortcutIcons {
    /// Side length of the cached PNGs. Widget tiles are at most ~56 pt, so this covers Retina.
    private static let pixelSize = 128

    private static let accessGrantedKey = "iconAccessGranted"

    // MARK: Reading (app and widget)

    /// The cached icon for a shortcut, if there is one.
    public static func pngData(for id: String) -> Data? {
        guard let url = fileURL(for: id) else { return nil }
        return try? Data(contentsOf: url)
    }

    private static var directory: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: ShelfConstants.appGroupID)?
            .appending(path: "Library/Caches/ShortcutIcons", directoryHint: .isDirectory)
    }

    private static func fileURL(for id: String) -> URL? {
        directory?.appending(path: "\(id).png", directoryHint: .notDirectory)
    }

    // MARK: Access

    /// Whether the person has allowed widgetHub to read from Shortcuts. Background refreshes only
    /// run once this is true, so the Automation prompt only ever appears while the window is open.
    public static var isAccessGranted: Bool {
        UserDefaults.standard.bool(forKey: accessGrantedKey)
    }

    public enum RefreshError: LocalizedError {
        case accessDenied
        case scriptFailed(String)

        public var errorDescription: String? {
            switch self {
            case .accessDenied:
                "widgetHub isn't allowed to read from Shortcuts. Turn it on in System Settings › Privacy & Security › Automation."
            case let .scriptFailed(message):
                message
            }
        }
    }

    // MARK: Refreshing (app only)

    /// Fetches every shortcut's icon and updates the cache. May show the Automation prompt the
    /// first time. Reloads the widget if any icon changed.
    @MainActor
    public static func refresh() throws {
        let icons: [String: Data]
        do {
            icons = try fetchIcons()
            UserDefaults.standard.set(true, forKey: accessGrantedKey)
        } catch RefreshError.accessDenied {
            UserDefaults.standard.set(false, forKey: accessGrantedKey)
            throw RefreshError.accessDenied
        }

        if store(icons) {
            WidgetCenter.shared.reloadTimelines(ofKind: ShelfConstants.widgetKind)
        }
    }

    /// Refreshes without ever prompting. With `onlyIfMissing`, skips the work unless one of those
    /// shortcuts has no cached icon yet.
    @MainActor
    static func refreshInBackground(onlyIfMissing ids: [String]?) {
        guard isAccessGranted else { return }
        if let ids, ids.allSatisfy({ fileURL(for: $0).map { FileManager.default.fileExists(atPath: $0.path) } ?? true }) {
            return
        }
        try? refresh()
    }

    /// Asks Shortcuts Events for `{id, icon}` of every shortcut, as PNG data keyed by identifier.
    @MainActor
    private static func fetchIcons() throws -> [String: Data] {
        let source = """
        tell application id "com.apple.shortcuts.events"
            return {id, icon} of every shortcut
        end tell
        """
        guard let script = NSAppleScript(source: source) else {
            throw RefreshError.scriptFailed("Couldn't create the Shortcuts script.")
        }

        var errorInfo: NSDictionary?
        let result = script.executeAndReturnError(&errorInfo)
        if let errorInfo {
            let code = errorInfo[NSAppleScript.errorNumber] as? Int
            // -1743: the person declined (or hasn't granted) Automation access.
            if code == -1743 { throw RefreshError.accessDenied }
            let message = errorInfo[NSAppleScript.errorMessage] as? String ?? "Couldn't read your shortcuts' icons."
            throw RefreshError.scriptFailed(message)
        }

        // The result is a list of two lists: identifiers and TIFF images, in the same order.
        guard result.numberOfItems == 2,
              let ids = result.atIndex(1), let images = result.atIndex(2),
              ids.numberOfItems == images.numberOfItems else { return [:] }

        var icons: [String: Data] = [:]
        // Apple Event lists are 1-based.
        for index in stride(from: 1, through: ids.numberOfItems, by: 1) {
            guard let id = ids.atIndex(index)?.stringValue,
                  let tiff = images.atIndex(index)?.data,
                  let png = downscaledPNG(from: tiff) else { continue }
            icons[id] = png
        }
        return icons
    }

    /// Writes changed icons and removes icons for deleted shortcuts. Returns whether anything changed.
    private static func store(_ icons: [String: Data]) -> Bool {
        // An empty result is far more likely to be a parsing problem than an empty library;
        // don't wipe the cache over it.
        guard let directory, !icons.isEmpty else { return false }
        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        var changed = false
        for (id, png) in icons {
            guard let url = fileURL(for: id) else { continue }
            if (try? Data(contentsOf: url)) != png {
                try? png.write(to: url, options: .atomic)
                changed = true
            }
        }

        let existing = (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for url in existing where icons[url.deletingPathExtension().lastPathComponent] == nil {
            try? fileManager.removeItem(at: url)
            changed = true
        }
        return changed
    }

    private static func downscaledPNG(from data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: pixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
