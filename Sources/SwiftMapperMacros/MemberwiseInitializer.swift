import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxBuilder

/// The memberwise initializer Swift would synthesize, spelled out so that
/// `@Mapper` can mirror it: a struct gets no implicit memberwise init once
/// the macro adds one of its own.
enum MemberwiseInitializer {
    static func make(for declaration: some DeclGroupSyntax) throws -> InitializerDeclSyntax {
        let properties = try typedProperties(of: declaration)
        let access = accessLevel(of: declaration, properties: properties.map(\.property))

        return InitializerDeclSyntax(
            modifiers: DeclModifierListSyntax(access.map { [DeclModifierSyntax(name: .keyword($0))] } ?? []),
            signature: FunctionSignatureSyntax(parameterClause: FunctionParameterClauseSyntax {
                for (property, type) in properties {
                    FunctionParameterSyntax(
                        firstName: property.name,
                        type: type.escapingIfFunction,
                        defaultValue: property.defaultValue.map { InitializerClauseSyntax(value: $0) }
                    )
                }
            }),
            body: CodeBlockSyntax {
                for (property, _) in properties {
                    InfixOperatorExprSyntax(
                        leftOperand: MemberAccessExprSyntax(
                            base: DeclReferenceExprSyntax(baseName: .keyword(.self)),
                            name: property.name
                        ),
                        operator: AssignmentExprSyntax(),
                        rightOperand: DeclReferenceExprSyntax(baseName: property.name)
                    )
                }
            }
        )
    }

    /// Every stored property with its type, or the reasons one can't be derived.
    private static func typedProperties(
        of declaration: some DeclGroupSyntax
    ) throws -> [(property: StoredProperty, type: TypeSyntax)] {
        var diagnostics = propertyWrapperDiagnostics(in: declaration)
        let properties = StoredProperty.all(in: declaration).compactMap { property -> (StoredProperty, TypeSyntax)? in
            guard let type = property.type else {
                diagnostics.append(Diagnostic(
                    node: property.node,
                    message: MapperMessage.missingTypeAnnotation(property.name.text)
                ))
                return nil
            }
            return (property, type)
        }
        guard diagnostics.isEmpty else { throw MapperError(diagnostics) }
        return properties
    }

    /// Attributes on stored properties that aren't property wrappers.
    private static let nonWrapperAttributes: Set = [
        "available", "objc", "nonobjc", "MainActor", "usableFromInline", "preconcurrency",
    ]

    private static func propertyWrapperDiagnostics(in declaration: some DeclGroupSyntax) -> [Diagnostic] {
        declaration.memberBlock.members.flatMap { member -> [Diagnostic] in
            guard let variable = member.decl.as(VariableDeclSyntax.self),
                  !variable.modifiers.contains(where: { [.static, .class].contains($0.name.keyword) }),
                  variable.bindings.contains(where: \.isStored)
            else { return [] }
            return variable.attributes
                .filter { !nonWrapperAttributes.contains($0.attributeName ?? "") }
                .map { Diagnostic(node: $0, message: MapperMessage.propertyWrapper) }
        }
    }

    /// Same access as Swift's memberwise init, except that it can reach
    /// `public` (or `package`): the lowest access among the type and its
    /// stored properties, where no modifier means `internal`.
    private static func accessLevel(of declaration: some DeclGroupSyntax, properties: [StoredProperty]) -> Keyword? {
        let typeAccess: Keyword = switch declaration.modifiers.accessLevel {
        case .open, .public: .public
        case .package: .package
        default: .internal // a private type's members are already confined
        }
        let levels: [Keyword] = [.private, .fileprivate, .internal, .package, .public]
        let rank = { (level: Keyword?) in levels.firstIndex(of: level == .open ? .public : level ?? .internal) ?? 2 }
        let lowest = properties.map { rank($0.access) }.reduce(rank(typeAccess), min)
        return lowest == 2 ? nil : levels[lowest]
    }
}

struct StoredProperty {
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
            return properties(in: variable)
        }
    }

    private static func properties(in variable: VariableDeclSyntax) -> [StoredProperty] {
        let isLet = variable.bindingSpecifier.tokenKind == .keyword(.let)
        let accessLevel = variable.modifiers.accessLevel
        var sharedType: TypeSyntax?
        return variable.bindings.reversed().compactMap { binding -> StoredProperty? in
            // `let a, b: Int` shares the annotation; `var a = 0, b: Int` doesn't.
            sharedType = binding.typeAnnotation?.type
                ?? (binding.initializer.map(\.value.inferredType) ?? sharedType)
            guard binding.isStored,
                  let identifier = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier,
                  // An initialized `let` can never be set by an initializer.
                  !(isLet && binding.initializer != nil)
            else { return nil }

            // Like Swift's memberwise init, an optional `var` defaults to `nil`.
            let implicitNil = !isLet && sharedType?.isOptional == true
            return StoredProperty(
                name: identifier.trimmed,
                type: sharedType?.trimmed,
                defaultValue: binding.initializer?.value.trimmed ?? (implicitNil ? ExprSyntax(NilLiteralExprSyntax()) : nil),
                access: accessLevel,
                node: binding
            )
        }
        .reversed()
    }
}

