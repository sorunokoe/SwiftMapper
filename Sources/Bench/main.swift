import Foundation
import SwiftMapper

// Cross-module microbenchmark: rules and a @Mapper type defined here, the
// library in another module. Run with `swift run -c release Bench`.

struct Raw {
    let first: String
    let last: String
    let score: Int
}

@Mapper
struct Card {
    let title: String
    let initials: String
    let badge: Badge?
}

enum Badge: Equatable {
    case gold, silver
}

struct InitialsRule: Rule {
    let input: Raw
    var body: String { String(input.first.prefix(1)) + String(input.last.prefix(1)) }
}

struct BadgeRule: Rule {
    let input: Int
    var body: Badge? {
        if input > 90 { .gold } else if input > 70 { .silver } else { nil }
    }
}

struct CardRule: Rule {
    let input: Raw
    var body: Card {
        Card(
            title: { input.first },
            initials: { InitialsRule(input: input) },
            badge: { BadgeRule(input: input.score) }
        )
    }
}

struct HandWritten {
    static func card(_ raw: Raw) -> Card {
        let initials = String(raw.first.prefix(1)) + String(raw.last.prefix(1))
        let badge: Badge? = raw.score > 90 ? .gold : raw.score > 70 ? .silver : nil
        return Card(title: raw.first, initials: initials, badge: badge)
    }
}

let inputs = (0..<1024).map { Raw(first: "Name\($0)", last: "Last\($0)", score: $0 % 100) }
let rounds = 2_000

@inline(never)
func measure(_ name: String, _ make: (Raw) -> Card) {
    var sink = 0
    let start = DispatchTime.now().uptimeNanoseconds
    for _ in 0..<rounds {
        for raw in inputs {
            let card = make(raw)
            sink &+= card.initials.utf8.count &+ (card.badge == nil ? 0 : 1)
        }
    }
    let ns = Double(DispatchTime.now().uptimeNanoseconds - start) / Double(rounds * inputs.count)
    let rounded = (ns * 10).rounded() / 10
    let line = "\(name.padding(toLength: 22, withPad: " ", startingAt: 0)) \(rounded) ns/card  (\(sink))\n"
    FileHandle.standardOutput.write(Data(line.utf8))
}

measure("Hand-written") { HandWritten.card($0) }
measure("Rule + @Mapper") { CardRule(input: $0).execute() }
