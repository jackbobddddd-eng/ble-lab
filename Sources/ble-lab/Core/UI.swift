// UI.swift — the interactive front door.
//
// The tool is usable entirely through flags, but asking is faster for a first
// run: what should appear, how long should each name last, and then a live
// panel showing what is happening. No dependency: the prompt is a few lines of
// stdin reading with terminal echo off where it helps.

import Foundation

#if canImport(Darwin)
import Darwin
#endif

enum Style {
    static var useColor: Bool {
        isatty(STDOUT_FILENO) == 1 && ProcessInfo.processInfo.environment["NO_COLOR"] == nil
    }
    static func bold(_ s: String) -> String { useColor ? "\u{1B}[1m\(s)\u{1B}[0m" : s }
    static func dim(_ s: String) -> String { useColor ? "\u{1B}[2m\(s)\u{1B}[0m" : s }
    static func green(_ s: String) -> String { useColor ? "\u{1B}[32m\(s)\u{1B}[0m" : s }
    static func yellow(_ s: String) -> String { useColor ? "\u{1B}[33m\(s)\u{1B}[0m" : s }
    static func red(_ s: String) -> String { useColor ? "\u{1B}[31m\(s)\u{1B}[0m" : s }
    static func cyan(_ s: String) -> String { useColor ? "\u{1B}[36m\(s)\u{1B}[0m" : s }
}

enum Prompt {
    /// Read one line, or nil at EOF (Ctrl-D).
    static func line(_ question: String) -> String? {
        print(question, terminator: " ")
        fflush(stdout)
        guard let raw = readLine(strippingNewline: true) else { return nil }
        return raw.trimmingCharacters(in: .whitespaces)
    }

    /// Ask until the answer is one of `options` (case-insensitive) or empty.
    static func choice(_ question: String, options: [String], default def: String) -> String {
        while true {
            guard let answer = line(question) else { return def }
            if answer.isEmpty { return def }
            let lower = answer.lowercased()
            if let hit = options.first(where: { $0.lowercased() == lower }) {
                return hit
            }
            if let index = Int(lower), index >= 1, index <= options.count {
                return options[index - 1]
            }
            print(Style.red("  not one of: \(options.joined(separator: ", "))"))
        }
    }

    static func yesNo(_ question: String, default def: Bool) -> Bool {
        let hint = def ? "[Y/n]" : "[y/N]"
        while true {
            guard let answer = line("\(question) \(hint)") else { return def }
            if answer.isEmpty { return def }
            switch answer.lowercased() {
            case "y", "yes": return true
            case "n", "no": return false
            default: print(Style.red("  answer y or n"))
            }
        }
    }

    static func number(_ question: String, default def: Int, range: ClosedRange<Int>) -> Int {
        while true {
            guard let answer = line("\(question) [\(def)]") else { return def }
            if answer.isEmpty { return def }
            if let n = Int(answer), range.contains(n) { return n }
            print(Style.red("  give a number between \(range.lowerBound) and \(range.upperBound)"))
        }
    }
}

/// A live line that rewrites itself: what is on the air, how long it has been
/// there, and what is next.
struct StatusLine {
    private var lastWidth = 0
    var enabled: Bool

    init(enabled: Bool) { self.enabled = enabled }

    mutating func draw(_ text: String) {
        guard enabled else { return }
        // pad so a shorter line clears the old one
        let pad = max(0, lastWidth - text.count)
        print("\r" + text + String(repeating: " ", count: pad), terminator: "")
        fflush(stdout)
        lastWidth = text.count
    }

    mutating func finish() {
        guard enabled else { return }
        print("")
        lastWidth = 0
    }
}
