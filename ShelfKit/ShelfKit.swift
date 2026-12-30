//
//  ShelfKit.swift
//  ShelfKit
//
//  Created by Mark  on 31/12/2026.
//
//  Shared App Intents code for the widgetHub app and the Shortcut Shelf widget.
//
//  How a click on a widget tile runs a shortcut without anything appearing on screen:
//  1. The widget tile is a `Button(intent: RunShortcutIntent(...))`.
//  2. `RunShortcutIntent.allowedExecutionTargets` is `.main`, so the system performs it in the
//     widgetHub app process (launching the app in the background if needed), not in the sandboxed
//     widget extension.
//  3. The app is unsandboxed (Developer ID distribution) and runs `/usr/bin/shortcuts run <id>`,
//     which executes the shortcut headlessly — the Shortcuts app never comes to the front.
//

import AppIntents
import Foundation
import Synchronization

/// Marks this framework as a source of App Intents metadata. The app and the widget extension
/// both list it in their own `AppIntentsPackage.includedPackages`.
public struct ShelfKitPackage: AppIntentsPackage {}

/// Identifiers shared by the app and the widget extension.
public enum ShelfConstants {
    /// The widget's `kind`, used to reload its timelines from the app.
    public static let widgetKind = "ShortcutShelf"
    /// Must match `$(TeamIdentifierPrefix)com.marksstuff.widgetHub` in both entitlements files.
    public static let appGroupID = "FKAWU8PYZU.com.marksstuff.widgetHub"
}

/// Records whether the system has asked this process to do widget work (run a shortcut or look up
/// shortcuts). The app uses it to tell a background launch from someone opening the app.
public enum ShelfActivity {
    private static let didHandleIntent = Atomic<Bool>(false)

    public static var hasHandledIntent: Bool { didHandleIntent.load(ordering: .relaxed) }

    static func markIntentActivity() {
        didHandleIntent.store(true, ordering: .relaxed)
    }
}

// MARK: - Entity

/// A shortcut from the person's Shortcuts library.
public struct ShortcutEntity: AppEntity {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Shortcut"
    public static let defaultQuery = ShortcutQuery()

    /// The shortcut's identifier (a UUID string) as reported by `shortcuts list --show-identifiers`.
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    /// Shows the shortcut's real icon in the widget's configuration picker once it's cached.
    public var displayRepresentation: DisplayRepresentation {
        if let data = ShortcutIcons.pngData(for: id) {
            DisplayRepresentation(title: "\(name)", image: .init(data: data))
        } else {
            DisplayRepresentation(title: "\(name)")
        }
    }
}

/// Looks up shortcuts for the widget's configuration picker and timeline.
///
/// Runs in the main app, because the sandboxed widget extension can't read the Shortcuts library.
public struct ShortcutQuery: EntityStringQuery {
    public static var allowedExecutionTargets: IntentExecutionTargets { .main }

    public init() {}

    /// Called whenever the widget reloads. Only fetches icons that aren't cached yet, so this
    /// can't loop: the reload it triggers finds everything cached.
    public func entities(for identifiers: [ShortcutEntity.ID]) async throws -> [ShortcutEntity] {
        ShelfActivity.markIntentActivity()
        let all = try await ShortcutsCLI.list()
        let matches = identifiers.compactMap { id in all.first { $0.id == id } }
        await ShortcutIcons.refreshInBackground(onlyIfMissing: matches.map(\.id))
        return matches
    }

    public func entities(matching string: String) async throws -> [ShortcutEntity] {
        ShelfActivity.markIntentActivity()
        return try await ShortcutsCLI.list().filter { $0.name.localizedStandardContains(string) }
    }

    /// Called when someone opens "Edit Widget" — a good moment to pick up changed icons.
    public func suggestedEntities() async throws -> [ShortcutEntity] {
        ShelfActivity.markIntentActivity()
        let all = try await ShortcutsCLI.list()
        await ShortcutIcons.refreshInBackground(onlyIfMissing: nil)
        return all
    }
}

// MARK: - Intent

/// Runs a shortcut in the background. Used by the widget's tiles.
public struct RunShortcutIntent: AppIntent {
    public static let title: LocalizedStringResource = "Run Shortcut"
    public static let description = IntentDescription("Runs a shortcut in the background.")

    /// Only the main app can launch `/usr/bin/shortcuts`; the widget extension is sandboxed.
    public static var allowedExecutionTargets: IntentExecutionTargets { .main }
    /// Never bring the app to the foreground.
    public static let supportedModes: IntentModes = .background
    /// This intent exists for the widget; keep it out of the Shortcuts app's action list.
    public static let isDiscoverable = false

    @Parameter(title: "Shortcut")
    public var shortcut: ShortcutEntity

    public init() {}

    public init(shortcut: ShortcutEntity) {
        self.shortcut = shortcut
    }

    public func perform() async throws -> some IntentResult {
        ShelfActivity.markIntentActivity()
        try ShortcutsCLI.run(id: shortcut.id)
        return .result()
    }
}
