//
//  AppIntent.swift
//  ShortcutShelf
//
//  Created by Mark  on 31/12/2026.
//

import WidgetKit
import AppIntents
import ShelfKit

/// Pulls the shared intents and entities from ShelfKit into this extension's App Intents metadata.
struct ShortcutShelfPackage: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] { [ShelfKitPackage.self] }
}

/// Configuration for the Shortcut Shelf widget: the shortcuts people pick in "Edit Widget".
struct ConfigurationAppIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Shortcut Shelf" }
    static var description: IntentDescription { "Run your shortcuts from compact tiles." }

    /// How many tiles each widget size holds. Must match `ShelfLayout`.
    @Parameter(
        title: "Shortcuts",
        size: [
            .systemSmall: 4,
            .systemMedium: 4,
            .systemLarge: 12,
            .systemExtraLarge: 24
        ]
    )
    var shortcuts: [ShortcutEntity]?
}
