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

// GUIDE: "Migrating from 2.x", with an ocean-sized type.
private struct LocatorImageStateRule: Rule { let input: String?; var body: String { input ?? "" } }
private struct DetailsTagRule: Rule { let input: String; var body: Tag { Tag(name: input) } }
private struct Details { let id = "1"; let logo: String? = nil; let name = "n"; let tags = ["a"]; let coaches = ["c"] }

@Mapper
private struct LocatorDetailsData {
    let id: String
    let imageUrl: String
    let primaryText: String
    let secondaryText: String?
    let distanceInMeters: Double?
    let detailTags: [Tag]
    let description: String?
    let detailsMode: Int
    let detailsListedItems: [Tag]
    let contact: String?
    let primaryButton: String?
    var secondaryButton: String = ""
    var favoriteState: FavoriteState = .loading
}

private func migrated(details: Details) -> LocatorDetailsData {
    LocatorDetailsData(
        id: { details.id },
        imageUrl: { LocatorImageStateRule(input: details.logo) },
        primaryText: { details.name },
        secondaryText: { nil },
        distanceInMeters: { 12 },
        detailTags: { details.tags.map(DetailsTagRule.init(input:)) },
        description: { LocatorImageStateRule(input: details.logo) },
        detailsMode: { 0 },
        detailsListedItems: { [DetailsTagRule(input: "x"), DetailsTagRule(input: "y")] },
        contact: { details.logo.map(LocatorImageStateRule.init(input:)) },
        primaryButton: {
            if details.coaches.isEmpty {
                nil
            } else {
                LocatorImageStateRule(input: details.name)
            }
        },
        favoriteState: { .loading }
    )
}
