import AemiLSP
import Testing

@Suite
struct SymbolKindTests {
    @Test func `maps LSP 3.17 symbol kind numbers to standard names`() {
        #expect(SymbolKind(rawValue: 1)?.name == "file")
        #expect(SymbolKind(rawValue: 5)?.name == "class")
        #expect(SymbolKind(rawValue: 6)?.name == "method")
        #expect(SymbolKind(rawValue: 12)?.name == "function")
        #expect(SymbolKind(rawValue: 23)?.name == "struct")
        #expect(SymbolKind(rawValue: 26)?.name == "typeParameter")
        #expect(SymbolKind.name(forRawValue: 10) == "enum")
        #expect(SymbolKind.name(forRawValue: 999) == "symbol")
    }
}
