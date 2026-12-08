import Foundation
import XCTest
@testable import SwiftSoup

/// Opt in with SWIFTSOUP_DIRTY_BENCHMARK=1 in a release test build.
/// Times public attribute and text changes on a document of about 4,000
/// elements, 40 of them under chains nested SWIFTSOUP_DIRTY_DEPTH deep.
/// Run it on both revisions and alternate the order.
final class SourceDirtyBenchmarkTest: XCTestCase {
    private func document(depth: Int) throws -> Document {
        var html = "<html><body>"
        for section in 0..<40 {
            html += "<section>"
            for index in 0..<100 { html += "<p class=\"c\">text \(section) \(index)</p>" }
            html += String(repeating: "<div>", count: depth) + "<span>deep</span>" + String(repeating: "</div>", count: depth)
            html += "</section>"
        }
        return try SwiftSoup.parse(html + "</body></html>")
    }

    private func benchmark(_ kind: String) throws {
        let env = ProcessInfo.processInfo.environment
        guard env["SWIFTSOUP_DIRTY_BENCHMARK"] == "1" else {
            throw XCTSkip("Set SWIFTSOUP_DIRTY_BENCHMARK=1 to run")
        }
        let depth = Int(env["SWIFTSOUP_DIRTY_DEPTH"] ?? "150") ?? 0
        let rounds = Int(env["SWIFTSOUP_DIRTY_ROUNDS"] ?? "10") ?? 0
        let iterations = Int(env["SWIFTSOUP_DIRTY_ITERATIONS"] ?? "5") ?? 0
        guard (1...400).contains(depth), (1...10_000).contains(rounds), (1...1_000).contains(iterations) else {
            throw NSError(domain: "SourceDirtyBenchmark", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Invalid depth, rounds or iterations"])
        }
        var best = UInt64.max
        var changes = 0
        for _ in 0..<iterations {
            let doc = try document(depth: depth)
            let targets = try doc.select("p, span").array()
            changes = targets.count * rounds
            let start = DispatchTime.now().uptimeNanoseconds
            for round in 0..<rounds {
                for (index, element) in targets.enumerated() {
                    if kind == "attr" {
                        try element.attr("data-n", "\(round)-\(index)")
                    } else {
                        try element.text("t\(round)-\(index)")
                    }
                }
            }
            best = min(best, DispatchTime.now().uptimeNanoseconds - start)
            XCTAssertTrue(try doc.outerHtml().contains(kind == "attr" ? "data-n=\"\(rounds - 1)-0\"" : "t\(rounds - 1)-0"))
        }
        let result: [String: Any] = ["operation": kind, "depth": depth, "rounds": rounds, "iterations": iterations,
                                     "changes": changes, "best_ms": Double(best) / 1_000_000]
        print("SWIFTSOUP_DIRTY_RESULT " + String(decoding: try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]), as: UTF8.self))
    }

    func testAttributeChanges() throws { try benchmark("attr") }
    func testTextChanges() throws { try benchmark("text") }
}
