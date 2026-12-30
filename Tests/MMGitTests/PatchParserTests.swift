import Foundation
import MMCore
import Testing

@testable import MMGit

@Suite struct PatchParserTests {
    @Test func parsesLineNumbersAndCounts() {
        let patch = """
            diff --git a/a.txt b/a.txt
            index 111..222 100644
            --- a/a.txt
            +++ b/a.txt
            @@ -10,3 +20,3 @@ func x()
             keep
            -old
            +new
             end
            \\ No newline at end of file

            """
        let section = PatchParser.parse(Data(patch.utf8))[0]
        #expect(section.blobs == "111..222")
        #expect(section.additions == 1)
        #expect(section.deletions == 1)
        #expect(
            section.hunks[0].lines == [
                DiffLine(kind: .context, text: "keep", oldNumber: 10, newNumber: 20),
                DiffLine(kind: .removed, text: "old", oldNumber: 11, newNumber: nil),
                DiffLine(kind: .added, text: "new", oldNumber: nil, newNumber: 21),
                DiffLine(kind: .context, text: "end", oldNumber: 12, newNumber: 22),
                DiffLine(kind: .noNewline, text: "", oldNumber: nil, newNumber: nil),
            ])
    }

    @Test func contentThatLooksLikeHeadersStaysInHunk() {
        let patch = """
            diff --git a/a b/a
            --- a/a
            +++ b/a
            @@ -1,2 +1,2 @@
            --- old
            -diff --git a/x b/x
            +++ new
            +@@ -1 +1 @@

            """
        let sections = PatchParser.parse(Data(patch.utf8))
        #expect(sections.count == 1)
        #expect(
            sections[0].hunks[0].lines.map(\.text) == [
                "-- old", "diff --git a/x b/x", "++ new", "@@ -1 +1 @@",
            ])
    }

    @Test func splitsCRLFLines() {
        let patch = "diff --git a/a b/a\n@@ -0,0 +1,2 @@\n+one\r\n+two\r\n"
        let lines = PatchParser.parse(Data(patch.utf8))[0].hunks[0].lines
        #expect(lines.map(\.text) == ["one\r", "two\r"])
    }

    @Test func rawBodyIgnoresPositionButKeepsInvalidUTF8() {
        func body(_ header: String, _ byte: UInt8) -> Data {
            var data = Data("diff --git a/a b/a\n\(header)\n+".utf8)
            data.append(byte)
            data.append(0x0A)
            return PatchParser.parse(data)[0].rawBody
        }
        #expect(body("@@ -1 +1 @@", 0xFF) == body("@@ -9 +9 @@ func y()", 0xFF))
        #expect(body("@@ -1 +1 @@", 0xFF) != body("@@ -1 +1 @@", 0xFE))
    }

    @Test func detectsBinary() {
        let patch = "diff --git a/a b/a\nindex 1..2 100644\nBinary files a/a and b/a differ\n"
        #expect(PatchParser.parse(Data(patch.utf8))[0].isBinary)
    }
}
