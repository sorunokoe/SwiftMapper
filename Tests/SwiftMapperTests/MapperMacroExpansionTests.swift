import SwiftSyntaxMacros
import SwiftSyntaxMacrosTestSupport
import XCTest

@testable import SwiftMapperMacros

final class MapperMacroExpansionTests: XCTestCase {
    private let macros: [String: Macro.Type] = [
        "Mapper": MapperMacro.self,
        "MapperCanonical": MapperCanonicalMacro.self,
    ]

    // MARK: - Expansion

    func testInitlessStructGetsMemberwiseAndMapperInits() {
        assertMacroExpansion(
            """
            @Mapper
            public struct Address {
                public let street: String
                public var zone: Zone?
                public var tags: [String] = []
                let id = UUID()
                static let shared = 1
                var computed: Int { 1 }
            }
            """,
            expandedSource: """
            public struct Address {
                public let street: String
                public var zone: Zone?
                public var tags: [String] = []
                let id = UUID()
                static let shared = 1
                var computed: Int { 1 }

                public init(street: String, zone: Zone? = nil, tags: [String] = []) {
                    self.street = street
                    self.zone = zone
                    self.tags = tags
                }

                public init(
                    @SwiftMapper.RuleBuilder<String> street: () -> String,
                    @SwiftMapper.RuleBuilder<Zone?> zone: () -> Zone? = {
                        nil
                    },
                    @SwiftMapper.RuleBuilder<[String]> tags: () -> [String] = {
                        []
                    }
                ) {
                    self.init(street: street(), zone: zone(), tags: tags())
                }
            }
            """,
            macros: macros
        )
    }

    func testInfersTypesSpelledInDefaultValues() {
        assertMacroExpansion(
            """
            @Mapper
            struct Card {
                let title: String
                var subtitle = ""
                var count = 0, offset = -1.5
                var isOn = false
                var state = State.loading
                var tint = Color.Named.accent
                var tags = [String]()
                var scores = [String: Int]()
                var date = Date(timeIntervalSince1970: 0)
                var box = Box<Int>.init()
                var tag = Tag.named("x")
            }
            """,
            expandedSource: """
            struct Card {
                let title: String
                var subtitle = ""
                var count = 0, offset = -1.5
                var isOn = false
                var state = State.loading
                var tint = Color.Named.accent
                var tags = [String]()
                var scores = [String: Int]()
                var date = Date(timeIntervalSince1970: 0)
                var box = Box<Int>.init()
                var tag = Tag.named("x")

                init(title: String, subtitle: String = "", count: Int = 0, offset: Double = -1.5, isOn: Bool = false, state: State = State.loading, tint: Color.Named = Color.Named.accent, tags: [String] = [String](), scores: [String: Int] = [String: Int](), date: Date = Date(timeIntervalSince1970: 0), box: Box<Int> = Box<Int>.init(), tag: Tag = Tag.named("x")) {
                    self.title = title
                    self.subtitle = subtitle
                    self.count = count
                    self.offset = offset
                    self.isOn = isOn
                    self.state = state
                    self.tint = tint
                    self.tags = tags
                    self.scores = scores
                    self.date = date
                    self.box = box
                    self.tag = tag
                }

                init(
                    @SwiftMapper.RuleBuilder<String> title: () -> String,
                    @SwiftMapper.RuleBuilder<String> subtitle: () -> String = {
                        ""
                    },
                    @SwiftMapper.RuleBuilder<Int> count: () -> Int = {
                        0
                    },
                    @SwiftMapper.RuleBuilder<Double> offset: () -> Double = {
                        -1.5
                    },
                    @SwiftMapper.RuleBuilder<Bool> isOn: () -> Bool = {
                        false
                    },
                    @SwiftMapper.RuleBuilder<State> state: () -> State = {
                        State.loading
                    },
                    @SwiftMapper.RuleBuilder<Color.Named> tint: () -> Color.Named = {
                        Color.Named.accent
                    },
                    @SwiftMapper.RuleBuilder<[String]> tags: () -> [String] = {
                        [String]()
                    },
                    @SwiftMapper.RuleBuilder<[String: Int]> scores: () -> [String: Int] = {
                        [String: Int]()
                    },
                    @SwiftMapper.RuleBuilder<Date> date: () -> Date = {
                        Date(timeIntervalSince1970: 0)
                    },
                    @SwiftMapper.RuleBuilder<Box<Int>> box: () -> Box<Int> = {
                        Box<Int>.init()
                    },
                    @SwiftMapper.RuleBuilder<Tag> tag: () -> Tag = {
                        Tag.named("x")
                    }
                ) {
                    self.init(title: title(), subtitle: subtitle(), count: count(), offset: offset(), isOn: isOn(), state: state(), tint: tint(), tags: tags(), scores: scores(), date: date(), box: box(), tag: tag())
                }
            }
            """,
            macros: macros
        )
    }

