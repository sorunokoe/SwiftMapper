# SwiftMapper

[![CI](https://github.com/sorunokoe/SwiftMapper/actions/workflows/ci.yml/badge.svg)](https://github.com/sorunokoe/SwiftMapper/actions/workflows/ci.yml)
[![Swift Package Index](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fsorunokoe%2FSwiftMapper%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/sorunokoe/SwiftMapper)
[![Platform compatibility](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fsorunokoe%2FSwiftMapper%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/sorunokoe/SwiftMapper)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

```
"You’re not really writing precise instructions to solve the problem;
It’s more like you’re describing the problem in the language, 
and then it goes and solves it for you."
```

Mappers that read like the type they build, and compose small rules the
way SwiftUI composes views. Checked at compile time, free at runtime.

```swift
@Mapper
struct LocationCard {
    let title: String
    let distance: String?
    let tags: [Tag]
    var favorite: FavoriteState = .loading
}

struct LocationCardRule: Rule {
    let input: DomainLocation

    var body: LocationCard {
        LocationCard(
            title: { input.name },
            distance: { DistanceRule(input: input.distance) },     // a Rule, run for you
            tags: { input.types.map(TagRule.init(input:)) }        // [Rule] -> [Tag]
        )                                                          // favorite: default kept
    }
}

let card = LocationCardRule(input: location).execute()
```

## Install

```swift
.package(url: "https://github.com/sorunokoe/SwiftMapper.git", from: "3.0.0")
```

## `@Mapper`

Adds one initializer next to the type's own: same labels, same order, but
every field is a closure. Inside a field closure you can write:

| You write                          | Field type | You get                  |
|------------------------------------|------------|--------------------------|
| a value                            | `T`        | the value                |
| a `Rule`                           | `T` / `T?` | the rule's output        |
| an optional rule (`x.map(R.init)`) | `T?`       | its output, or `nil`     |
| an array of rules                  | `[T]`      | every rule's output      |
| `if` / `switch`                    | any        | whichever branch runs    |
| `if let x { ... }` (no `else`)     | `T?`       | its output, or `nil`     |
| `for x in xs { ... }`              | `[T]`      | one element per iteration|

If the struct has no initializer, `@Mapper` writes the memberwise one for
you (and makes it `public` when the type and its stored properties are). Default values carry over.
Classes, actors, generics, `throws`, `async`, and `init?` all work.

> [!NOTE]
> Code inside a macro argument, such as a `#Preview` body, can't see
> macro-generated initializers. That's by design ([SE-0389](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0389-attached-macros.md#visibility-of-names-used-and-introduced-by-macros)).
> If previews build a value, keep a hand-written initializer, or build the
> value in a function outside the `#Preview`.

## `Rule`

```swift
struct DistanceRule: Rule {
    let input: Double?

    var body: String? {
        if let input { "\(Int(input)) m" }    // no `else`: nil
    }
}
```

A `body` can return a child rule directly, or build an array one line at a
time. Chain one rule into the next with a trailing closure:

```swift
AddressRule(input: details.address) { address in
    ContactRule(input: .init(address: address, phone: details.phone))
}
```

Outside a `body` or field closure, call `.execute()`.

More in [docs/GUIDE.md](docs/GUIDE.md): what the macro generates, every
diagnostic, and migrating from 2.x.

## Non-goals

- No runtime combinators (`.map`, `.pullback`, …) on rules. Rules compose
  by calling each other, like views.
- No validation or error accumulation beyond what the compiler checks.
- No ambient dependencies: a rule's collaborators are stored properties.

## License

MIT, see [LICENSE](LICENSE).
