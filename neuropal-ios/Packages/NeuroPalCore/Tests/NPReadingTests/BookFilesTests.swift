import Foundation
import Testing
@testable import NPReading

@Test func filesOfABookByTheirAddress() {
    func at(_ s: String) -> String? { BookFiles.resolve(s, from: "OEBPS/text/ch1.xhtml") }
    #expect(at("../img/a.png") == "OEBPS/img/a.png")
    #expect(at("b.png") == "OEBPS/text/b.png")
    #expect(at("./b%20c.png#x") == "OEBPS/text/b c.png")
    #expect(at("../../cover.jpg?w=3") == "cover.jpg")
    // Not files of the book.
    for s in ["", "#note", "https://example.org/a.png", "data:image/png;base64,AA", "//example.org/a.png", "/etc/passwd", "../../../secret"] { #expect(at(s) == nil, "\(s)") }
}

private let chapter = """
<html><head><title>One</title><link rel="stylesheet" type="text/css" href="../css/book.css"/><link rel="next" href="ch2.xhtml"/></head>
<body><p>A &lt;img src="no.png"&gt; in words. <img alt="a > b" src='../img/fig%201.png'/></p>
<svg xmlns:xlink="http://www.w3.org/1999/xlink"><image xlink:href="../img/plate.svg" width="4"/></svg>
<img src="../img/fig%201.png"/><img src="https://example.org/far.png"/></body></html>
"""

@Test func theFilesAChapterUses() {
    #expect(BookFiles.files(of: chapter, chapter: "OEBPS/text/ch1.xhtml") == ["OEBPS/css/book.css", "OEBPS/img/fig 1.png", "OEBPS/img/plate.svg"])
    #expect(BookFiles.files(of: "<p>none</p> <img src=\"half", chapter: "a.xhtml").isEmpty)
}

@Test func aChapterWithItsFilesInIt() {
    let kept = ["OEBPS/css/book.css": Data("p { color: red; background: url(x.png) } </style><b>".utf8), "OEBPS/img/fig 1.png": Data([1, 2, 3])]
    let out = BookFiles.filled(chapter, chapter: "OEBPS/text/ch1.xhtml") { kept[$0] }
    #expect(out.contains("<style>/*<![CDATA[*/p { color: red; background: none } <\\/style><b>/*]]>*/</style>"))
    #expect(!out.contains("book.css") && out.contains("href=\"ch2.xhtml\""))
    #expect(out.components(separatedBy: "data:image/png;base64,AQID").count == 3)
    // What isn't here keeps its address, and so does what would be too much.
    #expect(out.contains("xlink:href=\"../img/plate.svg\"") && out.contains("https://example.org/far.png") && out.contains("&lt;img src=\"no.png\"&gt;"))
    #expect(BookFiles.filled(chapter, chapter: "OEBPS/text/ch1.xhtml", limit: 2) { kept[$0] } == chapter)
}

@Test func whereALinkInABookLeads() {
    let chapters = ["OEBPS/ch1.xhtml", "OEBPS/ch%202.xhtml", "t/x/one.xhtml"]
    func at(_ s: String) -> (Int, String?)? { BookFiles.target("https://api.example.org/api/documents/5/epub/" + s, chapters: chapters).map { ($0.chapter, $0.anchor) } }
    #expect(at("OEBPS/ch1.xhtml#s%C3%A9c")! == (0, "séc"))
    #expect(at("t/pass.word/OEBPS/ch1.xhtml")! == (0, nil))
    #expect(at("OEBPS/ch%202.xhtml#")! == (1, nil))
    #expect(at("t/x/one.xhtml")! == (2, nil))
    #expect(at("OEBPS/notes.html") == nil)
    #expect(BookFiles.target("https://example.org/", chapters: chapters) == nil)
}
