//
//  ShortcutShelf.swift
//  ShortcutShelf
//
//  Created by Mark  on 31/12/2026.
//

import WidgetKit
import SwiftUI
import AppIntents
import ShelfKit

// MARK: - Timeline

struct Provider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ShelfEntry {
        ShelfEntry(date: Date(), tiles: [], isPlaceholder: true)
    }

    func snapshot(for configuration: ConfigurationAppIntent, in context: Context) async -> ShelfEntry {
        entry(for: configuration)
    }

    func timeline(for configuration: ConfigurationAppIntent, in context: Context) async -> Timeline<ShelfEntry> {
        // Content only changes when the widget is reconfigured or the app reloads it after
        // caching new icons, both of which reload the timeline automatically.
        Timeline(entries: [entry(for: configuration)], policy: .never)
    }

    private func entry(for configuration: ConfigurationAppIntent) -> ShelfEntry {
        let tiles = (configuration.shortcuts ?? []).map { shortcut in
            ShelfTile(
                shortcut: shortcut,
                icon: ShortcutIcons.pngData(for: shortcut.id).flatMap(NSImage.init(data:))
            )
        }
        return ShelfEntry(date: Date(), tiles: tiles, isPlaceholder: false)
    }
}

struct ShelfEntry: TimelineEntry {
    let date: Date
    let tiles: [ShelfTile]
    let isPlaceholder: Bool
}

struct ShelfTile: Identifiable {
    let shortcut: ShortcutEntity
    let icon: NSImage?
    var id: String { shortcut.id }
}

// MARK: - Layout

/// Rows, columns and tile metrics for each widget size. Capacities match `ConfigurationAppIntent`.
struct ShelfLayout {
    let columns: Int
    let rows: Int
    let iconSize: CGFloat
    let showsNames: Bool

    init(family: WidgetFamily) {
        switch family {
        case .systemSmall:      (columns, rows, iconSize, showsNames) = (2, 2, 48, false)
        case .systemMedium:     (columns, rows, iconSize, showsNames) = (4, 1, 56, true)
        case .systemLarge:      (columns, rows, iconSize, showsNames) = (4, 3, 56, true)
        case .systemExtraLarge: (columns, rows, iconSize, showsNames) = (8, 3, 56, true)
        default:                (columns, rows, iconSize, showsNames) = (4, 1, 56, true)
        }
    }

    var capacity: Int { columns * rows }
}

// MARK: - Views

struct ShortcutShelfEntryView: View {
    var entry: Provider.Entry

    @Environment(\.widgetFamily) private var family

    var body: some View {
        let layout = ShelfLayout(family: family)

        if entry.isPlaceholder {
            ShelfGrid(layout: layout, count: layout.capacity) { _ in
                PlaceholderTile(layout: layout)
            }
        } else if entry.tiles.isEmpty {
            EmptyShelfView()
        } else {
            let tiles = Array(entry.tiles.prefix(layout.capacity))
            ShelfGrid(layout: layout, count: tiles.count) { index in
                ShortcutTileView(tile: tiles[index], layout: layout)
            }
        }
    }
}

/// Lays tiles out in rows of equal-width cells. The whole block is centred in the widget, and a
/// short last row is centred too, so two shortcuts in a medium widget sit in the middle.
struct ShelfGrid<Tile: View>: View {
    let layout: ShelfLayout
    let count: Int
    @ViewBuilder let tile: (Int) -> Tile

    var body: some View {
        GeometryReader { proxy in
            let cellWidth = proxy.size.width / CGFloat(layout.columns)
            let rowIndices = Array(stride(from: 0, to: count, by: layout.columns))

            VStack(spacing: layout.showsNames ? 12 : 14) {
                ForEach(rowIndices, id: \.self) { start in
                    HStack(spacing: 0) {
                        ForEach(start..<min(start + layout.columns, count), id: \.self) { index in
                            tile(index)
                                .frame(width: cellWidth)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// One tile: the shortcut's own Shortcuts icon with its name underneath, like the Batteries widget.
struct ShortcutTileView: View {
    let tile: ShelfTile
    let layout: ShelfLayout

    var body: some View {
        // Performed in the widgetHub app process, which runs the shortcut headlessly (see ShelfKit).
        Button(intent: RunShortcutIntent(shortcut: tile.shortcut)) {
            VStack(spacing: 5) {
                ShortcutIconView(icon: tile.icon, name: tile.shortcut.name, size: layout.iconSize)

                if layout.showsNames {
                    Text(tile.shortcut.name)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 4)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tile.shortcut.name)
        .accessibilityLabel(Text("Run \(tile.shortcut.name)"))
    }
}

/// The cached Shortcuts icon, or a neutral tile with the first letter until it's available.
struct ShortcutIconView: View {
    let icon: NSImage?
    let name: String
    let size: CGFloat

    var body: some View {
        Group {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .widgetAccentedRenderingMode(.fullColor)
            } else {
                RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                    .fill(.gray.gradient)
                    .overlay {
                        Text(name.prefix(1).uppercased())
                            .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                    }
            }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
    }
}

struct PlaceholderTile: View {
    let layout: ShelfLayout

    var body: some View {
        VStack(spacing: 5) {
            RoundedRectangle(cornerRadius: layout.iconSize * 0.225, style: .continuous)
                .fill(.quaternary)
                .frame(width: layout.iconSize, height: layout.iconSize)
            if layout.showsNames {
                Capsule()
                    .fill(.quaternary)
                    .frame(width: layout.iconSize * 0.8, height: 8)
            }
        }
    }
}

struct EmptyShelfView: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "square.grid.2x2")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text("Right-click › Edit Widget\nto choose shortcuts")
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Widget

struct ShortcutShelf: Widget {
    let kind: String = ShelfConstants.widgetKind

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: ConfigurationAppIntent.self, provider: Provider()) { entry in
            ShortcutShelfEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Shortcut Shelf")
        .description("Your shortcuts as compact tiles. Click one to run it in the background.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
    }
}
