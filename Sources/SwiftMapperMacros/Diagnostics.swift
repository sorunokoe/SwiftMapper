import SwiftDiagnostics
import SwiftSyntax

struct MapperError: Error {
    let diagnostics: [Diagnostic]

    init(_ diagnostics: [Diagnostic]) {
        self.diagnostics = diagnostics
    }

    init(_ message: MapperMessage, at node: some SyntaxProtocol) {
        diagnostics = [Diagnostic(node: node, message: message)]
    }
}

enum MapperMessage: DiagnosticMessage {
    case unsupportedDeclaration
    case missingInitializer
    case ambiguousInitializers
    case multipleCanonicalInitializers
    case unsupportedParameter(String)
    case noFields
    case missingTypeAnnotation(String)
    case propertyWrapper

    var message: String {
        switch self {
        case .unsupportedDeclaration:
            "@Mapper can only be attached to a struct, class, or actor"
        case .missingInitializer:
            "@Mapper needs an initializer to mirror; classes and actors must declare one"
        case .ambiguousInitializers:
            "@Mapper can't tell which initializer to mirror; mark one with @MapperCanonical"
        case .multipleCanonicalInitializers:
            "Only one initializer can be marked @MapperCanonical"
        case let .unsupportedParameter(kind):
            "@Mapper doesn't support \(kind) parameters"
        case .noFields:
            "@Mapper needs an initializer with at least one parameter"
        case let .missingTypeAnnotation(name):
            "@Mapper can't infer the type of '\(name)'; annotate it, or write an initializer"
        case .propertyWrapper:
            "@Mapper can't derive an initializer for property wrappers; write one and @Mapper will mirror it"
        }
    }

    var diagnosticID: MessageID {
        let id = switch self {
        case .unsupportedDeclaration: "unsupportedDeclaration"
        case .missingInitializer: "missingInitializer"
        case .ambiguousInitializers: "ambiguousInitializers"
        case .multipleCanonicalInitializers: "multipleCanonicalInitializers"
        case .unsupportedParameter: "unsupportedParameter"
        case .noFields: "noFields"
        case .missingTypeAnnotation: "missingTypeAnnotation"
        case .propertyWrapper: "propertyWrapper"
        }
        return MessageID(domain: "SwiftMapper", id: id)
    }

    var severity: DiagnosticSeverity { .error }
}

enum MapperFixIt: FixItMessage {
    case markCanonical

    var message: String { "Mark this initializer @MapperCanonical" }
    var fixItID: MessageID { MessageID(domain: "SwiftMapper", id: "markCanonical") }
}
