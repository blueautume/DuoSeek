import CoreLocation
import XCTest

@testable import DuoSeekMac

@MainActor
final class SharedModelTests: XCTestCase {
  func testMacAppShipsTheCompleteSharedCatalog() throws {
    let resource = try XCTUnwrap(Bundle.main.url(forResource: "hotels", withExtension: "json"))
    let data = try Data(contentsOf: resource)
    let catalog = try JSONDecoder().decode(HotelCatalog.self, from: data)
    let metadata = try JSONDecoder().decode(CatalogMetadata.self, from: data)

    XCTAssertGreaterThan(metadata.expectedHotelCount, 6_000)
    let jiHotels = catalog.hotels.filter { $0.brand == .ji }
    XCTAssertGreaterThan(jiHotels.count, 4_000)
    XCTAssertTrue(jiHotels.allSatisfy { $0.id.hasPrefix("ji:") })
    let sources = try XCTUnwrap(catalog.sources)
    XCTAssertEqual(sources.count, 2)
    XCTAssertEqual(sources.reduce(0) { $0 + $1.hotelCount }, catalog.hotels.count)
    XCTAssertEqual(catalog.hotels.count, metadata.expectedHotelCount)
    XCTAssertEqual(Set(catalog.hotels.map(\.id)).count, catalog.hotels.count)
    XCTAssertEqual(catalog.coordinateSystem, "WGS-84")
    XCTAssertFalse(catalog.sourceName.isEmpty)
    XCTAssertNotNil(URL(string: catalog.sourceURL)?.host)
    for hotel in catalog.hotels {
      XCTAssertFalse(hotel.id.isEmpty)
      XCTAssertFalse(hotel.name.isEmpty)
      XCTAssertFalse(hotel.address.isEmpty)
      XCTAssertTrue(CLLocationCoordinate2DIsValid(hotel.coordinate), hotel.name)
      XCTAssertTrue((18...54).contains(hotel.latitude), hotel.name)
      XCTAssertTrue((73...136).contains(hotel.longitude), hotel.name)
    }
  }

  func testMacStoreLoadsBundledHotelsAndHonorsMultiBrandNearbyFilter() throws {
    try withIsolatedDefaults { defaults in
      let store = HotelStore(defaults: defaults)
      XCTAssertNil(store.loadError)
      XCTAssertGreaterThan(store.hotels.count, 2_000)
      let anchor = try XCTUnwrap(store.hotels.first { $0.brand == .atourS })
      store.filter.brands = [.atourS, .light]

      let nearby = store.nearbyHotels(to: anchor.coordinate, radius: 20_000)
      XCTAssertTrue(nearby.contains { $0.id == anchor.id && $0.distance < 1 })
      XCTAssertTrue(nearby.allSatisfy { store.filter.brands.contains($0.hotel.brand) })
      XCTAssertTrue(zip(nearby, nearby.dropFirst()).allSatisfy { $0.distance <= $1.distance })
    }
  }

  func testMultipleBrandsFormAUnionAndCombineWithChineseSearch() {
    var filter = HotelFilter(query: "上海", brands: [.atourS, .light])
    XCTAssertEqual(matchingIDs(filter), ["origin-b", "nearby", "outside"])
    filter.query = "上海 地铁"
    XCTAssertEqual(matchingIDs(filter), ["nearby"])
    filter.query = ""
    filter.brands = []
    XCTAssertEqual(matchingIDs(filter), Set(Self.hotels.map(\.id)))
  }

  func testNearbyHotelsUseRadiusAndStableDistanceOrder() {
    let nearby = NearbyHotel.find(
      in: Array(Self.hotels.reversed()), around: Self.origin, radius: 5_000)
    XCTAssertEqual(nearby.map(\.id), ["origin-a", "origin-b", "nearby"])
    XCTAssertEqual(nearby[0].distance, 0, accuracy: 0.01)
    XCTAssertEqual(nearby[1].distance, 0, accuracy: 0.01)
    XCTAssertEqual(nearby[2].distance, 1_000, accuracy: 25)

    let extended = NearbyHotel.find(in: Self.hotels, around: Self.origin, radius: 10_000)
    XCTAssertEqual(extended.last?.id, "outside")
    XCTAssertFalse(extended.contains { $0.id == "beijing" })
  }

