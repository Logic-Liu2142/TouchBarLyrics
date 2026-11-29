import AppKit
import ApplicationServices

/// Reads the selected line of Music's visible lyrics pane using public macOS
/// Accessibility APIs. Requires the user to grant Accessibility permission.
enum MusicAccessibility {
    private static var lastStatus = ""
    static var isAuthorized: Bool { AXIsProcessTrusted() }

    static func requestAuthorization() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func currentLine() -> String? {
        guard isAuthorized,
              let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").first else {
            report("Music unavailable or accessibility denied")
            return nil
        }
        let app = AXUIElementCreateApplication(running.processIdentifier)
        for attribute in [kAXMainWindowAttribute, kAXFocusedWindowAttribute, kAXWindowsAttribute] {
            for root in elements(attribute, of: app) {
                if let area = lyricsArea(in: root, depth: 0) {
                    if let line = selectedLine(in: area) {
                        report("Current lyric line detected")
                        return line
                    }
                    report("Lyrics area found; no selected line; children=\(children(of: area).count)")
                    return nil
                }
            }
        }
        report("Lyrics area unavailable")
        return nil
    }

    private static func lyricsArea(in element: AXUIElement, depth: Int) -> AXUIElement? {
        guard depth < 14 else { return nil }
        let description = text(kAXDescriptionAttribute, of: element)?.lowercased() ?? ""
        let role = text(kAXRoleAttribute, of: element) ?? ""
        if role == "AXGroup" && (description.contains("lyrics") || description.contains("歌詞") || description.contains("歌词")) {
            if let area = children(of: element).first(where: { text(kAXRoleAttribute, of: $0) == "AXScrollArea" }) {
                return area
            }
        }
        for child in children(of: element) {
            if let area = lyricsArea(in: child, depth: depth + 1) { return area }
        }
        return nil
    }

    private static func selectedLine(in area: AXUIElement) -> String? {
        let selectedChildren = elements(kAXSelectedChildrenAttribute, of: area)
        for element in selectedChildren {
            if let line = label(of: element) { return line }
        }
        for item in children(of: area) {
            if isSelected(item), let line = label(of: item) { return line }
            for child in children(of: item) where isSelected(item) || isSelected(child) {
                if let line = label(of: child) { return line }
            }
        }
        return nil
    }

    private static func isSelected(_ element: AXUIElement) -> Bool {
        let value = text(kAXSelectedAttribute, of: element)?.lowercased()
        return value == "1" || value == "true"
    }

    private static func label(of element: AXUIElement) -> String? {
        let value = text(kAXDescriptionAttribute, of: element)
            ?? text(kAXTitleAttribute, of: element)
            ?? text(kAXValueAttribute, of: element)
        if let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for child in children(of: element) {
            if let value = label(of: child) { return value }
        }
        return nil
    }

    private static func report(_ message: String) {
        guard message != lastStatus else { return }
        lastStatus = message
        Diagnostics.record("Accessibility: \(message)")
    }

    private static func elements(_ attribute: String, of element: AXUIElement) -> [AXUIElement] {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &raw) == .success,
              let raw else { return [] }
        if let values = raw as? [AXUIElement] { return values }
        if CFGetTypeID(raw) == AXUIElementGetTypeID() { return [raw as! AXUIElement] }
        return []
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        elements(kAXChildrenAttribute, of: element)
    }

    private static func text(_ attribute: String, of element: AXUIElement) -> String? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &raw) == .success else { return nil }
        if let string = raw as? String { return string }
        if let number = raw as? NSNumber { return number.stringValue }
        return nil
    }
}
