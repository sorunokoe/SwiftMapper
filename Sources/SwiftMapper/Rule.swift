/// One small, named mapping step: an `input` in, a `body` out.
///
/// `Rule` mirrors SwiftUI's `View`: a single computed `body`, no combinators,
/// no environment. Collaborators a rule needs are stored properties, injected
/// through its initializer like any other dependency.
///
/// ```swift
/// struct TournamentTypeRule: Rule {
///     let input: DomainTournamentType
///
///     var body: TournamentType {
///         switch input {
///         case .bullsEye: .bullsEye
///         case .puttPutt: .puttPutt
///         }
///     }
/// }
///
/// let type = TournamentTypeRule(input: domain.type).execute()
/// ```
///
/// `body` is a ``RuleBuilder``, so it can return a child rule directly, and
/// so can every field closure of a `@Mapper` initializer. Outside those
/// places, call ``execute()``.
public protocol Rule<Input, Output> {
    associatedtype Input
    associatedtype Output

    /// The value this rule maps from.
    var input: Input { get }

    /// The mapped result. Prefer ``execute()`` when reading it from outside a rule.
    @RuleBuilder<Output>
    var body: Output { get }
}

public extension Rule {
    /// Runs the rule and returns its output.
    @inlinable
    func execute() -> Output {
        body
    }

    /// Runs the rule and feeds its output into the next rule:
    ///
    /// ```swift
    /// PlayerPositionRule(input: info) { position in
    ///     PositionLabelRule(input: position)
    /// }
    /// ```
    @inlinable
    func callAsFunction<Next: Rule>(_ next: (Output) throws -> Next) rethrows -> Next.Output {
        try next(execute()).execute()
    }

    /// Runs the rule and feeds its output into a plain expression:
    ///
    /// ```swift
    /// DateRangeRule(input: event.status) { dateRange in
    ///     .subtitle(label: dateRange)
    /// }
    /// ```
    @inlinable
    func callAsFunction<Result>(_ next: (Output) throws -> Result) rethrows -> Result {
        try next(execute())
    }
}