extension PatternBindingSyntax {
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

extension ExprSyntax {
    /// The type of a default value, for the shapes whose type is spelled out
    /// in the expression: literals, `T(...)`, `T.init(...)`, `[T]()`,
    /// `T.member` and `T.member(...)`. These are the forms SwiftFormat's
    /// `propertyTypes` rule produces from `let x: T = .member`.
    var inferredType: TypeSyntax? {
        if `is`(StringLiteralExprSyntax.self) { return "String" }
        if `is`(BooleanLiteralExprSyntax.self) { return "Bool" }
        if let literal = numericLiteral { return literal }
        if let call = self.as(FunctionCallExprSyntax.self) {
            return call.calledExpression.typeOfCallee
        }
        if let member = self.as(MemberAccessExprSyntax.self) {
            return member.staticMemberBase
        }
        return nil
    }

    private var numericLiteral: TypeSyntax? {
        let operand = self.as(PrefixOperatorExprSyntax.self).flatMap { prefix in
            prefix.operator.text == "-" ? prefix.expression : nil
        } ?? self
        if operand.is(IntegerLiteralExprSyntax.self) { return "Int" }
        if operand.is(FloatLiteralExprSyntax.self) { return "Double" }
        return nil
    }

    /// `T` in `T(...)`, `T.init(...)`, `T.member(...)`.
    private var typeOfCallee: TypeSyntax? {
        if let member = self.as(MemberAccessExprSyntax.self) {
            return member.staticMemberBase
        }
        return asTypeName
    }

    /// The expression read as a type name: `Name`, `Outer.Inner`,
    /// `Name<Arg>`, `[Element]`, `[Key: Value]`. Types are capitalized;
    /// anything else (`makeName()`, `value.copy()`) isn't inferred.
    var asTypeName: TypeSyntax? {
        if let reference = self.as(DeclReferenceExprSyntax.self) {
            return reference.baseName.text.first?.isUppercase == true ? TypeSyntax(IdentifierTypeSyntax(name: reference.baseName.trimmed)) : nil
        }
        if let member = self.as(MemberAccessExprSyntax.self), member.declName.baseName.text.first?.isUppercase == true {
            return member.base?.asTypeName.map { _ in TypeSyntax("\(raw: trimmedDescription)") }
        }
        if let generic = self.as(GenericSpecializationExprSyntax.self) {
            return generic.expression.asTypeName.map { _ in TypeSyntax("\(raw: trimmedDescription)") }
        }
        if let array = self.as(ArrayExprSyntax.self), array.elements.count == 1,
           array.elements.first?.expression.asTypeName != nil {
            return TypeSyntax("\(raw: trimmedDescription)")
        }
        if let dictionary = self.as(DictionaryExprSyntax.self),
           case let .elements(elements) = dictionary.content, elements.count == 1,
           let element = elements.first, element.key.asTypeName != nil, element.value.asTypeName != nil {
            return TypeSyntax("\(raw: trimmedDescription)")
        }
        return nil
    }
}

private extension MemberAccessExprSyntax {
    /// `T` in `T.member` / `T.init`, when `T` reads as a type.
    var staticMemberBase: TypeSyntax? {
        let name = declName.baseName
        guard name.tokenKind == .keyword(.`init`) || name.text.first?.isUppercase == false else { return nil }
        return base?.asTypeName
    }
}

private extension TypeSyntax {
    /// A closure stored in a property escapes, so its memberwise parameter is
    /// `@escaping`, as in Swift's own memberwise initializer. Optional
    /// closures already escape. A typealias for a function type can't be
    /// recognized from syntax: write the initializer for those.
    var escapingIfFunction: TypeSyntax {
        guard isFunction else { return self }
        let escaping = AttributeSyntax(attributeName: IdentifierTypeSyntax(name: "escaping"), trailingTrivia: .space)
        if let attributed = self.as(AttributedTypeSyntax.self) {
            return TypeSyntax(attributed.with(\.attributes, [.attribute(escaping)] + attributed.attributes))
        }
        return TypeSyntax(AttributedTypeSyntax(specifiers: [], attributes: [.attribute(escaping)], baseType: self))
    }

    var isFunction: Bool {
        if `is`(FunctionTypeSyntax.self) { return true }
        if let attributed = self.as(AttributedTypeSyntax.self) { return attributed.baseType.isFunction }
        if let tuple = self.as(TupleTypeSyntax.self), tuple.elements.count == 1, let element = tuple.elements.first {
            return element.type.isFunction
        }
        return false
    }
}
