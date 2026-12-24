import Foundation
import Testing
@testable import VaultKit
#if canImport(AppKit)
import AppKit
#endif

@Suite struct IconCatalogTests {
    @Test func everySymbolIsOfferedOnceWithItsWords() {
        let names = IconCatalog.symbols.map(\.name)
        #expect(names.count > 400)
        #expect(Set(names).count == names.count)
        #expect(IconCatalog.symbols.allSatisfy { !$0.words.isEmpty })
        #expect(IconCatalog.symbolSections.allSatisfy { !$0.title.isEmpty && !$0.symbols.isEmpty })
        for name in [IconChoice.baseDefault.text, IconChoice.vaultDefault.text] {
            #expect(names.contains(name))
        }
    }

    @Test func emojiStartWithTheSuggestions() {
        #expect(IconCatalog.emojiSections.first?.emoji.map(\.emoji) == IconCatalog.suggestions)
        #expect(IconCatalog.emojiSections.count > 5)
        #expect(IconCatalog.emoji.contains { $0.emoji == "📚" && $0.words.contains("book") })
    }

    #if canImport(AppKit)
    /// A name Apple doesn't have would leave an empty cell in the pickers.
    @Test func appleHasEverySymbol() {
        let missing = IconCatalog.symbols.map(\.name).filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
        #expect(missing == [])
    }
    #endif
}
