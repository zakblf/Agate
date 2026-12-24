import Foundation
import Testing
@testable import VaultKit
#if canImport(AppKit)
import AppKit
#endif

@Suite struct IconCatalogTests {
    @Test func everySymbolIsOfferedOnceWithItsWords() {
        let names = IconCatalog.allSymbols.map(\.name)
        #expect(names.count > 400)
        #expect(Set(names).count == names.count)
        #expect(IconCatalog.allSymbols.allSatisfy { !$0.words.isEmpty })
        #expect(IconCatalog.symbolSections.allSatisfy { !$0.title.isEmpty && !$0.symbols.isEmpty })
        for name in [IconChoice.baseDefault.text, IconChoice.vaultDefault.text] {
            #expect(names.contains(name))
        }
    }

    @Test func emojiStartWithTheSuggestions() {
        #expect(IconCatalog.emojiSections.first?.emoji.map(\.emoji) == IconCatalog.suggestions)
        #expect(IconCatalog.emojiSections.count > 5)
    }

    @Test func aSearchFindsTheStartOfWords() {
        let sport = IconCatalog.symbols(matching: "Sport")
        #expect(sport.contains("dumbbell") && !sport.contains("bus"))
        #expect(IconCatalog.symbols(matching: "books.vertical") == ["books.vertical"])
        #expect(IconCatalog.symbols(matching: "electric car") == ["bolt.car", "ev.charger"])
        #expect(IconCatalog.symbols(matching: ".").isEmpty)
        #expect(IconCatalog.emoji(matching: "book").contains("📚"))
        #expect(IconCatalog.emoji(matching: "📚") == ["📚"])
    }

    #if canImport(AppKit)
    /// A name Apple doesn't have would leave an empty cell in the pickers.
    @Test func appleHasEverySymbol() {
        let missing = IconCatalog.allSymbols.map(\.name).filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
        #expect(missing == [])
    }
    #endif
}
