/// LSP 3.17 `SymbolKind` values and human-readable names.
public enum SymbolKind: Int, Sendable, Hashable, Codable, CaseIterable {
    case file = 1
    case module = 2
    case namespace = 3
    case package = 4
    case `class` = 5
    case method = 6
    case property = 7
    case field = 8
    case constructor = 9
    case `enum` = 10
    case interface = 11
    case function = 12
    case variable = 13
    case constant = 14
    case string = 15
    case number = 16
    case boolean = 17
    case array = 18
    case object = 19
    case key = 20
    case null = 21
    case enumMember = 22
    case `struct` = 23
    case event = 24
    case `operator` = 25
    case typeParameter = 26

    private static let names = [
        "file", "module", "namespace", "package", "class", "method", "property", "field", "constructor", "enum",
        "interface", "function", "variable", "constant", "string", "number", "boolean", "array", "object", "key",
        "null", "enumMember", "struct", "event", "operator", "typeParameter"
    ]

    /// Lower-camel LSP kind name (`"class"`, `"method"`, `"typeParameter"`, …).
    public var name: String { Self.names[rawValue - 1] }

    /// Resolves a raw LSP kind integer to its name, or `"symbol"` when unrecognized.
    public static func name(forRawValue value: Int) -> String {
        SymbolKind(rawValue: value)?.name ?? "symbol"
    }
}
