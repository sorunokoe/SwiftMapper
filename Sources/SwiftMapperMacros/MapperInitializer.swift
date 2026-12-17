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
/// A field defaulted to `#line`, `#fileID`, … stays a plain parameter with
/// the same default, so it still records the caller's location.
enum MapperInitializer {
    static func make(mirroring canonical: InitializerDeclSyntax, kind: TargetKind) throws -> InitializerDeclSyntax {
        let fields = try Field.all(in: canonical)
        let effects = canonical.signature.effectSpecifiers?.rethrowsAsThrows
        // If every field had a default, `T()` would match both initializers.
        let keepsDefaults = fields.contains { !$0.forwardsDefault && $0.defaultValue == nil }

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
        let secondName = field.label.text == field.name.text ? nil : field.name
        if field.forwardsDefault {
            return FunctionParameterSyntax(
                leadingTrivia: .newline,
                firstName: field.label,
                secondName: secondName,
                type: field.type,
                defaultValue: field.defaultValue.map { InitializerClauseSyntax(value: $0) }
            )
        }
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
            secondName: secondName,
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
                let reference = DeclReferenceExprSyntax(baseName: field.name)
                LabeledExprSyntax(
                    label: isLabeled ? field.label : nil,
                    colon: isLabeled ? .colonToken() : nil,
                    expression: field.forwardsDefault ? ExprSyntax(reference) : ExprSyntax(FunctionCallExprSyntax(callee: reference))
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

    /// Defaulted to `#line`, `#fileID`, …: forwarded as is, because inside a
    /// closure the literal would describe the generated code, not the caller.
    var forwardsDefault: Bool {
        guard let literal = defaultValue?.as(MacroExpansionExprSyntax.self)?.macroName.text else { return false }
        return ["line", "column", "file", "fileID", "filePath", "function", "dsohandle"].contains(literal)
    }

    static func all(in initializer: InitializerDeclSyntax) throws -> [Field] {
        var diagnostics: [Diagnostic] = []
        let takenNames = Set(initializer.parameters.map { ($0.secondName ?? $0.firstName).text })
        let result = initializer.parameters.enumerated().compactMap { index, parameter -> Field? in
            if let unsupported = parameter.unsupportedKind {
                diagnostics.append(Diagnostic(node: parameter, message: MapperMessage.unsupportedParameter(unsupported)))
                return nil
            }
            let internalName = parameter.secondName ?? parameter.firstName
            var fallbackName = "field\(index)"
            while takenNames.contains(fallbackName) {
                fallbackName = "_" + fallbackName
            }
            return Field(
                label: parameter.firstName.trimmed,
                name: internalName.tokenKind == .wildcard ? .identifier(fallbackName) : internalName.trimmed,
                type: parameter.type.asValueType,
                defaultValue: parameter.defaultValue?.value.trimmed
            )
        }
        guard diagnostics.isEmpty else { throw MapperError(diagnostics) }
        guard result.contains(where: { !$0.forwardsDefault }) else { throw MapperError(.noFields, at: initializer) }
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
        // `@autoclosure () -> T` is passed a `T`.
        if attributed.attributes.contains(where: { $0.attributeName == "autoclosure" }),
           let function = attributed.baseType.as(FunctionTypeSyntax.self) {
            return function.returnClause.type.asValueType
        }
        let attributes = attributed.attributes.filter { !["escaping", "autoclosure"].contains($0.attributeName) }
        guard !attributes.isEmpty else { return attributed.baseType.trimmed }
        return TypeSyntax(attributed.with(\.specifiers, []).with(\.attributes, attributes)).trimmed
    }
}

private extension FunctionEffectSpecifiersSyntax {
    /// `rethrows` belongs to declarations, not closure types: the generated
    /// initializer and its fields `throw` instead.
    var rethrowsAsThrows: FunctionEffectSpecifiersSyntax {
        guard let clause = throwsClause, clause.throwsSpecifier.tokenKind == .keyword(.rethrows) else { return self }
        return with(\.throwsClause, clause.with(\.throwsSpecifier, .keyword(.throws, trailingTrivia: clause.throwsSpecifier.trailingTrivia)))
    }
}
