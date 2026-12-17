import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxMacros

/// `@Mapper`: adds an initializer that takes one `@RuleBuilder` closure per
/// field and delegates to the type's canonical initializer.
public struct MapperMacro: MemberMacro {
    public static func expansion(
        of _: AttributeSyntax,
        providingMembersOf declaration: some DeclGroupSyntax,
        conformingTo _: [TypeSyntax],
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        do {
            let kind = try TargetKind(declaration)
            let initializers = declaration.memberBlock.members.compactMap { $0.decl.as(InitializerDeclSyntax.self) }

            if initializers.isEmpty, kind == .struct {
                let memberwise = try MemberwiseInitializer.make(for: declaration)
                return [DeclSyntax(memberwise), DeclSyntax(try MapperInitializer.make(mirroring: memberwise, kind: kind))]
            }

            let canonical = try canonicalInitializer(among: initializers, in: declaration)
            return [DeclSyntax(try MapperInitializer.make(mirroring: canonical, kind: kind))]
        } catch let error as MapperError {
            error.diagnostics.forEach(context.diagnose)
            return []
        }
    }
}

/// `@MapperCanonical`: a marker only. `@Mapper` reads it syntactically.
public struct MapperCanonicalMacro: PeerMacro {
    public static func expansion(
        of _: AttributeSyntax,
        providingPeersOf _: some DeclSyntaxProtocol,
        in _: some MacroExpansionContext
    ) -> [DeclSyntax] {
        []
    }
}

// MARK: - Target

enum TargetKind {
    case `struct`, `class`, actor

    init(_ declaration: some DeclGroupSyntax) throws {
        if declaration.is(StructDeclSyntax.self) {
            self = .struct
        } else if declaration.is(ClassDeclSyntax.self) {
            self = .class
        } else if declaration.is(ActorDeclSyntax.self) {
            self = .actor
        } else {
            throw MapperError(.unsupportedDeclaration, at: declaration)
        }
    }
}

// MARK: - Choosing the canonical initializer

/// The only initializer; else the one marked `@MapperCanonical`; else the one
/// whose labels are exactly the stored properties.
private func canonicalInitializer(
    among initializers: [InitializerDeclSyntax],
    in declaration: some DeclGroupSyntax
) throws -> InitializerDeclSyntax {
    if initializers.count == 1 {
        return initializers[0]
    }
    guard !initializers.isEmpty else {
        throw MapperError(.missingInitializer, at: declaration)
    }

    let marked = initializers.filter(\.isMarkedCanonical)
    if marked.count == 1 {
        return marked[0]
    }
    if marked.count > 1 {
        throw MapperError(marked.map { Diagnostic(node: $0, message: MapperMessage.multipleCanonicalInitializers) })
    }

    let storedNames = Set(StoredProperty.all(in: declaration).map(\.name.text))
    let memberwiseShaped = initializers.filter { Set($0.parameters.map(\.firstName.text)) == storedNames }
    if memberwiseShaped.count == 1 {
        return memberwiseShaped[0]
    }

    throw MapperError(initializers.map { initializer in
        let fixIt = FixIt(
            message: MapperFixIt.markCanonical,
            changes: [.replace(oldNode: Syntax(initializer), newNode: Syntax(initializer.markedCanonical))]
        )
        return Diagnostic(node: initializer, message: MapperMessage.ambiguousInitializers, fixIts: [fixIt])
    })
}

extension InitializerDeclSyntax {
    var parameters: FunctionParameterListSyntax {
        signature.parameterClause.parameters
    }
}

private extension InitializerDeclSyntax {
    var isMarkedCanonical: Bool {
        attributes.contains { $0.attributeName == "MapperCanonical" }
    }

    var markedCanonical: InitializerDeclSyntax {
        let indentation = leadingTrivia.pieces.last.flatMap { piece -> Trivia? in
            switch piece {
            case .spaces, .tabs: Trivia(pieces: [piece])
            default: nil
            }
        } ?? []
        let marker = AttributeSyntax(
            leadingTrivia: leadingTrivia,
            attributeName: IdentifierTypeSyntax(name: "MapperCanonical"),
            trailingTrivia: .newline
        )
        return with(\.leadingTrivia, indentation)
            .with(\.attributes, AttributeListSyntax([.attribute(marker)] + Array(attributes)))
    }
}

// MARK: - Syntax helpers

extension AttributeListSyntax.Element {
    /// The attribute's unqualified name (`MainActor` for `@Swift.MainActor`).
    var attributeName: String? {
        guard case let .attribute(attribute) = self else { return nil }
        if let member = attribute.attributeName.as(MemberTypeSyntax.self) {
            return member.name.text
        }
        return attribute.attributeName.as(IdentifierTypeSyntax.self)?.name.text
    }
}

extension TokenSyntax {
    var keyword: Keyword? {
        if case let .keyword(keyword) = tokenKind { return keyword }
        return nil
    }
}

extension DeclModifierListSyntax {
    /// `public` in `public private(set) var`: a setter restriction isn't the
    /// declaration's access level.
    var accessLevel: Keyword? {
        lazy.filter { $0.detail == nil }.compactMap(\.name.keyword).first(where: \.isAccessLevel)
    }
}

extension Keyword {
    var isAccessLevel: Bool {
        [.private, .fileprivate, .internal, .package, .public, .open].contains(self)
    }
}

extension TypeSyntax {
    var isOptional: Bool {
        `is`(OptionalTypeSyntax.self) || `is`(ImplicitlyUnwrappedOptionalTypeSyntax.self)
    }
}