    func testDerivedClosureParametersEscape() {
        assertMacroExpansion(
            """
            @Mapper
            struct Row {
                let onTap: @MainActor () -> Void
                let format: ((Int) -> String)
                var onDone: (() -> Void)?
            }
            """,
            expandedSource: """
            struct Row {
                let onTap: @MainActor () -> Void
                let format: ((Int) -> String)
                var onDone: (() -> Void)?

                init(onTap: @escaping @MainActor () -> Void, format: @escaping ((Int) -> String), onDone: (() -> Void)? = nil) {
                    self.onTap = onTap
                    self.format = format
                    self.onDone = onDone
                }

                init(
                    @SwiftMapper.RuleBuilder<@MainActor () -> Void> onTap: () -> @MainActor () -> Void,
                    @SwiftMapper.RuleBuilder<((Int) -> String)> format: () -> ((Int) -> String),
                    @SwiftMapper.RuleBuilder<(() -> Void)?> onDone: () -> (() -> Void)? = {
                        nil
                    }
                ) {
                    self.init(onTap: onTap(), format: format(), onDone: onDone())
                }
            }
            """,
            macros: macros
        )
    }

    func testSetterRestrictionDoesNotLowerAccess() {
        assertMacroExpansion(
            """
            @Mapper
            public struct Counter {
                public private(set) var value: Int
                public fileprivate(set) var step: Int
            }
            """,
            expandedSource: """
            public struct Counter {
                public private(set) var value: Int
                public fileprivate(set) var step: Int

                public init(value: Int, step: Int) {
                    self.value = value
                    self.step = step
                }

                public init(
                    @SwiftMapper.RuleBuilder<Int> value: () -> Int,
                    @SwiftMapper.RuleBuilder<Int> step: () -> Int
                ) {
                    self.init(value: value(), step: step())
                }
            }
            """,
            macros: macros
        )
    }

    func testEdgeParameters() {
        assertMacroExpansion(
            """
            @Mapper
            struct Probe {
                init(unused _: Int, field0: Int, make: () throws -> Int, line: UInt = #line) rethrows {
                }
            }
            """,
            expandedSource: """
            struct Probe {
                init(unused _: Int, field0: Int, make: () throws -> Int, line: UInt = #line) rethrows {
                }

                init(
                    @SwiftMapper.RuleBuilder<Int> unused _field0: () throws -> Int,
                    @SwiftMapper.RuleBuilder<Int> field0: () throws -> Int,
                    @SwiftMapper.RuleBuilder<() throws -> Int> make: () throws -> () throws -> Int,
                    line: UInt = #line
                ) throws {
                    try self.init(unused: _field0(), field0: field0(), make: make(), line: line)
                }
            }
            """,
            macros: macros
        )
    }

    func testPrivatePropertyLowersDerivedAccess() {
        assertMacroExpansion(
            """
            @Mapper
            public struct Secret {
                private let value: Int
            }
            """,
            expandedSource: """
            public struct Secret {
                private let value: Int

                private init(value: Int) {
                    self.value = value
                }

                private init(
                    @SwiftMapper.RuleBuilder<Int> value: () -> Int
                ) {
                    self.init(value: value())
                }
            }
            """,
            macros: macros
        )
    }

