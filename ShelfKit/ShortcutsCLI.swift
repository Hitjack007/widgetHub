//
//  ShortcutsCLI.swift
//  ShelfKit
//
//  Created by Mark  on 31/12/2026.
//

import Foundation

/// A thin wrapper around `/usr/bin/shortcuts`, which ships with macOS.
public enum ShortcutsCLI {
    private static let executable = URL(fileURLWithPath: "/usr/bin/shortcuts")

    public enum CLIError: LocalizedError {
        case failed(status: Int32)

        public var errorDescription: String? {
            switch self {
            case let .failed(status):
                "The shortcuts tool exited with status \(status)."
            }
        }
    }

    /// Lists every shortcut in the person's library, in Shortcuts' own order.
    public static func list() async throws -> [ShortcutEntity] {
        let output = try await capture(arguments: ["list", "--show-identifiers"])
        return output
            .split(whereSeparator: \.isNewline)
            .compactMap { parse(line: String($0)) }
    }

    /// Starts a shortcut and returns immediately; the shortcut keeps running on its own.
    public static func run(id: String) throws {
        let process = Process()
        process.executableURL = executable
        process.arguments = ["run", id]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    /// Parses a line such as `My Shortcut (0E3EFC0A-19CC-40B4-97EC-AF7D00D740AB)`.
    /// Names may themselves contain parentheses, so only the final group is treated as the identifier.
    static func parse(line: String) -> ShortcutEntity? {
        guard line.hasSuffix(")"),
              let open = line.range(of: " (", options: .backwards) else { return nil }
        let id = String(line[open.upperBound..<line.index(before: line.endIndex)])
        guard UUID(uuidString: id) != nil else { return nil }
        return ShortcutEntity(id: id, name: String(line[..<open.lowerBound]))
    }

    /// Runs the tool and returns its standard output.
    private static func capture(arguments: [String]) async throws -> String {
        // Blocking reads, so keep them off the caller's executor.
        try await Task.detached(priority: .userInitiated) {
            let process = Process()
            let stdout = Pipe()
            process.executableURL = executable
            process.arguments = arguments
            process.standardOutput = stdout
            process.standardError = FileHandle.nullDevice

            try process.run()
            // Drain stdout until EOF *before* waiting, so a large library can't fill the pipe
            // buffer and leave the tool blocked forever.
            let out = stdout.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()

            guard process.terminationStatus == 0 else {
                throw CLIError.failed(status: process.terminationStatus)
            }
            return String(decoding: out, as: UTF8.self)
        }.value
    }
}
