// The README and GUIDE examples. If this stops compiling, update the docs.
import Foundation
import SwiftMapper

private enum FavoriteState { case loading }
private struct Tag { let name: String }
private struct DomainLocation { let name: String; let distance: Measurement<UnitLength>?; let types: [String] }

@Mapper
private struct LocationCard {
    let title: String
    let distance: String?
    let tags: [Tag]
    var favorite: FavoriteState = .loading
}

private struct DistanceRule: Rule {
    let input: Measurement<UnitLength>?
    var body: String? {
        if let input { input.formatted(.measurement(width: .abbreviated)) } else { nil }
    }
}

private struct TagRule: Rule {
    let input: String
    var body: Tag { Tag(name: input) }
}

private struct LocationCardRule: Rule {
    let input: DomainLocation
    var body: LocationCard {
        LocationCard(
            title: { input.name },
            distance: { DistanceRule(input: input.distance) },
            tags: { input.types.map(TagRule.init(input:)) }
        )
    }
}

private enum Row { case header, footer }
private struct HeaderRowRule: Rule { let input: Int; var body: Row { .header } }
private struct Rows: Rule {
    let input: Int
    var body: [Row] {
        HeaderRowRule(input: input)
        Row.footer
    }
}
private enum Subtitle { case subtitle(label: String) }
private struct DateRangeRule: Rule { let input: Int; var body: String { "\(input)" } }
private struct SubtitleRule: Rule {
    let input: Int
    var body: Subtitle { DateRangeRule(input: input) { range in .subtitle(label: range) } }
}