    func testInternalPropertyKeepsDerivedInitInternal() {
        assertMacroExpansion(
            """
            @Mapper
            public struct Mixed {
                public let name: String
                let id: Int
            }
            """,
            expandedSource: """
            public struct Mixed {
                public let name: String
                let id: Int

                init(name: String, id: Int) {
                    self.name = name
                    self.id = id
                }

                init(
                    @SwiftMapper.RuleBuilder<String> name: () -> String,
                    @SwiftMapper.RuleBuilder<Int> id: () -> Int
                ) {
                    self.init(name: name(), id: id())
                }
            }
            """,
            macros: macros
        )
    }

    func testAutoclosureFieldProducesTheValue() {
        assertMacroExpansion(
            """
            @Mapper
            struct Lazy {
                init(value: @autoclosure @escaping () -> Int) {}
            }
            """,
            expandedSource: """
            struct Lazy {
                init(value: @autoclosure @escaping () -> Int) {}

                init(
                    @SwiftMapper.RuleBuilder<Int> value: () -> Int
                ) {
                    self.init(value: value())
                }
            }
            """,
            macros: macros
        )
    }

    func testUninferableValueDoesNotBorrowNextAnnotation() {
        assertMacroExpansion(
            """
            @Mapper
            struct S {
                var value = makeValue(), count: Int
            }
            """,
            expandedSource: """
            struct S {
                var value = makeValue(), count: Int
            }
            """,
            diagnostics: [
                DiagnosticSpec(
                    message: "@Mapper can't infer the type of 'value'; annotate it, or write an initializer",
                    line: 3, column: 9
                ),
            ],
            macros: macros
        )
    }

    func testAttributesOnComputedPropertiesAreFine() {
        assertMacroExpansion(
            """
            @Mapper
            struct Card {
                let title: String
                @ViewBuilder var content: some View { Text(title) }
            }
            """,
            expandedSource: """
            struct Card {
                let title: String
                @ViewBuilder var content: some View { Text(title) }

                init(title: String) {
                    self.title = title
                }

                init(
                    @SwiftMapper.RuleBuilder<String> title: () -> String
                ) {
                    self.init(title: title())
                }
            }
            """,
            macros: macros
        )
    }

    func testMirrorsInitializerAccessNotTypeAccess() {
        assertMacroExpansion(
            """
            @Mapper
            public struct Internal {
                public let value: Int
                init(value: Int) { self.value = value }
            }
            """,
            expandedSource: """
            public struct Internal {
                public let value: Int
                init(value: Int) { self.value = value }

                init(
                    @SwiftMapper.RuleBuilder<Int> value: () -> Int
                ) {
                    self.init(value: value())
                }
            }
            """,
            macros: macros
        )
    }

    func testMirrorsInitializerAccessDefaultsAndOwnership() {
        assertMacroExpansion(
            """
            @Mapper
            public struct Profile {
                public let name: String
                public let state: State

                public init(name: consuming String, state: State = .loading) {
                    self.name = name
                    self.state = state
                }
            }
            """,
            expandedSource: """
            public struct Profile {
                public let name: String
                public let state: State

                public init(name: consuming String, state: State = .loading) {
                    self.name = name
                    self.state = state
                }

                public init(
                    @SwiftMapper.RuleBuilder<String> name: () -> String,
                    @SwiftMapper.RuleBuilder<State> state: () -> State = {
                        .loading
                    }
                ) {
                    self.init(name: name(), state: state())
                }
            }
            """,
            macros: macros
        )
    }

