import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxBuilder

/// The initializer `@Mapper` adds:
///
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
enum MapperInitializer {
    static func make(mirroring canonical: InitializerDeclSyntax, kind: TargetKind) throws -> InitializerDeclSyntax {
        let fields = try Field.all(in: canonical)
        let effects = canonical.signature.effectSpecifiers
        // If every field had a default, `T()` would match both initializers.
        let keepsDefaults = fields.contains { $0.defaultValue == nil }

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
                    parameters: FunctionParameterListSyntax {
                        for field in fields {
                            parameter(for: field, throwsClause: effects?.throwsClause, keepsDefault: keepsDefaults)
                        }
                    },
                    rightParen: .rightParenToken(leadingTrivia: .newline)
                ),
                effectSpecifiers: effects?.trimmed
            ),
            genericWhereClause: canonical.genericWhereClause,
            body: CodeBlockSyntax { delegation(to: fields, effects: effects) }
        )
    }

    /// `@SwiftMapper.RuleBuilder<T> label name: () throws -> T = { default }`
    private static func parameter(
        for field: Field,
        throwsClause: ThrowsClauseSyntax?,
        keepsDefault: Bool
    ) -> FunctionParameterSyntax {
        let builder = AttributeSyntax(
            attributeName: MemberTypeSyntax(
                baseType: IdentifierTypeSyntax(name: "SwiftMapper"),
                name: "RuleBuilder",
                genericArgumentClause: GenericArgumentClauseSyntax { GenericArgumentSyntax(argument: .type(field.type)) }
            ),
            trailingTrivia: .space
        )
        let defaultValue = keepsDefault ? field.defaultValue.map { value in
            InitializerClauseSyntax(value: ClosureExprSyntax(statements: [CodeBlockItemSyntax(item: .expr(value))]))
        } : nil

        return FunctionParameterSyntax(
            leadingTrivia: .newline,
            attributes: [.attribute(builder)],
            firstName: field.label,
            secondName: field.label.text == field.name.text ? nil : field.name,
            type: FunctionTypeSyntax(
                parameters: [],
                effectSpecifiers: throwsClause.map { TypeEffectSpecifiersSyntax(throwsClause: $0.trimmed) },
                returnClause: ReturnClauseSyntax(type: field.type)
            ),
            defaultValue: defaultValue
        )
    }

    /// `try await self.init(label: name(), ...)`
    private static func delegation(to fields: [Field], effects: FunctionEffectSpecifiersSyntax?) -> ExprSyntax {
        let selfInit = MemberAccessExprSyntax(
            base: DeclReferenceExprSyntax(baseName: .keyword(.self)),
            declName: DeclReferenceExprSyntax(baseName: .keyword(.`init`))
        )
        var call = ExprSyntax(FunctionCallExprSyntax(callee: selfInit) {
            for field in fields {
                let isLabeled = field.label.tokenKind != .wildcard
                LabeledExprSyntax(
                    label: isLabeled ? field.label : nil,
                    colon: isLabeled ? .colonToken() : nil,
                    expression: FunctionCallExprSyntax(callee: DeclReferenceExprSyntax(baseName: field.name))
                )
            }
        })
        if effects?.asyncSpecifier != nil { call = ExprSyntax(AwaitExprSyntax(expression: call)) }
        if effects?.throwsClause != nil { call = ExprSyntax(TryExprSyntax(expression: call)) }
        return call
    }
}

/// One parameter of the mirrored initializer.
struct Field {
    let label: TokenSyntax
    let name: TokenSyntax
    let type: TypeSyntax
    let defaultValue: ExprSyntax?

    static func all(in initializer: InitializerDeclSyntax) throws -> [Field] {
        var diagnostics: [Diagnostic] = []
        let result = initializer.parameters.enumerated().compactMap { index, parameter -> Field? in
            if let unsupported = parameter.unsupportedKind {
                diagnostics.append(Diagnostic(node: parameter, message: MapperMessage.unsupportedParameter(unsupported)))
                return nil
            }
            let internalName = parameter.secondName ?? parameter.firstName
            return Field(
                label: parameter.firstName.trimmed,
                name: internalName.tokenKind == .wildcard ? .identifier("field\(index)") : internalName.trimmed,
                type: parameter.type.asValueType,
                defaultValue: parameter.defaultValue?.value.trimmed
            )
        }
        guard diagnostics.isEmpty else { throw MapperError(diagnostics) }
        guard !result.isEmpty else { throw MapperError(.noFields, at: initializer) }
        return result
    }
}

private extension FunctionParameterSyntax {
    /// Parameters a closure can't stand in for.
    var unsupportedKind: String? {
        if ellipsis != nil {
            return "variadic"
        }
        if let attributed = type.as(AttributedTypeSyntax.self),
           attributed.specifiers.contains(where: { $0.trimmedDescription == "inout" }) {
            return "inout"
        }
        if type.as(SomeOrAnyTypeSyntax.self)?.someOrAnySpecifier.tokenKind == .keyword(.some) {
            return "opaque ('some')"
        }
        return nil
    }
}

private extension TypeSyntax {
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
