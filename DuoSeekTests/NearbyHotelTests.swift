import CoreLocation
import XCTest

@testable import DuoSeek

final class NearbyHotelTests: XCTestCase {
  private let origin = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)

  func testMultipleBrandsFormAUnionAndEmptySelectionShowsEveryBrand() {
    var filter = HotelFilter()
    filter.brands = [.atourS, .light]
    let matches = Self.hotels.filter { filter.matches($0, favorites: []) }
    XCTAssertEqual(Set(matches.map(\.id)), ["at-origin-b", "one-km", "six-km"])

    filter.brands = []
    XCTAssertEqual(
      Self.hotels.filter { filter.matches($0, favorites: []) }.count, Self.hotels.count)
  }

  func testMultipleBrandsCombineWithOtherExplicitHotelFilters() {
    var filter = HotelFilter(city: "上海市", favoritesOnly: true)
    filter.brands = [.atourS, .light]
    let favorites: Set<String> = ["at-origin-a", "at-origin-b", "six-km"]
    XCTAssertEqual(
      Set(Self.hotels.filter { filter.matches($0, favorites: favorites) }.map(\.id)),
      ["at-origin-b", "six-km"]
    )

    // Existing single-brand callers must not silently widen a multi-brand scope.
    filter.brand = .atourS
    XCTAssertEqual(
      Self.hotels.filter { filter.matches($0, favorites: favorites) }.map(\.id),
      ["at-origin-b"]
    )
  }

  func testNearbyListUsesChosenPlaceRadiusAndStableDistanceOrder() {
    let nearby = NearbyHotel.find(in: Array(Self.hotels.reversed()), around: origin, radius: 5_000)
    XCTAssertEqual(nearby.map(\.id), ["at-origin-a", "at-origin-b", "one-km"])
    XCTAssertEqual(nearby[0].distance, 0, accuracy: 0.01)
    XCTAssertEqual(nearby[1].distance, 0, accuracy: 0.01)
    XCTAssertEqual(nearby[2].distance, 1_000, accuracy: 25)
    XCTAssertFalse(nearby.contains { $0.id == "six-km" || $0.id == "beijing" })
  }

  func testExpandingRadiusAddsDistantHotelsWithoutAddingOtherCities() {
    let fiveKM = NearbyHotel.find(in: Self.hotels, around: origin, radius: 5_000)
    let tenKM = NearbyHotel.find(in: Self.hotels, around: origin, radius: 10_000)
    XCTAssertEqual(Set(tenKM.map(\.id)).subtracting(fiveKM.map(\.id)), ["six-km"])
    XCTAssertEqual(tenKM.last?.id, "six-km")
    XCTAssertFalse(tenKM.contains { $0.id == "beijing" })
  }

  func testNoNearbyHotelsAndInvalidSearchAreasReturnAnEmptyList() {
    let emptyArea = CLLocationCoordinate2D(latitude: 0, longitude: 0)
    XCTAssertTrue(NearbyHotel.find(in: Self.hotels, around: emptyArea, radius: 20_000).isEmpty)
    XCTAssertTrue(NearbyHotel.find(in: Self.hotels, around: origin, radius: -1).isEmpty)
    XCTAssertTrue(NearbyHotel.find(in: Self.hotels, around: origin, radius: .infinity).isEmpty)
    XCTAssertTrue(
      NearbyHotel.find(in: Self.hotels, around: CLLocationCoordinate2D(latitude: 100, longitude: 0))
        .isEmpty)
  }

  func testDistanceLabelsUseMetersThenKilometers() {
    XCTAssertEqual(NearbyHotel(hotel: Self.hotels[0], distance: 850).formattedDistance, "850米")
    let kilometers = NearbyHotel(hotel: Self.hotels[0], distance: 2_300).formattedDistance
    XCTAssertTrue(kilometers.hasSuffix("公里"))
    XCTAssertTrue(kilometers.hasPrefix("2"))
    XCTAssertFalse(kilometers.contains("2300"))
  }

  @MainActor
  func testNearbyJiFilterShowsTheSelectedBrandAroundItsRealLocation() throws {
    let suite = "DuoSeekNearbyTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = HotelStore(defaults: defaults)
    XCTAssertTrue(store.availableBrands.contains(.ji))
    let anchor = try XCTUnwrap(store.hotels.first { $0.id == "ji:2000516" })
    store.filter.brands = [.ji]
    let jiOnly = store.nearbyHotels(to: anchor.coordinate)
    XCTAssertEqual(jiOnly.first?.id, anchor.id)
    XCTAssertTrue(jiOnly.allSatisfy { $0.hotel.brand == .ji })
    store.filter.brands.insert(.atour)
    let both = store.nearbyHotels(to: anchor.coordinate)
    XCTAssertEqual(Set(both.map { $0.hotel.brand }), [.ji, .atour])
    XCTAssertEqual(both.filter { $0.hotel.brand == .ji }, jiOnly)
  }

  @MainActor
  func testBundledNearbyListRespectsSelectedBrandsAndKeepsReferenceHotel() throws {
    let suite = "DuoSeekNearbyTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = HotelStore(defaults: defaults)
    let anchor = try XCTUnwrap(store.hotels.first { $0.brand == .atourS })
    store.filter.brands = [.atourS]
    let nearby = store.nearbyHotels(to: anchor.coordinate, radius: 20_000)
    XCTAssertTrue(nearby.contains { $0.id == anchor.id && $0.distance < 1 })
    XCTAssertTrue(nearby.allSatisfy { $0.hotel.brand == .atourS })
    XCTAssertTrue(
      zip(nearby, nearby.dropFirst()).allSatisfy { pair in pair.0.distance <= pair.1.distance })
  }

  private static let hotels = [
    hotel(id: "at-origin-a", brand: .atour, latitude: 31.2304),
    hotel(id: "at-origin-b", brand: .atourS, latitude: 31.2304),
    hotel(id: "one-km", brand: .light, latitude: 31.2394),
    hotel(id: "six-km", brand: .light, latitude: 31.2844),
    hotel(id: "beijing", brand: .atour, latitude: 39.9042, longitude: 116.4074, city: "北京市"),
  ]

  private static func hotel(
    id: String, brand: HotelBrand, latitude: Double,
    longitude: Double = 121.4737, city: String = "上海市"
  ) -> Hotel {
    Hotel(
      id: id, name: "\(city)\(id)\(brand.name)", brand: brand, city: city,
      address: "\(city)测试地址", latitude: latitude, longitude: longitude,
      province: city, district: nil, phone: nil
    )
  }
}

final class PlaceResultTests: XCTestCase {
  func testChosenPlaceKeepsIdentityAddressAndAnEncodedAppleMapsLink() throws {
    let place = PlaceResult(
      name: "上海大学附属嘉善实验学校 · A&B #1", address: "浙江省嘉兴市嘉善县白水塘西路",
      latitude: 30.812, longitude: 120.924, category: "学校"
    )
    XCTAssertEqual(place.coordinate.latitude, 30.812)
    XCTAssertEqual(place.coordinate.longitude, 120.924)
    let parts = try XCTUnwrap(URLComponents(url: place.mapURL, resolvingAgainstBaseURL: false))
    XCTAssertEqual(parts.host, "maps.apple.com")
    XCTAssertEqual(parts.queryItems?.first { $0.name == "q" }?.value, place.name)
    XCTAssertEqual(parts.queryItems?.first { $0.name == "ll" }?.value, "30.812,120.924")
    XCTAssertNil(parts.fragment)
    XCTAssertTrue(place.shareText.contains(place.address))
    XCTAssertEqual(
      place.id,
      PlaceResult(
        name: place.name, address: place.address, latitude: place.latitude,
        longitude: place.longitude, category: place.category
      ).id
    )
  }
}
