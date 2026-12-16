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
/// expected type. When the expected type is an array, several lines build it
/// one element per line.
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
}
