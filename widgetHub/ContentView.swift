//
//  ContentView.swift
//  widgetHub
//
//  Created by Mark  on 31/12/2026.
//

import SwiftUI
import ShelfKit

/// The main window: library preview, icon access, widget setup steps and app settings.
struct ContentView: View {
    @Environment(ShortcutLibrary.self) private var library
    @AppStorage(AppSettings.showMenuBarIconKey) private var showMenuBarIcon = true

    var body: some View {
        Form {
            Section {
                HeaderView()
            }

            if library.iconAccess != .granted {
                Section {
                    IconAccessView()
                }
            }

            Section("Add the Widget") {
                StepRow(number: 1, text: "Right-click the desktop and choose **Edit Widgets**.")
                StepRow(number: 2, text: "Search for **widgetHub** and drag **Shortcut Shelf** onto the desktop.")
                StepRow(number: 3, text: "Right-click the widget, choose **Edit Widget** and pick your shortcuts.")
            }

            Section {
                Toggle("Show in Menu Bar", isOn: $showMenuBarIcon)
                HStack {
                    Text("Quit widgetHub")
                    Spacer()
                    Button("Quit") {
                        NSApp.terminate(nil)
                    }
                    .keyboardShortcut("q")
                }
            } header: {
                Text("General")
            } footer: {
                Text("With the menu bar icon off, widgetHub has no visible UI at all. Open it from Spotlight or Finder to get back here. The widget keeps working either way, even after quitting.")
                    .foregroundStyle(.secondary)
            }

            Section {
                LibraryGrid()
            } header: {
                HStack {
                    Text("Your Shortcuts")
                    if library.phase == .loaded {
                        Text("\(library.shortcuts.count)")
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                    Button {
                        Task { await library.reload() }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .disabled(library.isRefreshing)
                    .help("Reload shortcuts and icons")
                }
            } footer: {
                Text("Click a shortcut to try it. It runs in the background, just like from the widget.")
                    .foregroundStyle(.secondary)
            }

        }
        .formStyle(.grouped)
        .frame(minWidth: 480, minHeight: 520)
        .task { await library.reload() }
    }
}

// MARK: - Header

private struct HeaderView: View {
    var body: some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(LinearGradient(colors: [.indigo, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 56, height: 56)
                .overlay {
                    Image(systemName: "square.grid.2x2.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Shortcut Shelf")
                        .font(.title2.weight(.semibold))
                    Text("v\(Bundle.main.shortVersion)")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Text("Run your shortcuts from compact desktop widgets: four to a row, one click each, nothing popping up.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Icon access

private struct IconAccessView: View {
    @Environment(ShortcutLibrary.self) private var library

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(tint)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                Text(message)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            if library.iconAccess == .denied {
                Button("Open Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                        NSWorkspace.shared.open(url)
                    }
                }
            } else {
                Button("Allow") {
                    Task { await library.reload(requestIconAccess: true) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(library.isRefreshing)
            }
        }
        .padding(.vertical, 4)
    }

    private var symbol: String {
        library.iconAccess == .notRequested ? "photo.on.rectangle.angled" : "exclamationmark.triangle.fill"
    }

    private var tint: Color {
        library.iconAccess == .notRequested ? .accentColor : .orange
    }

    private var title: String {
        switch library.iconAccess {
        case .denied: "Icons are turned off"
        case .failed: "Couldn't load icons"
        default: "Show your shortcuts' icons"
        }
    }

    private var message: String {
        switch library.iconAccess {
        case .denied:
            "Allow widgetHub under Privacy & Security › Automation › Shortcuts Events, then refresh."
        case let .failed(reason):
            reason
        default:
            "widgetHub reads icons from Shortcuts so the widget looks like your library. macOS will ask once."
        }
    }
}

// MARK: - Library grid

private struct LibraryGrid: View {
    @Environment(ShortcutLibrary.self) private var library

    private let columns = [GridItem(.adaptive(minimum: 88, maximum: 110), spacing: 8)]

    var body: some View {
        switch library.phase {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 120)
        case let .failed(message):
            ContentUnavailableView(
                "Couldn't read your shortcuts",
                systemImage: "exclamationmark.triangle",
                description: Text(message)
            )
        case .loaded where library.shortcuts.isEmpty:
            ContentUnavailableView(
                "No shortcuts yet",
                systemImage: "square.stack.3d.up.slash",
                description: Text("Create a shortcut in the Shortcuts app, then refresh.")
            )
        case .loaded:
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(library.shortcuts) { shortcut in
                    LibraryTile(
                        shortcut: shortcut,
                        icon: library.icons[shortcut.id],
                        didJustRun: library.recentlyRunID == shortcut.id
                    ) {
                        library.run(shortcut)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }
}

private struct LibraryTile: View {
    let shortcut: ShortcutEntity
    let icon: NSImage?
    let didJustRun: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    TileIcon(icon: icon, name: shortcut.name)
                    if didJustRun {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(.black.opacity(0.45))
                        Image(systemName: "checkmark")
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .frame(width: 44, height: 44)

                Text(shortcut.name)
                    .font(.caption)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.center)
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.07) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.snappy(duration: 0.2), value: didJustRun)
        .help("Run \u{201C}\(shortcut.name)\u{201D}")
        .accessibilityLabel(Text("Run \(shortcut.name)"))
    }
}

/// The cached Shortcuts icon, or a neutral tile with the first letter until icons are allowed.
private struct TileIcon: View {
    let icon: NSImage?
    let name: String

    var body: some View {
        if let icon {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
        } else {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.gray.gradient)
                .overlay {
                    Text(name.prefix(1).uppercased())
                        .font(.system(size: 19, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                }
        }
    }
}

// MARK: - Setup steps

private struct StepRow: View {
    let number: Int
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)")
                .font(.callout.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(.tint))
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
            Text(text)
        }
    }
}

private extension Bundle {
    var shortVersion: String {
        infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }
}

#Preview {
    ContentView()
        .environment(ShortcutLibrary())
        .frame(width: 540, height: 680)
}
