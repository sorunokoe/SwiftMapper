/// Resolves child rules into their output wherever a value is expected.
///
/// Applied to every `Rule.body` and to every field closure of a
/// `@Mapper`-generated initializer. Each line may be:
///
/// | Expression        | Expected type | Result                     |
/// |-------------------|---------------|----------------------------|
/// | a value           | `T`           | the value                  |
/// | a `Rule`          | `T` or `T?`   | `rule.execute()`           |
/// | a `Rule?`         | `T?`          | `rule?.execute()`          |
/// | an array of rules | `[T]`         | each rule, executed        |
///
/// `if`/`else` and `switch` work as long as every branch resolves to the
/// expected type. An `if` without `else` gives `nil` for an optional and no
/// elements for an array. When the expected type is an array, several lines
/// build it one element per line, and a `for` loop adds one element per
/// iteration (as the only statement in the closure).
///
/// Like any result builder, it is switched off by an explicit `return`. Use
/// ``Rule/execute()`` in that case.
@resultBuilder
public enum RuleBuilder<Output> {
    @inlinable
    public static func buildExpression(_ value: Output) -> Output {
        value
    }

    @inlinable
    public static func buildExpression<R: Rule>(_ rule: R) -> Output where R.Output == Output {
        rule.execute()
    }

    @inlinable
    public static func buildExpression<R: Rule>(_ rule: R) -> Output where Output == R.Output? {
        rule.execute()
    }

    @inlinable
    public static func buildExpression<R: Rule>(_ rule: R?) -> Output where Output == R.Output? {
        rule?.execute()
    }

    @inlinable
    public static func buildExpression<R: Rule>(_ rules: [R]) -> Output where Output == [R.Output] {
        rules.map { $0.execute() }
    }

    @inlinable
    public static func buildBlock(_ component: Output) -> Output {
        component
    }

    @inlinable
    public static func buildEither(first component: Output) -> Output {
        component
    }

    @inlinable
    public static func buildEither(second component: Output) -> Output {
        component
    }

    /// `if` without `else` in an optional: `nil` when the condition fails.
    @inlinable
    public static func buildOptional<Wrapped>(_ component: Output?) -> Output where Output == Wrapped? {
        component.flatMap(\.self)
    }
}

// MARK: - One array element per line

public extension RuleBuilder {
    @inlinable
    static func buildExpression<Element>(_ element: Element) -> Element where Output == [Element] {
        element
    }

    @inlinable
    static func buildExpression<R: Rule, Element>(_ rule: R) -> Element where Output == [Element], R.Output == Element {
        rule.execute()
    }

    @inlinable
    static func buildBlock<Element>(_ elements: Element...) -> [Element] where Output == [Element] {
        elements
    }

    /// `if` without `else`: no elements when the condition fails.
    @inlinable
    static func buildOptional<Element>(_ elements: [Element]?) -> [Element] where Output == [Element] {
        elements ?? []
    }

    /// `for`: the elements of every iteration, in order.
    @inlinable
    static func buildArray<Element>(_ iterations: [[Element]]) -> [Element] where Output == [Element] {
        iterations.flatMap(\.self)
    }
}
