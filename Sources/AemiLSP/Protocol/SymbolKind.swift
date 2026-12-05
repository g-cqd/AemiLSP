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

    /// Lower-camel LSP kind name (`"class"`, `"method"`, `"typeParameter"`, …).
    public var name: String {
        switch self {
            case .file: "file"
            case .module: "module"
            case .namespace: "namespace"
            case .package: "package"
            case .class: "class"
            case .method: "method"
            case .property: "property"
            case .field: "field"
            case .constructor: "constructor"
            case .enum: "enum"
            case .interface: "interface"
            case .function: "function"
            case .variable: "variable"
            case .constant: "constant"
            case .string: "string"
            case .number: "number"
            case .boolean: "boolean"
            case .array: "array"
            case .object: "object"
            case .key: "key"
            case .null: "null"
            case .enumMember: "enumMember"
            case .struct: "struct"
            case .event: "event"
            case .operator: "operator"
            case .typeParameter: "typeParameter"
        }
    }

    /// Resolves a raw LSP kind integer to its name, or `"symbol"` when unrecognized.
    public static func name(forRawValue value: Int) -> String {
        SymbolKind(rawValue: value)?.name ?? "symbol"
    }
}
