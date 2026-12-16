import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxBuilder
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
                let memberwise = try MemberwiseInitializer(of: declaration)
                return [DeclSyntax(memberwise.decl), DeclSyntax(try mapperInit(mirroring: memberwise.decl, kind: kind))]
            }

            let canonical = try canonicalInitializer(among: initializers, in: declaration)
            return [DeclSyntax(try mapperInit(mirroring: canonical, kind: kind))]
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
    ) throws -> [DeclSyntax] {
        []
    }
}

// MARK: - Target

private enum TargetKind {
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

private func canonicalInitializer(
    among initializers: [InitializerDeclSyntax],
    in declaration: some DeclGroupSyntax
) throws -> InitializerDeclSyntax {
    guard initializers.count > 1 else {
        guard let only = initializers.first else {
            throw MapperError(.missingInitializer, at: declaration)
        }
        return only
    }

    let marked = initializers.filter(\.isMarkedCanonical)
    if marked.count > 1 {
        throw MapperError(marked.map { Diagnostic(node: $0, message: MapperMessage.multipleCanonicalInitializers) })
    }
    if let marked = marked.first {
        return marked
    }

    let storedNames = Set(StoredProperty.all(in: declaration).map(\.name.text))
    let memberwiseShaped = initializers.filter { Set($0.parameters.map(\.firstName.text)) == storedNames }
    if memberwiseShaped.count == 1 {
        return memberwiseShaped[0]
    }

    throw MapperError(initializers.map { initializer in
        Diagnostic(
            node: initializer,
            message: MapperMessage.ambiguousInitializers,
            fixIts: [FixIt(
                message: MapperFixIt.markCanonical,
                changes: [.replace(oldNode: Syntax(initializer), newNode: Syntax(initializer.markedCanonical))]
            )]
        )
    })
}

private extension InitializerDeclSyntax {
    var parameters: FunctionParameterListSyntax {
        signature.parameterClause.parameters
    }

    var isMarkedCanonical: Bool {
        attributes.contains { $0.attributeName == "MapperCanonical" }
    }

