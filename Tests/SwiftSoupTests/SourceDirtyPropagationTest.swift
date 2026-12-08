import XCTest
@testable import SwiftSoup

final class SourceDirtyPropagationTest: XCTestCase {
    private func nestedHTML(depth: Int, leaves: Int) -> String {
        let leafHTML = (0..<leaves).map { "<span id=\"leaf\($0)\">leaf</span>" }.joined()
        return "<html><body>" + String(repeating: "<div>", count: depth) + leafHTML +
            String(repeating: "</div>", count: depth) + "</body></html>"
    }

    private func html(_ document: Document) throws -> String {
        String(decoding: try document.outerHtmlUTF8(), as: UTF8.self)
    }

    private func ancestors(of node: Node) -> [Node] {
        var result: [Node] = []
        var current = node.parentNode
        while let parent = current {
            result.append(parent)
            current = parent.parentNode
        }
        return result
    }

    func testChangeMarksEveryAncestorDirty() throws {
        let document = try SwiftSoup.parse(nestedHTML(depth: 20, leaves: 2))
        let leaf = try XCTUnwrap(document.getElementById("leaf0"))

        try leaf.attr("data-n", "1")

        XCTAssertTrue(leaf.sourceRangeDirty)
        for ancestor in ancestors(of: leaf) {
            XCTAssertTrue(ancestor.sourceRangeDirty)
        }
    }

    func testChangeBesideAnAlreadyDirtyBranchMarksTheSharedAncestors() throws {
        let document = try SwiftSoup.parse(nestedHTML(depth: 20, leaves: 2))
        let first = try XCTUnwrap(document.getElementById("leaf0"))
        let second = try XCTUnwrap(document.getElementById("leaf1"))
        try first.attr("data-n", "1")
        XCTAssertFalse(second.sourceRangeDirty)

        try second.attr("data-n", "2")

        XCTAssertTrue(second.sourceRangeDirty)
        XCTAssertTrue(try html(document).contains("<span id=\"leaf1\" data-n=\"2\">"))
    }

    func testLaterChangesUnderADirtyAncestorAreAllSerialized() throws {
        let document = try SwiftSoup.parse(nestedHTML(depth: 30, leaves: 3))
        document.outputSettings().prettyPrint(pretty: false)
        let leaf = try XCTUnwrap(document.getElementById("leaf1"))
        let other = try XCTUnwrap(document.getElementById("leaf2"))

        try leaf.attr("data-n", "first")
        XCTAssertTrue(try html(document).contains("<span id=\"leaf1\" data-n=\"first\">"))
        try leaf.attr("data-n", "second")
        try other.attr("data-m", "other")
        try leaf.text("replaced")

        let output = try html(document)
        XCTAssertTrue(output.contains("<span id=\"leaf1\" data-n=\"second\">replaced</span>"), output)
        XCTAssertTrue(output.contains("<span id=\"leaf2\" data-m=\"other\">leaf</span>"), output)
        XCTAssertFalse(output.contains("first"))
        XCTAssertEqual(output, String(decoding: try document.outerHtmlUTF8WithoutSourceReuse(), as: UTF8.self))
    }

    func testSerializationAfterMixedChangesMatchesAFreshParse() throws {
        let document = try SwiftSoup.parse(nestedHTML(depth: 25, leaves: 4))
        document.outputSettings().prettyPrint(pretty: false)
        try XCTUnwrap(document.getElementById("leaf0")).attr("data-n", "1")
        try XCTUnwrap(document.getElementById("leaf1")).text("changed")
        try XCTUnwrap(document.getElementById("leaf2")).remove()
        try XCTUnwrap(document.getElementById("leaf3")).attr("data-n", "3")
        try XCTUnwrap(document.getElementById("leaf3")).attr("data-n", "4")
        try XCTUnwrap(document.getElementById("leaf0")).appendElement("b").text("added")

        let reparsed = try SwiftSoup.parse(try html(document))
        reparsed.outputSettings().prettyPrint(pretty: false)
        XCTAssertEqual(try html(reparsed), String(decoding: try document.outerHtmlUTF8WithoutSourceReuse(), as: UTF8.self))
        XCTAssertEqual(try reparsed.getElementById("leaf1")?.text(), "changed")
        XCTAssertNil(try reparsed.getElementById("leaf2"))
        XCTAssertEqual(try reparsed.getElementById("leaf3")?.attr("data-n"), "4")
        XCTAssertEqual(try reparsed.select("#leaf0 > b").text(), "added")
    }

