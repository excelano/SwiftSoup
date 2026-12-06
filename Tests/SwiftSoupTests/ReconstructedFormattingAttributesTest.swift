import Foundation
import XCTest
@testable import SwiftSoup

final class ReconstructedFormattingAttributesTest: XCTestCase {
    func testReconstructedCopiesDoNotShareAttributes() throws {
        let doc = try SwiftSoup.parse("<p><b title=a>One</p><p>Two</p><p>Three</p>")
        let bs = try doc.select("b").array()
        XCTAssertEqual(bs.count, 3)
        for b in bs {
            XCTAssertEqual(try b.attr("title"), "a")
            for attribute in try XCTUnwrap(b.getAttributes()).asList() {
                XCTAssertEqual(attribute.mutationOwners?.count, 1)
            }
        }
        for (index, b) in bs.enumerated() {
            for (other, otherB) in bs.enumerated() where other != index {
                XCTAssertFalse(b.getAttributes() === otherB.getAttributes())
                XCTAssertFalse(try XCTUnwrap(b.getAttributes()).asList().first
                               === XCTUnwrap(otherB.getAttributes()).asList().first)
            }
        }

        try XCTUnwrap(bs[1].getAttributes()).asList().first?.setValue(value: Array("b".utf8))
        XCTAssertEqual(try bs.map { try $0.attr("title") }, ["a", "b", "a"])
        XCTAssertEqual(try doc.select("b[title=a]").size(), 2)
        XCTAssertEqual(try doc.select("b[title=b]").size(), 1)
    }

    func testAdoptedCopyDoesNotShareAttributes() throws {
        let doc = try SwiftSoup.parse("<b title=a>One<p>Two</b>Three")
        let bs = try doc.select("b").array()
        XCTAssertEqual(bs.count, 2)
        for b in bs {
            XCTAssertEqual(try b.attr("title"), "a")
            for attribute in try XCTUnwrap(b.getAttributes()).asList() {
                XCTAssertEqual(attribute.mutationOwners?.count, 1)
            }
        }

        try XCTUnwrap(bs[1].getAttributes()).asList().first?.setValue(value: Array("b".utf8))
        XCTAssertEqual(try bs.map { try $0.attr("title") }, ["a", "b"])
    }

    func testFormattingElementsWithAttributesLeftOpenAcrossManyParagraphs() throws {
        let paragraphs = 20_000
        let onePerParagraph = "<p><b title=a></p>" + String(repeating: "<p>x</p>", count: paragraphs)
        let openers = 100
        let manyPerParagraph = "<p>" + (0..<openers).map { "<b id=\($0)>" }.joined() + "</p>"
            + String(repeating: "<p>x</p>", count: 1_000)

        let start = DispatchTime.now().uptimeNanoseconds
        let first = try SwiftSoup.parse(onePerParagraph)
        let second = try SwiftSoup.parse(manyPerParagraph)
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000_000

        XCTAssertEqual(try first.select("b[title=a]").size(), paragraphs + 1)
        XCTAssertEqual(try second.select("b[id=99]").size(), 1_001)
        XCTAssertLessThan(elapsed, 30, "parsing took \(elapsed) s")
    }
}
