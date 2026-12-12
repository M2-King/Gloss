import XCTest

/// Xcode's accessibility audit on every screen, at the default and the largest
/// text size: elements VoiceOver can't describe, small hit areas, contrast,
/// Dynamic Type and clipped text. The findings are written to
/// GLOSS_AUDIT_DIR/accessibility-audit.txt (and the runner's own tmp folder) for
/// the screenshot job to collect. They are recorded, not failures, so the report
/// lists everything in one run.
final class AccessibilityAuditTests: XCTestCase {
    @MainActor
    func testAuditEveryScreen() throws {
        let outDir = ProcessInfo.processInfo.environment["GLOSS_AUDIT_DIR"] ?? NSTemporaryDirectory()
        var report: [String] = []
        for screen in ["today", "search", "word", "saved", "review"] {
            for largeText in [false, true] {
                let app = XCUIApplication()
                app.launchArguments = ["-screen", screen, "-appearance", "light"] + (largeText ? ["-largeText"] : [])
                app.launch()
                sleep(3)
                var findings: [String] = []
                try app.performAccessibilityAudit { issue in
                    findings.append("  [\(Self.name(of: issue.auditType))] \(issue.compactDescription)\(Self.describe(issue.element))")
                    return true  // record it, don't fail
                }
                report.append("\(screen)\(largeText ? ", largest text" : ""): \(findings.count) finding(s)")
                report.append(contentsOf: findings)
                app.terminate()
            }
        }
        let text = report.joined(separator: "\n") + "\n"
        for dir in [outDir, NSTemporaryDirectory()] {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? text.write(toFile: (dir as NSString).appendingPathComponent("accessibility-audit.txt"),
                            atomically: true, encoding: .utf8)
        }
        let attachment = XCTAttachment(string: text)
        attachment.name = "Accessibility audit"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private static func describe(_ element: XCUIElement?) -> String {
        guard let element else { return "" }
        let label = element.label.isEmpty ? element.identifier : element.label
        return label.isEmpty ? "" : " — “\(label.prefix(60))”"
    }

    private static func name(of type: XCUIAccessibilityAuditType) -> String {
        let names: [(XCUIAccessibilityAuditType, String)] = [
            (.contrast, "contrast"), (.elementDetection, "element detection"), (.hitRegion, "hit region"),
            (.sufficientElementDescription, "description"), (.dynamicType, "Dynamic Type"),
            (.textClipped, "clipped text"), (.trait, "trait"), (.action, "action"), (.parentChild, "parent/child"),
        ]
        let found = names.filter { type.contains($0.0) }.map { $0.1 }
        return found.isEmpty ? "other" : found.joined(separator: ", ")
    }
}
