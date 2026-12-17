import Foundation
import SwiftMapper
import Testing

// MARK: - Fixtures

private struct Upper: Rule {
    let input: String
    var body: String { input.uppercased() }
}

private struct Length: Rule {
    let input: String
    var body: Int { input.count }
}

/// No initializer: @Mapper derives the memberwise one.
@Mapper
private struct Person: Equatable {
    let first: String
    let last: String
    var nickname: String?
    let id = 7
}

/// A public type gets a public memberwise initializer.
@Mapper
public struct PublicModel: Equatable {
    public let name: String
    public var tags: [String] = []
}

/// `@autoclosure` fields produce the value itself.
@Mapper
private struct Deferred {
    let value: Int

    init(value: @autoclosure () -> Int) {
        self.value = value()
    }
}

/// `rethrows` becomes `throws`; a wildcard can't reuse a real name.
@Mapper
private struct Computed {
    let value: Int

    init(unused _: Int, field0: Int, make: () throws -> Int) rethrows {
        value = try make() + field0
    }
}

/// `#line` stays the caller's line.
@Mapper
private struct Located {
    let value: Int
    let line: UInt

    init(value: Int, line: UInt = #line) {
        self.value = value
        self.line = line
    }
}

/// Unannotated defaults, as SwiftFormat's `propertyTypes` rule writes them.
@Mapper
private struct Settings: Equatable {
    enum Mode: Equatable { case auto, manual(Int) }

    let owner: String
    var label = ""
    var volume = 0.5
    var mode = Mode.auto
    var history = [Mode]()
}

@Mapper
private struct Profile: Equatable {
    let id: UUID
    let name: String
    let state: State

    enum State: Equatable { case loading, loaded(String) }

    init(name: String, state: State = .loading) {
        id = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
        self.name = name
        self.state = state
    }
}

/// Hand-written `==` next to a member macro used to trip swiftlang/swift#70087.
@Mapper
private struct Tagged<Value: Equatable>: Equatable {
    let tag: String
    let value: Value

    init(tag: String, value: Value) {
        self.tag = tag
        self.value = value
    }

    static func == (lhs: Tagged, rhs: Tagged) -> Bool {
        lhs.tag == rhs.tag && lhs.value == rhs.value
    }
}

@Mapper
private struct Pair<Key, Value>: Equatable where Key: Hashable, Value: Equatable {
    let key: Key
    let values: [Value]
}

@Mapper
private struct Decoded: Equatable {
    let id: String
    let name: String

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    init(legacyID: Int) {
        self.init(id: "legacy-\(legacyID)", name: "")
    }
}

@Mapper
private struct Marked: Equatable {
    let value: String

    @MapperCanonical
    init(text value: String) {
        self.value = value
    }

    init(number: Int) {
        value = "\(number)"
    }
}

@Mapper
private final class Box {
    let value: Int

    init(value: Int) {
        self.value = value
    }
}

@Mapper
private actor Counter {
    let start: Int

    init(start: Int) {
        self.start = start
    }
}

@Mapper
private struct Validated: Equatable {
    struct Invalid: Error {}

    let email: String

    init(email: String) throws {
        guard email.contains("@") else { throw Invalid() }
        self.email = email
    }
}

@Mapper
private struct Failable: Equatable {
    let even: Int

    init?(even: Int) {
        guard even.isMultiple(of: 2) else { return nil }
        self.even = even
    }
}

@Mapper
private struct Unlabeled: Equatable {
    let value: Int
    let note: String

    init(_ value: Int, note: String) {
        self.value = value
        self.note = note
    }
}

@Mapper
private struct Ownership: Equatable {
    let value: String

    init(value: consuming String) {
        self.value = value
    }
}

@Mapper
private struct Callbacks {
    let onTap: @MainActor @Sendable () -> Void
    let transform: (Int) -> Int
    var onDone: (() -> Void)?
}

@Mapper
private struct Wide: Equatable {
    let f00: Int, f01: Int, f02: Int, f03: Int, f04: Int, f05: Int, f06: Int, f07: Int
    let f08: Int, f09: Int, f10: Int, f11: Int, f12: Int, f13: Int, f14: Int, f15: Int
    let f16: Int, f17: Int, f18: Int, f19: Int, f20: Int, f21: Int, f22: Int, f23: Int
    let f24: Int, f25: Int, f26: Int, f27: Int, f28: Int, f29: Int, f30: Int, f31: Int
    let f32: String?, f33: [Int], f34: String
}

// MARK: - Tests

@Suite("@Mapper")
struct MapperIntegrationTests {
    @Test("A struct without an initializer gets memberwise + mapper initializers")
    func memberwise() {
        let person = Person(first: { "ada" }, last: { Upper(input: "lovelace") }, nickname: { nil })
        #expect(person == Person(first: "ada", last: "LOVELACE", nickname: nil))
        #expect(person.id == 7)
    }

