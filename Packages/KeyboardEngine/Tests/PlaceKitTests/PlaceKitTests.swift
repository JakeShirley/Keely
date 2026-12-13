import PlaceKit
import TextEngine
import XCTest

final class PlaceIndexTests: XCTestCase {
    static let index = PlaceIndex.bundled()!

    func words(nearLatitude lat: Double, longitude lon: Double) -> [String] {
        Self.index.nearby(latitude: lat, longitude: lon).places.map(\.word)
    }

    func testNearbyRanksLocalPlacesAndExcludesFarOnes() {
        let seattleArea = words(nearLatitude: 47.61, longitude: -122.20) // Bellevue, WA
        for name in ["Snoqualmie", "Issaquah", "Puyallup", "Redmond", "Mukilteo"] {
            XCTAssertTrue(seattleArea.contains(name), name)
        }
        XCTAssertFalse(seattleArea.contains("Spokane"))
        XCTAssertLessThanOrEqual(seattleArea.count, 500)
        XCTAssertLessThan(seattleArea.firstIndex(of: "Issaquah")!, seattleArea.firstIndex(of: "Mukilteo")!,
                          "a bigger, closer town ranks first")

        XCTAssertFalse(words(nearLatitude: 25.76, longitude: -80.19).contains("Snoqualmie")) // Miami
    }

    func testWeightsAreNormalized() {
        let places = Self.index.nearby(latitude: 47.61, longitude: -122.20).places
        XCTAssertFalse(places.isEmpty)
        XCTAssertTrue(places.allSatisfy { (0 ... 1).contains($0.weight) })
        XCTAssertEqual(places.map(\.weight), places.map(\.weight).sorted(by: >))
    }

    func testRejectsCorruptData() {
        XCTAssertThrowsError(try PlaceIndex(data: Data("nope".utf8)))
        XCTAssertThrowsError(try PlaceIndex(data: Data("KPL1".utf8) + Data(repeating: 1, count: 12)))
    }
}
