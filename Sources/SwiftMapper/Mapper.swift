/// Adds a field-by-field initializer to a struct, class, or actor.
///
/// The generated initializer mirrors the type's own initializer: same
/// labels, order, access level, effects, and defaults. Each argument is a
/// small closure that is a ``RuleBuilder``, so a field can hold a plain
/// expression, a `Rule`, an array of rules, or an `if`/`switch`:
///
/// ```swift
/// @Mapper
/// struct Address {
///     let street: String
///     let city: String
///     let zone: Zone?
/// }
///
/// let address = Address(
///     street: { raw.line1 },
///     city: { raw.city.capitalized },
///     zone: { ZoneRule(input: raw.zip) }   // a Rule, executed for you
/// )
/// ```
///
/// A struct with no initializer gets one from its stored properties, exactly
/// like Swift's memberwise initializer. Otherwise the type's initializer is
/// used. When there are several, the memberwise-shaped one is picked, or the
/// one marked ``MapperCanonical()``.
@attached(member, names: named(init))
public macro Mapper() = #externalMacro(module: "SwiftMapperMacros", type: "MapperMacro")

/// Marks which initializer ``Mapper()`` should mirror when a type has
/// several and none of them is clearly the memberwise one.
@attached(peer)
public macro MapperCanonical() = #externalMacro(module: "SwiftMapperMacros", type: "MapperCanonicalMacro")