    @Test("A public type's derived initializers are public; defaults carry over")
    func publicMemberwise() {
        #expect(PublicModel(name: { "x" }) == PublicModel(name: "x", tags: []))
        #expect(PublicModel(name: { "x" }, tags: { ["a"] }).tags == ["a"])
    }

    @Test("rethrows initializers and wildcard names")
    func rethrowsAndWildcards() throws {
        #expect(try Computed(unused: { 0 }, field0: { 1 }, make: { { 41 } }).value == 42)
        #expect(Deferred(value: { 7 }).value == 7)
    }

    @Test("#line defaults record the caller")
    func callerLocation() {
        #expect(Located(value: { 1 }).line == UInt(#line))
    }

    @Test("Types spelled in unannotated defaults are inferred")
    func inferredTypes() {
        #expect(Settings(owner: { "a" }) == Settings(owner: "a", label: "", volume: 0.5, mode: .auto, history: []))
        #expect(Settings(owner: { "a" }, mode: { .manual(2) }).mode == .manual(2))
    }

    @Test("Defaults on the canonical initializer carry over")
    func defaults() {
        #expect(Profile(name: { "ada" }).state == .loading)
        #expect(Profile(name: { "ada" }, state: { .loaded("x") }).state == .loaded("x"))
    }

    @Test("Fields accept values, rules, optional rules, rule arrays, and branches")
    func fieldResolution() {
        let words = ["a", "bb"]
        let pair = Pair<String, Int>(key: { Upper(input: "k") }, values: { words.map(Length.init(input:)) })
        #expect(pair == Pair(key: "K", values: [1, 2]))

        let person = Person(
            first: { words.isEmpty ? "none" : words[0] },
            last: {
                if words.count > 1 {
                    Upper(input: words[1])
                } else {
                    "?"
                }
            },
            nickname: { words.first.map(Upper.init(input:)) }
        )
        #expect(person == Person(first: "a", last: "BB", nickname: "A"))
    }

    @Test("An Optional field accepts a non-optional rule")
    func optionalFromRule() {
        #expect(Person(first: { "" }, last: { "" }, nickname: { Upper(input: "n") }).nickname == "N")
    }

    @Test("Generic types, hand-written ==, and where clauses")
    func generics() {
        #expect(Tagged(tag: { "t" }, value: { Length(input: "abc") }) == Tagged(tag: "t", value: 3))
    }

    @Test("Picks the memberwise-shaped initializer, or the marked one")
    func canonicalChoice() {
        #expect(Decoded(id: { "1" }, name: { "n" }) == Decoded(id: "1", name: "n"))
        #expect(Marked(text: { Upper(input: "m") }).value == "M")
    }

    @Test("Classes and actors")
    func referenceTypes() async {
        #expect(Box(value: { 3 }).value == 3)
        #expect(Counter(start: { 4 }).start == 4)
    }

    @Test("throws and init? are mirrored; fields may throw when the initializer does")
    func effects() throws {
        #expect(try Validated(email: { "a@b" }).email == "a@b")
        #expect(throws: Validated.Invalid.self) { try Validated(email: { "nope" }) }
        #expect(Failable(even: { 2 })?.even == 2)
        #expect(Failable(even: { 3 }) == nil)

        struct Boom: Error {}
        func parse(_: String) throws -> String { throw Boom() }
        #expect(throws: Boom.self) { try Validated(email: { try parse("x") }) }
    }

    @Test("Unlabeled parameters, ownership, and function-typed fields")
    func parameterShapes() {
        #expect(Unlabeled({ 1 }, note: { "n" }) == Unlabeled(1, note: "n"))
        #expect(Ownership(value: { "v" }).value == "v")
        #expect(Callbacks(onTap: { {} }, transform: { { $0 * 2 } }).transform(2) == 4)
    }

    @Test("Wide types have no field limit")
    func wide() {
        let wide = Wide(
            f00: { 0 }, f01: { 1 }, f02: { 2 }, f03: { 3 }, f04: { 4 }, f05: { 5 }, f06: { 6 }, f07: { 7 },
            f08: { 8 }, f09: { 9 }, f10: { 10 }, f11: { 11 }, f12: { 12 }, f13: { 13 }, f14: { 14 }, f15: { 15 },
            f16: { 16 }, f17: { 17 }, f18: { 18 }, f19: { 19 }, f20: { 20 }, f21: { 21 }, f22: { 22 }, f23: { 23 },
            f24: { 24 }, f25: { 25 }, f26: { 26 }, f27: { 27 }, f28: { 28 }, f29: { 29 }, f30: { 30 }, f31: { 31 },
            f32: { Upper(input: "x") }, f33: { ["a"].map(Length.init(input:)) }, f34: { Upper(input: "y") }
        )
        #expect(wide.f31 == 31 && wide.f32 == "X" && wide.f33 == [1] && wide.f34 == "Y")
    }
}
