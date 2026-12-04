import Testing
@testable import GlassBridgeKit

@Suite struct SpeechTextTests {
    @Test func stripsMarkdownAndReplacesLinks() {
        #expect(speakable("**Done** — see `foo` at https://x.y/z") == "Done — see foo at a link")
    }

    @Test func keepsLinkLabelOnly() {
        #expect(speakable("Read [the docs](https://example.com/a) now") == "Read the docs now")
    }

    @Test func removesLineStartHeadingAndQuoteMarkers() {
        #expect(speakable("# Title\n> quoted line") == "Title quoted line")
    }

    @Test func collapsesWhitespace() {
        #expect(speakable("one \n\n   two") == "one two")
    }
}