    var markedCanonical: InitializerDeclSyntax {
        let indentation = leadingTrivia.pieces.last.flatMap { piece -> Trivia? in
            if case .spaces = piece { return Trivia(pieces: [piece]) }
            if case .tabs = piece { return Trivia(pieces: [piece]) }
            return nil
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

private extension AttributeListSyntax.Element {
    /// The attribute's unqualified name (`MainActor` for `@Swift.MainActor`).
    var attributeName: String? {
        guard case let .attribute(attribute) = self else { return nil }
        if let member = attribute.attributeName.as(MemberTypeSyntax.self) {
            return member.name.text
        }
        return attribute.attributeName.as(IdentifierTypeSyntax.self)?.name.text
    }
}

// MARK: - Memberwise initializer for init-less structs

/// Attributes on a stored property that aren't property wrappers.
private let nonWrapperAttributes: Set<String> = ["available", "objc", "nonobjc", "MainActor", "usableFromInline", "preconcurrency"]

private struct StoredProperty {
    let name: TokenSyntax
    let type: TypeSyntax?
    let defaultValue: ExprSyntax?
    let access: Keyword?
    let node: PatternBindingSyntax

    /// Stored instance properties, in declaration order, the way Swift's
    /// memberwise initializer sees them. `let a, b: Int` shares one type.
    static func all(in declaration: some DeclGroupSyntax) -> [StoredProperty] {
        declaration.memberBlock.members.flatMap { member -> [StoredProperty] in
            guard let variable = member.decl.as(VariableDeclSyntax.self),
                  !variable.modifiers.contains(where: { [.static, .class, .lazy].contains($0.name.keyword) })
            else { return [] }

            let access = variable.modifiers.lazy.compactMap(\.name.keyword).first(where: \.isAccessLevel)
            var sharedType: TypeSyntax?
            return variable.bindings.reversed().compactMap { binding -> StoredProperty? in
                sharedType = binding.typeAnnotation?.type ?? (binding.initializer == nil ? sharedType : nil)
                guard binding.isStored, let name = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier else {
                    return nil
                }
                // An initialized `let` can never be set by an initializer.
                if variable.bindingSpecifier.tokenKind == .keyword(.let), binding.initializer != nil {
                    return nil
                }
                // Like Swift's memberwise init, an optional `var` defaults to `nil`.
                let implicitNil = variable.bindingSpecifier.tokenKind == .keyword(.var) && sharedType?.isOptional == true
                return StoredProperty(
                    name: name.trimmed,
                    type: sharedType?.trimmed,
                    defaultValue: binding.initializer?.value.trimmed ?? (implicitNil ? ExprSyntax(NilLiteralExprSyntax()) : nil),
                    access: access,
                    node: binding
                )
            }
            .reversed()
        }
    }
}

private struct MemberwiseInitializer {
    let decl: InitializerDeclSyntax

    init(of declaration: some DeclGroupSyntax) throws {
        let properties = StoredProperty.all(in: declaration)
        var diagnostics: [Diagnostic] = []

        for member in declaration.memberBlock.members {
            guard let variable = member.decl.as(VariableDeclSyntax.self),
                  !variable.modifiers.contains(where: { [.static, .class].contains($0.name.keyword) }),
                  variable.bindings.contains(where: \.isStored)
            else { continue }
            for attribute in variable.attributes where !nonWrapperAttributes.contains(attribute.attributeName ?? "") {
                diagnostics.append(Diagnostic(node: attribute, message: MapperMessage.propertyWrapper))
            }
        }
        for property in properties where property.type == nil {
            diagnostics.append(Diagnostic(node: property.node, message: MapperMessage.missingTypeAnnotation(property.name.text)))
        }
        guard diagnostics.isEmpty else { throw MapperError(diagnostics) }

        // Same access as Swift's memberwise init would have, except that a
        // `public` type gets a `public` initializer: mapping into a type from
        // another module is the common case.
        let propertyAccess = Set(properties.compactMap(\.access))
        let access: Keyword? = if propertyAccess.contains(.private) {
            .private
        } else if propertyAccess.contains(.fileprivate) {
            .fileprivate
        } else {
            switch declaration.modifiers.lazy.compactMap(\.name.keyword).first(where: \.isAccessLevel) {
            case .open, .public: .public
            case .package: .package
            default: nil
            }
        }

        decl = InitializerDeclSyntax(
            modifiers: DeclModifierListSyntax(access.map { [DeclModifierSyntax(name: .keyword($0))] } ?? []),
            signature: FunctionSignatureSyntax(parameterClause: FunctionParameterClauseSyntax {
                for property in properties {
                    FunctionParameterSyntax(
                        firstName: property.name,
                        type: property.type!,
                        defaultValue: property.defaultValue.map { InitializerClauseSyntax(value: $0) }
                    )
                }
            }),
            body: CodeBlockSyntax {
                for property in properties {
                    InfixOperatorExprSyntax(
                        leftOperand: MemberAccessExprSyntax(base: DeclReferenceExprSyntax(baseName: .keyword(.self)), name: property.name),
                        operator: AssignmentExprSyntax(),
                        rightOperand: DeclReferenceExprSyntax(baseName: property.name)
                    )
                }
            }
        )
    }
}

private extension PatternBindingSyntax {
    /// No accessors, or only observers (`willSet`/`didSet`).
    var isStored: Bool {
        switch accessorBlock?.accessors {
        case nil: true
        case .getter: false
        case let .accessors(accessors):
            accessors.allSatisfy { [.willSet, .didSet].contains($0.accessorSpecifier.keyword) }
        }
    }
}

// MARK: - The generated initializer

private struct Field {
    let label: TokenSyntax
    let name: TokenSyntax
    let type: TypeSyntax
    let defaultValue: ExprSyntax?
}

private func fields(of initializer: InitializerDeclSyntax) throws -> [Field] {
    var diagnostics: [Diagnostic] = []
    let fields = initializer.parameters.enumerated().compactMap { index, parameter -> Field? in
        if parameter.ellipsis != nil {
            diagnostics.append(Diagnostic(node: parameter, message: MapperMessage.unsupportedParameter("variadic")))
            return nil
        }
        if let attributed = parameter.type.as(AttributedTypeSyntax.self),
           attributed.specifiers.contains(where: { $0.trimmedDescription == "inout" })
        {
            diagnostics.append(Diagnostic(node: parameter, message: MapperMessage.unsupportedParameter("inout")))
            return nil
        }
        if parameter.type.is(SomeOrAnyTypeSyntax.self),
           parameter.type.as(SomeOrAnyTypeSyntax.self)?.someOrAnySpecifier.tokenKind == .keyword(.some)
        {
            diagnostics.append(Diagnostic(node: parameter, message: MapperMessage.unsupportedParameter("opaque ('some')")))
            return nil
        }
        let name = parameter.secondName ?? parameter.firstName
        return Field(
            label: parameter.firstName.trimmed,
            name: name.tokenKind == .wildcard ? .identifier("field\(index)") : name.trimmed,
            type: parameter.type.asValueType,
            defaultValue: parameter.defaultValue?.value.trimmed
        )
    }
    guard diagnostics.isEmpty else { throw MapperError(diagnostics) }
    guard !fields.isEmpty else { throw MapperError(.noFields, at: initializer) }
    return fields
}

/// ```swift
/// public init(
///     @SwiftMapper.RuleBuilder<String> street: () -> String,
///     @SwiftMapper.RuleBuilder<Zone?> zone: () -> Zone? = { nil }
/// ) {
///     self.init(street: street(), zone: zone())
/// }
/// ```
///
/// Field closures throw only when the mirrored initializer throws: a
/// `rethrows` initializer would count every defaulted closure as throwing.
private func mapperInit(mirroring canonical: InitializerDeclSyntax, kind: TargetKind) throws -> InitializerDeclSyntax {
    let fields = try fields(of: canonical)
    let effects = canonical.signature.effectSpecifiers
    let throwsClause = effects?.throwsClause
    let isAsync = effects?.asyncSpecifier != nil
    // If every field had a default, `T()` would match both initializers.
    let keepsDefaults = fields.contains { $0.defaultValue == nil }

    let parameters = FunctionParameterListSyntax {
        for field in fields {
            FunctionParameterSyntax(
                leadingTrivia: .newline,
                attributes: [.attribute(AttributeSyntax(
                    attributeName: MemberTypeSyntax(
                        baseType: IdentifierTypeSyntax(name: "SwiftMapper"),
                        name: "RuleBuilder",
                        genericArgumentClause: GenericArgumentClauseSyntax { GenericArgumentSyntax(argument: .type(field.type)) }
                    ),
                    trailingTrivia: .space
                ))],
                firstName: field.label,
                secondName: field.label.text == field.name.text ? nil : field.name,
                type: FunctionTypeSyntax(
                    parameters: [],
                    effectSpecifiers: throwsClause.map { TypeEffectSpecifiersSyntax(throwsClause: $0.trimmed) },
                    returnClause: ReturnClauseSyntax(type: field.type)
                ),
                defaultValue: keepsDefaults ? field.defaultValue.map { value in
                    InitializerClauseSyntax(value: ClosureExprSyntax(statements: [CodeBlockItemSyntax(item: .expr(value))]))
                } : nil
            )
        }
    }

    let call = FunctionCallExprSyntax(
        callee: MemberAccessExprSyntax(base: DeclReferenceExprSyntax(baseName: .keyword(.self)), declName: DeclReferenceExprSyntax(baseName: .keyword(.`init`)))
    ) {
        for field in fields {
            LabeledExprSyntax(
                label: field.label.tokenKind == .wildcard ? nil : field.label,
                colon: field.label.tokenKind == .wildcard ? nil : .colonToken(),
                expression: FunctionCallExprSyntax(callee: DeclReferenceExprSyntax(baseName: field.name))
            )
        }
    }
    var delegation = ExprSyntax(call)
    if isAsync { delegation = ExprSyntax(AwaitExprSyntax(expression: delegation)) }
    if throwsClause != nil { delegation = ExprSyntax(TryExprSyntax(expression: delegation)) }

    var modifiers = canonical.modifiers.filter { modifier in
        modifier.name.keyword.map { $0.isAccessLevel || $0 == .nonisolated } ?? false
    }
    if kind == .class {
        modifiers.append(DeclModifierSyntax(name: .keyword(.convenience)))
    }

    return InitializerDeclSyntax(
        attributes: canonical.attributes.filter { !["MapperCanonical", "objc", "nonobjc"].contains($0.attributeName) },
        modifiers: modifiers,
        optionalMark: canonical.optionalMark,
        genericParameterClause: canonical.genericParameterClause,
        signature: FunctionSignatureSyntax(
            parameterClause: FunctionParameterClauseSyntax(
                parameters: parameters,
                rightParen: .rightParenToken(leadingTrivia: .newline)
            ),
            effectSpecifiers: effects?.trimmed
        ),
        genericWhereClause: canonical.genericWhereClause,
        body: CodeBlockSyntax { delegation }
    )
}

private extension TypeSyntax {
    var isOptional: Bool {
        `is`(OptionalTypeSyntax.self) || `is`(ImplicitlyUnwrappedOptionalTypeSyntax.self)
    }

    /// The parameter's type as a plain value type: no `inout`/`consuming`/
    /// `sending` specifiers, no `@escaping`/`@autoclosure`. Type attributes
    /// such as `@MainActor` or `@Sendable` are kept.
    var asValueType: TypeSyntax {
        guard let attributed = self.as(AttributedTypeSyntax.self) else { return trimmed }
        let attributes = attributed.attributes.filter { !["escaping", "autoclosure"].contains($0.attributeName) }
        guard !attributes.isEmpty else { return attributed.baseType.trimmed }
        return TypeSyntax(attributed.with(\.specifiers, []).with(\.attributes, attributes)).trimmed
    }
}

private extension TokenSyntax {
    var keyword: Keyword? {
        if case let .keyword(keyword) = tokenKind { return keyword }
        return nil
    }
}

private extension Keyword {
    var isAccessLevel: Bool {
        [.private, .fileprivate, .internal, .package, .public, .open].contains(self)
    }
}

// MARK: - Diagnostics

private struct MapperError: Error {
    let diagnostics: [Diagnostic]

    init(_ diagnostics: [Diagnostic]) {
        self.diagnostics = diagnostics
    }

    init(_ message: MapperMessage, at node: some SyntaxProtocol) {
        diagnostics = [Diagnostic(node: node, message: message)]
    }
}

private enum MapperMessage: DiagnosticMessage {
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
            "@Mapper needs an explicit type for '\(name)', or an initializer"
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

private enum MapperFixIt: FixItMessage {
    case markCanonical

    var message: String { "Mark this initializer @MapperCanonical" }
    var fixItID: MessageID { MessageID(domain: "SwiftMapper", id: "markCanonical") }
}
