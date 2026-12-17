import SwiftMapper
import Testing

private struct Upper: Rule {
    let input: String
    var body: String { input.uppercased() }
}

private struct Length: Rule {
    let input: String
    var body: Int { input.count }
}

/// A rule with an injected collaborator.
private struct Greeting: Rule {
    let input: String
    let salutation: () -> String
    var body: String { "\(salutation()) \(input)" }
}

/// Tail delegation to a child rule.
private struct Shout: Rule {
    let input: String
    var body: String { Upper(input: input) }
}

/// Each branch resolves on its own; `nil` promotes to Optional.
private struct Route: Rule {
    enum Kind { case shout(String), greet(String), silence }

    let input: Kind

    var body: String? {
        switch input {
        case let .shout(text): Upper(input: text)
        case let .greet(name): Greeting(input: name, salutation: { "Hi" })
        case .silence: nil
        }
    }
}

/// One array element per line.
private struct Stats: Rule {
    let input: String
    var body: [Int] {
        Length(input: input)
        Length(input: input + input)
        input.count * 3
    }
}

/// An array of rules resolves to an array of outputs.
private struct Lengths: Rule {
    let input: [String]
    var body: [Int] { input.map(Length.init(input:)) }
}

/// A `Rule?` resolves to `Output?`.
private struct FirstUpper: Rule {
    let input: [String]
    var body: String? { input.first.map(Upper.init(input:)) }
}

/// `if` without `else`: `nil` for an optional.
private struct Nickname: Rule {
    let input: String?
    var body: String? {
        if let input, !input.isEmpty { Upper(input: input) }
    }
}

/// `for` builds an array; `if` without `else` adds nothing when false.
private struct Initials: Rule {
    let input: [String]
    var body: [String] {
        for word in input where !word.isEmpty {
            Upper(input: String(word.prefix(1)))
        }
    }
}

private struct Badges: Rule {
    let input: Int
    var body: [String] {
        if input > 10 {
            "top"
            Upper(input: "ten")
        }
    }
}

/// Chaining one rule into the next, and into a plain value.
private struct ShoutLength: Rule {
    let input: String
    var body: Int { Upper(input: input) { Length(input: $0 + "!") } }
}

private struct Decorated: Rule {
    let input: String
    var body: String { Upper(input: input) { "<\($0)>" } }
}

/// `return` turns the builder off; plain Swift still works.
private struct Classic: Rule {
    let input: Int
    var body: String {
        guard input > 0 else { return "non-positive" }
        return input.isMultiple(of: 2) ? Upper(input: "even").execute() : "odd"
    }
}

@Suite("Rule")
struct RuleTests {
    @Test func execute() {
        #expect(Upper(input: "a").execute() == "A")
        #expect(Greeting(input: "Ada", salutation: { "Hello" }).execute() == "Hello Ada")
    }

    @Test func delegation() {
        #expect(Shout(input: "hey").execute() == "HEY")
    }

    @Test func branches() {
        #expect(Route(input: .shout("x")).execute() == "X")
        #expect(Route(input: .greet("Ada")).execute() == "Hi Ada")
        #expect(Route(input: .silence).execute() == nil)
    }

    @Test func arrays() {
        #expect(Stats(input: "ab").execute() == [2, 4, 6])
        #expect(Lengths(input: ["a", "bcd"]).execute() == [1, 3])
    }

    @Test func ifWithoutElseAndFor() {
        #expect(Nickname(input: "ada").execute() == "ADA")
        #expect(Nickname(input: "").execute() == nil)
        #expect(Nickname(input: nil).execute() == nil)
        #expect(Initials(input: ["ada", "", "lovelace"]).execute() == ["A", "L"])
        #expect(Badges(input: 11).execute() == ["top", "TEN"])
        #expect(Badges(input: 1).execute() == [])
    }

    @Test func optionalRule() {
        #expect(FirstUpper(input: ["a"]).execute() == "A")
        #expect(FirstUpper(input: []).execute() == nil)
    }

    @Test func chaining() throws {
        #expect(ShoutLength(input: "abc").execute() == 4)
        #expect(Decorated(input: "a").execute() == "<A>")

        struct Boom: Error {}
        #expect(throws: Boom.self) { try Upper(input: "a") { _ -> Int in throw Boom() } }
    }

    @Test func classicBodies() {
        #expect(Classic(input: 0).execute() == "non-positive")
        #expect(Classic(input: 2).execute() == "EVEN")
        #expect(Classic(input: 3).execute() == "odd")
    }
}
