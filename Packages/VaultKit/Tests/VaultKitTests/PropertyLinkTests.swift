import Foundation
import Testing
@testable import VaultKit

@Suite struct PropertyLinkTests {
    @Test func opensWebAndMailAddresses() {
        #expect(PropertyLink.url(for: "https://www.apple.com/mac")?.absoluteString == "https://www.apple.com/mac")
        #expect(PropertyLink.url(for: "  http://example.org ")?.absoluteString == "http://example.org")
        #expect(PropertyLink.url(for: "mailto:zak@example.com") != nil)
    }

    @Test func bareAddressesOpenOnHttps() {
        #expect(PropertyLink.url(for: "apple.com")?.absoluteString == "https://apple.com")
        #expect(PropertyLink.url(for: "github.com/zakblf/agate")?.absoluteString == "https://github.com/zakblf/agate")
        #expect(PropertyLink.label(for: "github.com/zakblf/agate") == "github.com")
    }

    @Test func showsTheSiteOrTheMailAddress() {
        #expect(PropertyLink.label(for: "https://www.apple.com/mac") == "apple.com")
        #expect(PropertyLink.label(for: "mailto:zak@example.com") == "zak@example.com")
    }

    @Test func leavesOtherTextAlone() {
        #expect(PropertyLink.url(for: "") == nil)
        #expect(PropertyLink.url(for: "not a link") == nil)
        #expect(PropertyLink.url(for: "file:///etc/passwd") == nil)
        #expect(PropertyLink.url(for: "javascript:alert(1)") == nil)
        #expect(PropertyLink.label(for: "plain") == "plain")
    }
}

@Suite struct FileBadgeTests {
    func item(_ name: String, kind: ItemKind) -> BaseItem {
        BaseItem(
            id: "B/\(name)", url: URL(fileURLWithPath: "/v/B/\(name)"), title: name, kind: kind,
            modified: Date(), created: Date(), tags: [], excerpt: "", properties: Frontmatter())
    }

    @Test func pdfsAndImagesShowTheirKind() {
        #expect(item("Scan.pdf", kind: .pdf).fileBadge == "PDF")
        #expect(item("Photo.png", kind: .image).fileBadge == "PNG")
        #expect(item("Photo.jpeg", kind: .image).fileBadge == "JPG")
        #expect(item("Photo.HEIC", kind: .image).fileBadge == "HEIC")
        #expect(item("Photo.webp.locked", kind: .image).fileBadge == "WEBP")
        #expect(item("Note.md", kind: .note).fileBadge == nil)
    }
}
