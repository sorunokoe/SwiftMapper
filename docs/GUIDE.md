# Guide

## What `@Mapper` generates

```swift
@Mapper
public struct Address {
    public let street: String
    public var zone: Zone?
}
```

expands to:

```swift
public struct Address {
    public let street: String
    public var zone: Zone?

    // Only when the struct declares no initializer of its own.
    public init(street: String, zone: Zone? = nil) {
        self.street = street
        self.zone = zone
    }

    public init(
        @SwiftMapper.RuleBuilder<String> street: () -> String,
        @SwiftMapper.RuleBuilder<Zone?> zone: () -> Zone? = { nil }
    ) {
        self.init(street: street(), zone: zone())
    }
}
```

That's all. Each field closure is a separate argument with its own result
builder, so fields type-check independently and wide types stay fast to
compile (the test suite has a 35-field call).

### Which initializer is mirrored

1. The only initializer, if there is one.
2. The one marked `@MapperCanonical`.
3. The one whose labels match the stored property names (so a hand-written
   `init(from decoder:)` next to it is ignored).
4. If the type is a struct with no initializers, the derived memberwise one.

### What is mirrored

| From the canonical initializer | In the generated one                         |
|--------------------------------|----------------------------------------------|
| access level, `nonisolated`    | same                                         |
| attributes (`@MainActor`, …)   | same, minus `@MapperCanonical` and `@objc`   |
| generic parameters, `where`    | same                                         |
| `async`, `throws`, `throws(E)` | same; field closures may throw if it throws  |
| `rethrows`                     | `throws` (closure types can't `rethrow`)     |
| `init?` / `init!`              | same                                         |
| default values                 | `= { default }`, unless *every* field has one, since then `T()` would match both initializers |
| `line: UInt = #line` (`#fileID`, …) | a plain parameter with the same default, so it records the caller |
| `_ value: T`                   | `_ value: () -> T`                           |
| `consuming`, `@escaping`, …    | dropped from the field type                  |
| classes                        | `convenience init`                           |

The derived memberwise initializer follows Swift's rules (initialized `let`s
are skipped; `var`s keep their default; optional `var`s default to `nil`;
closure properties are `@escaping`; `private(set)` doesn't lower access). A closure type hidden behind a
typealias can't be seen by a macro, so such types need a hand-written
initializer.

Code inside a file-scope macro argument, such as a `#Preview` body, can't
see any macro-generated initializer, derived or mapper. The error reads
"cannot be constructed because it has no accessible initializers". This is
by design: [SE-0389](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0389-attached-macros.md#visibility-of-names-used-and-introduced-by-macros)
hides macro-generated names from macro arguments, so that expansion order
can't change what a program means. A function outside the macro works:

```swift
private func sampleAddress() -> Address { Address(street: "1 Main St", city: "Springfield") }

#Preview { AddressView(address: sampleAddress()) }
```

Types that previews construct directly should keep their hand-written
initializer.
There is one deliberate difference: when the type and every stored property
are `public`, the initializer is `public` too, because mapping into a type
from another module is the usual case. Otherwise it takes the lowest of
those access levels, as in Swift.

A macro sees syntax, not types, so an unannotated `var` needs its type
spelled in its default value. Literals, `T(...)`, `T.init(...)`, `[T]()`,
`[K: V]()`, `T.member` and `T.member(...)` all work. That covers what
SwiftFormat's `--property-types inferred` writes:

```swift
var title = ""                    // String
var mode = Mode.auto              // Mode
var history = [Mode]()            // [Mode]
var timeout: TimeInterval = Defaults.timeout   // annotate anything else
```

`T.member` is read as `T`. That holds for enum cases and `static let shared`,
but not for a member of another type (`Defaults.timeout`). Annotate those.

### Generic target types

When a generic type's parameters are inferred, a field that returns a rule
is ambiguous: `Key` could be the rule type itself. Spell the arguments:

```swift
Pair<String, Int>(key: { KeyRule(input: raw) }, values: { ... })
```

## `Rule` and `RuleBuilder`

`Rule` has one requirement besides `input`: `@RuleBuilder<Output> var body`.
`RuleBuilder` turns each expression into `Output`:

```swift
var body: String? {
    switch input {
    case let .shout(text): UppercaseRule(input: text)    // Rule  -> String?
    case .silence: nil                                   // value
    }
}

var body: [Row] {
    HeaderRowRule(input: input)       // one element per line
    DividerRowRule(input: input)
    Row.footer
}

var body: [Row] {
    input.items.map(RowRule.init(input:))    // [Rule] -> [Row]
}

var body: [Row] {
    for item in input.items where item.isVisible {
        RowRule(input: item)                 // one element per iteration
    }
}

var body: Badge? {
    if let score = input.score {             // no `else`: nil otherwise
        BadgeRule(input: score)
    }
}
```

A `for` loop or an `if` without `else` must be the only statement in an
array body: write `[header] + ...` rather than mixing it with element
lines. Supporting the mix (`buildPartialBlock`) makes every array body
about 12x slower to build, so it's left out on purpose.

Like every result builder, an explicit `return` turns it off for the whole
`body`. Then call `.execute()` on child rules yourself.

Chaining feeds one rule's output into the next expression without a `let`:

```swift
PositionRule(input: info) { position in
    PositionLabelRule(input: position)    // -> PositionLabelRule.Output
}

DateRangeRule(input: status) { range in
    .subtitle(label: range)               // -> a plain value
}
```

### Performance

A rule plus a generated initializer runs as fast as the same mapping
written by hand (`swift run -c release Bench`). Everything on the call
path is `@inlinable`, so this doesn't depend on the optimizer seeing
across module boundaries.

## Diagnostics

| Message | Fix |
|---|---|
| can only be attached to a struct, class, or actor | — |
| needs an initializer to mirror | classes and actors must declare one |
| can't tell which initializer to mirror | add `@MapperCanonical` (Fix-It offered) |
| only one initializer can be marked `@MapperCanonical` | remove one |
| doesn't support variadic / inout / opaque (`some`) parameters | use `[T]`, a return value, or a generic parameter |
| needs an initializer with at least one parameter | — |
| can't infer the type of `x` | annotate it (`var x: Int = makeX()`), or write an initializer |
| can't derive an initializer for property wrappers | write the initializer; `@Mapper` mirrors it |

## Migrating from 2.x

The builder-block initializer is replaced by the labeled one, which 2.x
already generated:

```swift
// 2.x
VenueDetails { Id, ImageUrl, PrimaryText, DetailTags, FavoriteState in
    Id { details.id }
    ImageUrl { ImageURLRule(input: details.logo) }
    PrimaryText { details.name }
    DetailTags { details.tags.map { TagRule(input: $0).execute() } }
    FavoriteState { .loading }
}

// 3.0
VenueDetails(
    id: { details.id },
    imageUrl: { ImageURLRule(input: details.logo) },
    primaryText: { details.name },
    detailTags: { details.tags.map(TagRule.init(input:)) },
    favoriteState: { .loading }    // or omit it, if the init has a default
)
```

| 2.x | 3.0 |
|---|---|
| `T { A, B in A { x }; B { y } }` | `T(a: { x }, b: { y })` |
| `Items(mapping: xs) { ItemRule(input: $0) }` | `items: { xs.map(ItemRule.init(input:)) }` |
| `Boxed()(rule)` | `rule.execute()` |
| a hand-written memberwise `init` | delete it, unless a `#Preview` builds the type directly |
| `T.Builder` | removed |
| generated init takes the *type's* access | it takes the mirrored *init's* access |