  func testNearbyHotelsReturnEmptyForInvalidOrEmptyAreas() {
    XCTAssertTrue(NearbyHotel.find(in: Self.hotels, around: Self.origin, radius: -1).isEmpty)
    XCTAssertTrue(NearbyHotel.find(in: Self.hotels, around: Self.origin, radius: .infinity).isEmpty)
    XCTAssertTrue(NearbyHotel.find(in: [], around: Self.origin).isEmpty)
    XCTAssertTrue(
      NearbyHotel.find(in: Self.hotels, around: .init(latitude: 100, longitude: 0)).isEmpty)
    XCTAssertTrue(
      NearbyHotel.find(in: Self.hotels, around: .init(latitude: 0, longitude: 0)).isEmpty)
  }

  func testHotelAndPlaceLinksPreserveChineseAndReservedCharacters() throws {
    let hotel = Self.hotels[0]
    let hotelLink = try XCTUnwrap(URLComponents(url: hotel.mapURL, resolvingAgainstBaseURL: false))
    XCTAssertEqual(hotelLink.host, "maps.apple.com")
    XCTAssertEqual(hotelLink.queryItems?.first { $0.name == "q" }?.value, hotel.name)
    XCTAssertNil(hotelLink.fragment)

    let place = PlaceResult(
      name: "嘉善实验学校 A&B #1", address: "浙江省嘉善县白水塘西路", latitude: 30.812356, longitude: 120.914034,
      category: "学校")
    let placeLink = try XCTUnwrap(URLComponents(url: place.mapURL, resolvingAgainstBaseURL: false))
    XCTAssertEqual(placeLink.queryItems?.first { $0.name == "q" }?.value, place.name)
    XCTAssertEqual(placeLink.queryItems?.first { $0.name == "ll" }?.value, "30.812356,120.914034")
    XCTAssertNil(placeLink.fragment)
    XCTAssertTrue(place.shareText.contains(place.address))
  }

  func testMacFavoritesPersistAndCanBeRemovedWithoutChangingSharedCatalog() throws {
    try withIsolatedDefaults { defaults in
      let first = HotelStore(defaults: defaults)
      let hotel = try XCTUnwrap(first.hotels.first)
      let initialCount = first.hotels.count
      first.toggleFavorite(hotel)

      let restored = HotelStore(defaults: defaults)
      XCTAssertEqual(restored.favorites, [hotel.id])
      XCTAssertEqual(restored.hotels.count, initialCount)
      restored.toggleFavorite(hotel)
      XCTAssertTrue(HotelStore(defaults: defaults).favorites.isEmpty)
    }
  }

  func testDistanceLabelsAndMissingPhonesRemainUsableOnMac() {
    XCTAssertEqual(NearbyHotel(hotel: Self.hotels[0], distance: 850).formattedDistance, "850米")
    let kilometers = NearbyHotel(hotel: Self.hotels[0], distance: 2_300).formattedDistance
    XCTAssertTrue(kilometers.hasPrefix("2"))
    XCTAssertTrue(kilometers.hasSuffix("公里"))
    XCTAssertNil(Self.hotels[0].telephoneURL)
    XCTAssertEqual(Self.hotels[1].telephoneURL?.absoluteString, "tel:02112345678")
  }

  private func matchingIDs(_ filter: HotelFilter) -> Set<String> {
    Set(Self.hotels.filter { filter.matches($0, favorites: []) }.map(\.id))
  }

  private func withIsolatedDefaults(_ body: (UserDefaults) throws -> Void) throws {
    let suite = "DuoSeekMacTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    try body(defaults)
  }

  private struct CatalogMetadata: Decodable { let expectedHotelCount: Int }
  private static let origin = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
  private static let hotels = [
    hotel("origin-a", name: "上海亚朵 A&B #1", brand: .atour, latitude: 31.2304),
    hotel(
      "origin-b", name: "上海亚朵S酒店", brand: .atourS, latitude: 31.2304,
      phone: "021-12345678/021-87654321"),
    hotel("nearby", name: "上海地铁站轻居酒店", brand: .light, latitude: 31.2394),
    hotel("outside", name: "上海轻居酒店", brand: .light, latitude: 31.2844),
    hotel(
      "beijing", name: "北京亚朵酒店", brand: .atour, latitude: 39.9042, longitude: 116.4074, city: "北京市"),
  ]

  private static func hotel(
    _ id: String, name: String, brand: HotelBrand, latitude: Double, longitude: Double = 121.4737,
    city: String = "上海市", phone: String? = nil
  ) -> Hotel {
    Hotel(
      id: id, name: name, brand: brand, city: city, address: "\(city)测试地址", latitude: latitude,
      longitude: longitude, province: city, district: nil, phone: phone)
  }
}