    func testChangeInsideAMovedDirtySubtreeReachesItsNewAncestors() throws {
        let document = try SwiftSoup.parse(
            "<body><section id='a'><p id='p'>x</p></section><section id='b'><div id='d'></div></section></body>"
        )
        document.outputSettings().prettyPrint(pretty: false)
        let paragraph = try XCTUnwrap(document.getElementById("p"))
        try paragraph.attr("data-n", "1")
        try XCTUnwrap(document.getElementById("d")).appendChild(paragraph)
        try paragraph.attr("data-n", "2")

        let output = try html(document)
        XCTAssertTrue(output.contains("<div id=\"d\"><p id=\"p\" data-n=\"2\">x</p></div>"), output)
    }

    func testChangeInsideAMovedAncestorOfAFlaggedNodeReachesTheNewParent() throws {
        let document = try SwiftSoup.parse(
            "<body><div id=\"a\"><section id=\"s\"><p id=\"p\">x</p></section></div><div id=\"b\"><i>y</i></div></body>"
        )
        document.outputSettings().prettyPrint(pretty: false)
        let paragraph = try XCTUnwrap(document.getElementById("p"))
        try paragraph.attr("data-n", "1")

        let section = try XCTUnwrap(document.getElementById("s"))
        let cleanParent = Element(try Tag.valueOf("div"), [])
        try cleanParent.attr("id", "c")
        try cleanParent.appendChild(section)
        try XCTUnwrap(document.getElementById("b")).appendChild(cleanParent)
        try paragraph.attr("data-n", "2")
        try paragraph.text("moved")

        let output = try html(document)
        XCTAssertTrue(output.contains("<div id=\"c\"><section id=\"s\"><p id=\"p\" data-n=\"2\">moved</p>"), output)
        XCTAssertEqual(output, String(decoding: try document.outerHtmlUTF8WithoutSourceReuse(), as: UTF8.self))
    }

    func testMixedChangesWithMovesMatchAFreshParse() throws {
        let document = try SwiftSoup.parse(
            "<body><div id=\"a\"><p id=\"p1\">one</p><p id=\"p2\">two</p></div>" +
            "<div id=\"b\"><p id=\"p3\">three</p></div><div id=\"c\"></div></body>"
        )
        document.outputSettings().prettyPrint(pretty: false)
        let byId = { (id: String) throws -> Element in try XCTUnwrap(document.getElementById(id)) }

        try byId("p1").attr("data-n", "1")
        try byId("c").appendChild(byId("p1"))
        try byId("p1").attr("data-n", "2")
        try byId("b").appendChild(byId("a"))
        try byId("p2").text("TWO")
        try byId("p3").remove()
        try byId("a").appendChild(byId("c"))
        try byId("p1").attr("data-n", "3")
        try byId("p2").attr("data-n", "4")

        let output = try html(document)
        XCTAssertEqual(output, String(decoding: try document.outerHtmlUTF8WithoutSourceReuse(), as: UTF8.self))
        let reparsed = try SwiftSoup.parse(output)
        reparsed.outputSettings().prettyPrint(pretty: false)
        XCTAssertEqual(try html(reparsed), output)
        XCTAssertEqual(try reparsed.select("#c > #p1").attr("data-n"), "3")
        XCTAssertEqual(try reparsed.select("#a > #p2").text(), "TWO")
    }

    private func assertChangeAfterBackwardsFormattingParse(
        _ document: Document, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        document.outputSettings().prettyPrint(pretty: false)
        let bold = try XCTUnwrap(document.select("p > b").first(), file: file, line: line)
        try bold.attr("id", "n")
        let output = try document.body()?.outerHtml() ?? ""
        XCTAssertTrue(output.contains("id=\"n\""), output, file: file, line: line)
        let reparsed = try SwiftSoup.parse(output)
        reparsed.outputSettings().prettyPrint(pretty: false)
        XCTAssertEqual(output, try reparsed.body()?.outerHtml(), file: file, line: line)
    }

    func testChangeAfterParseBodyFragmentWithMisnestedFormatting() throws {
        try assertChangeAfterBackwardsFormattingParse(
            try SwiftSoup.parseBodyFragment("<div><b><p>x</b>y</p></div>")
        )
    }

    func testChangeAfterElementHtmlWithMisnestedFormatting() throws {
        let document = try SwiftSoup.parse("<body><section></section></body>")
        try document.body()?.html("<div><b><p>x</b>y</p></div>")
        try assertChangeAfterBackwardsFormattingParse(document)
    }

    func testChangeAfterAppendHtmlWithMisnestedFormatting() throws {
        let document = try SwiftSoup.parse("<body><section></section></body>")
        try document.body()?.append("<div><b><p>x</b>y</p></div>")
        try assertChangeAfterBackwardsFormattingParse(document)
    }
}