    func testDropsDefaultsWhenEveryFieldHasOne() {
        assertMacroExpansion(
            """
            @Mapper
            struct Options {
                var verbose: Bool = false
            }
            """,
            expandedSource: """
            struct Options {
                var verbose: Bool = false

                init(verbose: Bool = false) {
                    self.verbose = verbose
                }

                init(
                    @SwiftMapper.RuleBuilder<Bool> verbose: () -> Bool
                ) {
                    self.init(verbose: verbose())
                }
            }
            """,
            macros: macros
        )
    }

    func testClassMirrorsGenericsEffectsAttributesAndUnlabeledParameters() {
        assertMacroExpansion(
            """
            @Mapper
            open class Box<T: Equatable> {
                let value: T

                @MainActor init<U>(_ value: T, using _: U) async throws where U: Sendable {
                    self.value = value
                }
            }
            """,
            expandedSource: """
            open class Box<T: Equatable> {
                let value: T

                @MainActor init<U>(_ value: T, using _: U) async throws where U: Sendable {
                    self.value = value
                }

                @MainActor convenience init<U>(
                    @SwiftMapper.RuleBuilder<T> _ value: () throws -> T,
                    @SwiftMapper.RuleBuilder<U> using field1: () throws -> U
                ) async throws where U: Sendable {
                    try await self.init(value(), using: field1())
                }
            }
            """,
            macros: macros
        )
    }

    func testActorWithFailableInitializer() {
        assertMacroExpansion(
            """
            @Mapper
            actor Counter {
                let start: Int
                init?(start: Int) { self.start = start }
            }
            """,
            expandedSource: """
            actor Counter {
                let start: Int
                init?(start: Int) { self.start = start }

                init?(
                    @SwiftMapper.RuleBuilder<Int> start: () -> Int
                ) {
                    self.init(start: start())
                }
            }
            """,
            macros: macros
        )
    }

    func testStripsParameterOnlyAttributesButKeepsTypeAttributes() {
        assertMacroExpansion(
            """
            @Mapper
            struct Callbacks {
                let onTap: @MainActor () -> Void
                init(onTap: @escaping @MainActor () -> Void) { self.onTap = onTap }
            }
            """,
            expandedSource: """
            struct Callbacks {
                let onTap: @MainActor () -> Void
                init(onTap: @escaping @MainActor () -> Void) { self.onTap = onTap }

                init(
                    @SwiftMapper.RuleBuilder<@MainActor () -> Void> onTap: () -> @MainActor () -> Void
                ) {
                    self.init(onTap: onTap())
                }
            }
            """,
            macros: macros
        )
    }

    func testPicksMemberwiseShapedInitializerAmongMany() {
        assertMacroExpansion(
            """
            @Mapper
            struct User {
                let id: Int
                init(id: Int) { self.id = id }
                init(from decoder: Decoder) throws { id = 0 }
            }
            """,
            expandedSource: """
            struct User {
                let id: Int
                init(id: Int) { self.id = id }
                init(from decoder: Decoder) throws { id = 0 }

                init(
                    @SwiftMapper.RuleBuilder<Int> id: () -> Int
                ) {
                    self.init(id: id())
                }
            }
            """,
            macros: macros
        )
    }

    func testPicksMarkedInitializerIncludingQualifiedSpelling() {
        assertMacroExpansion(
            """
            @Mapper
            struct User {
                let id: Int
                init(id: Int) { self.id = id }
                @SwiftMapper.MapperCanonical
                init(raw: Int) { id = raw }
            }
            """,
            expandedSource: """
            struct User {
                let id: Int
                init(id: Int) { self.id = id }
                @SwiftMapper.MapperCanonical
                init(raw: Int) { id = raw }

                init(
                    @SwiftMapper.RuleBuilder<Int> raw: () -> Int
                ) {
                    self.init(raw: raw())
                }
            }
            """,
            macros: macros
        )
    }

    // MARK: - Diagnostics

    func testRejectsEnum() {
        assertMacroExpansion(
            """
            @Mapper
            enum E {
                case a
            }
            """,
            expandedSource: """
            enum E {
                case a
            }
            """,
            diagnostics: [DiagnosticSpec(message: "@Mapper can only be attached to a struct, class, or actor", line: 1, column: 1)],
            macros: macros
        )
    }

