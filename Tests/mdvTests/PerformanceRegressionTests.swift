import AppKit
import XCTest
@testable import mdv

final class PerformanceRegressionTests: XCTestCase {
    @MainActor
    func testUpdateDocumentIsLazyUntilPlainTextIsDemanded() {
        let view = DocumentSelection.SelectionView()
        let blocks = (0..<500).map { i in
            "Paragraph **\(i)** with `inline_\(i)` and [link](https://example.com/\(i))."
        }

        let changed = view.updateDocumentIfNeeded(
            blocks: blocks,
            version: 1,
            identity: "large.md",
            smartTypography: true
        )
        XCTAssertTrue(changed)
        XCTAssertEqual(view.selection.blockCount, 500)
        XCTAssertEqual(view.selection.materializedLazyBlockCount, 0)

        // Same version + identity + smartTypography is an O(1) no-op.
        let changedAgain = view.updateDocumentIfNeeded(
            blocks: blocks,
            version: 1,
            identity: "large.md",
            smartTypography: true
        )
        XCTAssertFalse(changedAgain)

        // Copying a partial range materializes only blocks inside that range.
        view.selection.anchor = .init(block: 10, offset: 0)
        view.selection.extent = .init(block: 11, offset: 12)
        let copied = view.selection.copiedText
        XCTAssertTrue(copied.contains("Paragraph 10"))
        XCTAssertEqual(view.selection.materializedLazyBlockCount, 2)
    }

    func testFastSearchMatchesParityWithFoundationCaseInsensitive() {
        let blocks = [
            "# Performance Overview",
            "AAAA aaaa AaAa performance PERFORMANCE PerFormance",
            "No hits in this block",
            "Café and CAFÉ with Unicode café",
            "Mixed `performance` and **Performance**."
        ]

        for query in ["performance", "PERFORMANCE", "aa", "café", "CAFÉ", "missing", ""] {
            let (fastMatches, fastSet) = fastSearchMatches(in: blocks, query: query)

            var expectedIndices: [Int] = []
            if !query.isEmpty {
                for (i, block) in blocks.enumerated() {
                    var range = block.startIndex..<block.endIndex
                    while let r = block.range(of: query, options: .caseInsensitive, range: range) {
                        expectedIndices.append(i)
                        range = r.upperBound..<block.endIndex
                    }
                }
            }

            XCTAssertEqual(fastMatches.map(\.blockIndex), expectedIndices, "Mismatch for query '\(query)'")
            XCTAssertEqual(fastSet, Set(expectedIndices), "Block set mismatch for query '\(query)'")
        }
    }

    func testStripBlockMarkerPrefix() {
        XCTAssertEqual(stripBlockMarkerPrefix("### Heading"), "Heading")
        XCTAssertEqual(stripBlockMarkerPrefix("> Quoted text"), "Quoted text")
        XCTAssertEqual(stripBlockMarkerPrefix("- List item"), "• List item")
        XCTAssertEqual(stripBlockMarkerPrefix("* Star item"), "• Star item")
        XCTAssertEqual(stripBlockMarkerPrefix("42. Numbered item"), "Numbered item")
        XCTAssertEqual(stripBlockMarkerPrefix("Plain paragraph"), "Plain paragraph")
    }

    func testStripInlineMarkdown() {
        XCTAssertEqual(stripInlineMarkdown("Simple Heading"), "Simple Heading")
        XCTAssertEqual(stripInlineMarkdown("**Bold** and `code` [link](https://example.com) ###"), "Bold and code link")
        XCTAssertEqual(stripInlineMarkdown("*italic* and **bold**"), "italic and bold")
        XCTAssertEqual(stripInlineMarkdown("foo_bar and __strong__"), "foo_bar and strong")
    }

    func testSmartTypographyFastPathsPreserveBehavior() {
        // Fast path: no smartable punctuation
        XCTAssertEqual(smartenMarkdown("Plain heading 123"), "Plain heading 123")

        // Prose curling & dashes
        let prose = "He said \"hello\" --- between 2020--2026..."
        let smart = smartenMarkdown(prose)
        XCTAssertTrue(smart.contains("\u{201C}hello\u{201D}"))
        XCTAssertTrue(smart.contains("\u{2014}"))
        XCTAssertTrue(smart.contains("\u{2013}"))
        XCTAssertTrue(smart.contains("\u{2026}"))

        // GFM tables must remain untouched so separator rows survive
        let table = "| Col A | Col B |\n| --- | --- |\n| \"a\" | \"b\" |"
        XCTAssertEqual(smartenMarkdown(table), table)
    }

    func testResolveBookmarkAnchorFastPathAndFallback() {
        let blocks = (0..<100).map { "Section \($0) body text" }
        let fp42 = bookmarkFingerprint(forBlock: blocks[42])
        XCTAssertEqual(resolveBookmarkAnchor(blocks: blocks, storedIndex: 42, fingerprint: fp42), 42)
        // Shifted index still locates by fingerprint
        XCTAssertEqual(resolveBookmarkAnchor(blocks: blocks, storedIndex: 10, fingerprint: fp42), 42)
        // Missing fingerprint clamps stored index
        XCTAssertEqual(resolveBookmarkAnchor(blocks: blocks, storedIndex: 999, fingerprint: "nonexistent"), 99)
    }

    func testCodeRendererHandlesUnicodeAndRepeatedParses() {
        let snippets = [
            "# café 👩🏽‍💻 comment\ndef greet(name):\n    return f\"hello {name}\"",
            "// 日本語コメント 🚀\nfn main() {\n    let x = 42;\n    println!(\"{}\", x);\n}"
        ]
        let langs = ["python", "rust"]
        for round in 0..<3 {
            for (code, lang) in zip(snippets, langs) {
                let rendered = CodeRenderer.shared.render(
                    code: code,
                    languageHint: lang,
                    theme: round == 0 ? .highContrast : .charcoal
                )
                XCTAssertEqual(String(rendered.characters), code)
            }
        }
    }
}