    func testRequiresInitializerOnClass() {
        assertMacroExpansion(
            """
            @Mapper
            class C {
                let x: Int = 1
            }
            """,
            expandedSource: """
            class C {
                let x: Int = 1
            }
            """,
            diagnostics: [DiagnosticSpec(message: "@Mapper needs an initializer to mirror; classes and actors must declare one", line: 1, column: 1)],
            macros: macros
        )
    }

    func testAmbiguousInitializersOfferFixIt() {
        assertMacroExpansion(
            """
            @Mapper
            struct S {
                let x: Int
                init(a: Int) { x = a }
                init(b: Int) { x = b }
            }
            """,
            expandedSource: """
            struct S {
                let x: Int
                init(a: Int) { x = a }
                init(b: Int) { x = b }
            }
            """,
            diagnostics: [
                DiagnosticSpec(
                    message: "@Mapper can't tell which initializer to mirror; mark one with @MapperCanonical",
                    line: 4, column: 5,
                    fixIts: [FixItSpec(message: "Mark this initializer @MapperCanonical")]
                ),
                DiagnosticSpec(
                    message: "@Mapper can't tell which initializer to mirror; mark one with @MapperCanonical",
                    line: 5, column: 5,
                    fixIts: [FixItSpec(message: "Mark this initializer @MapperCanonical")]
                ),
            ],
            macros: macros
        )
    }

    func testRejectsTwoMarkedInitializers() {
        assertMacroExpansion(
            """
            @Mapper
            struct S {
                let x: Int
                @MapperCanonical init(a: Int) { x = a }
                @MapperCanonical init(b: Int) { x = b }
            }
            """,
            expandedSource: """
            struct S {
                let x: Int
                init(a: Int) { x = a }
                init(b: Int) { x = b }
            }
            """,
            diagnostics: [
                DiagnosticSpec(message: "Only one initializer can be marked @MapperCanonical", line: 4, column: 5),
                DiagnosticSpec(message: "Only one initializer can be marked @MapperCanonical", line: 5, column: 5),
            ],
            macros: macros
        )
    }

    func testRejectsUnsupportedParameters() {
        assertMacroExpansion(
            """
            @Mapper
            struct S {
                init(a: Int..., b: inout Int, c: some Equatable) {}
            }
            """,
            expandedSource: """
            struct S {
                init(a: Int..., b: inout Int, c: some Equatable) {}
            }
            """,
            diagnostics: [
                DiagnosticSpec(message: "@Mapper doesn't support variadic parameters", line: 3, column: 10),
                DiagnosticSpec(message: "@Mapper doesn't support inout parameters", line: 3, column: 21),
                DiagnosticSpec(message: "@Mapper doesn't support opaque ('some') parameters", line: 3, column: 35),
            ],
            macros: macros
        )
    }

    func testRejectsEmptyInitializer() {
        assertMacroExpansion(
            """
            @Mapper
            struct S {
                init() {}
            }
            """,
            expandedSource: """
            struct S {
                init() {}
            }
            """,
            diagnostics: [DiagnosticSpec(message: "@Mapper needs an initializer with at least one parameter", line: 3, column: 5)],
            macros: macros
        )
    }

    func testDerivedInitializerNeedsTypesAndNoWrappers() {
        assertMacroExpansion(
            """
            @Mapper
            struct S {
                var count = makeCount()
                @Clamped var level: Int
            }
            """,
            expandedSource: """
            struct S {
                var count = makeCount()
                @Clamped var level: Int
            }
            """,
            diagnostics: [
                DiagnosticSpec(
                    message: "@Mapper can't derive an initializer for property wrappers; write one and @Mapper will mirror it",
                    line: 4, column: 5
                ),
                DiagnosticSpec(
                    message: "@Mapper can't infer the type of 'count'; annotate it, or write an initializer",
                    line: 3, column: 9
                ),
            ],
            macros: macros
        )
    }
}
