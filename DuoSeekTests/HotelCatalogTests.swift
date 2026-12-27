import CoreLocation
import XCTest

@testable import DuoSeek

final class HotelCatalogTests: XCTestCase {
  func testBundledCatalogMatchesItsRecordedCountAndHasUniqueIDs() throws {
    let data = try bundledCatalogData()
    let catalog = try JSONDecoder().decode(HotelCatalog.self, from: data)
    let metadata = try JSONDecoder().decode(CatalogCount.self, from: data)

    XCTAssertEqual(catalog.hotels.filter { $0.brand == .ji }.count, 4_055)
    XCTAssertEqual(catalog.hotels.filter { $0.brand != .ji }.count, 2_291)
    XCTAssertEqual(catalog.hotels.count, metadata.expectedHotelCount)
    XCTAssertEqual(Set(catalog.hotels.map(\.id)).count, catalog.hotels.count)
    XCTAssertFalse(catalog.sourceName.isEmpty)
    XCTAssertNotNil(URL(string: catalog.sourceURL)?.host)
    XCTAssertFalse(catalog.fetchedAt.isEmpty)
    XCTAssertFalse(catalog.coverage.isEmpty)
  }

  func testEveryBundledHotelHasAUsableLocationAndRecognizedBrand() throws {
    let catalog = try JSONDecoder().decode(HotelCatalog.self, from: bundledCatalogData())
    for hotel in catalog.hotels {
      XCTAssertFalse(hotel.id.isEmpty, hotel.name)
      XCTAssertEqual(hotel.id.hasPrefix("ji:"), hotel.brand == .ji, hotel.name)
      XCTAssertFalse(hotel.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, hotel.id)
      XCTAssertFalse(hotel.city.isEmpty, hotel.name)
      XCTAssertFalse(hotel.address.isEmpty, hotel.name)
      XCTAssertTrue(CLLocationCoordinate2DIsValid(hotel.coordinate), hotel.name)
      XCTAssertTrue((18...54).contains(hotel.latitude), hotel.name)
      XCTAssertTrue((73...136).contains(hotel.longitude), hotel.name)
      if hotel.brand == .atHouse {
        XCTAssertTrue(
          hotel.name.localizedCaseInsensitiveContains("A.T.HOUSE"),
          "Unrecognized brand for \(hotel.name)")
      }
    }
  }

  func testJiSearchUsesBrandAndLocationAndKeepsOfficialBookingID() throws {
    let catalog = try JSONDecoder().decode(HotelCatalog.self, from: bundledCatalogData())
    let query = "全季酒店 上海 虹桥中山西路"
    XCTAssertTrue(HotelBrand.isHotelQuery(query))
    XCTAssertEqual(
      ids(matching: HotelFilter(query: query, brands: [.ji]), in: catalog.hotels),
      ["ji:2000516"])
    XCTAssertTrue(
      ids(matching: HotelFilter(query: query, brands: [.atour]), in: catalog.hotels).isEmpty)
    var combined = HotelFilter(query: "上海全季虹桥中山西路")
    XCTAssertEqual(ids(matching: combined, in: catalog.hotels), ["ji:2000516"])
    combined.query = "JI Hotel 上海 虹桥中山西路"
    XCTAssertEqual(ids(matching: combined, in: catalog.hotels), ["ji:2000516"])

    let ji = try XCTUnwrap(catalog.hotels.first { $0.id == "ji:0100206" })
    let url = try XCTUnwrap(URLComponents(url: ji.bookingURL, resolvingAgainstBaseURL: false))
    XCTAssertEqual(url.scheme, "https")
    XCTAssertEqual(url.host, "hrewards.huazhu.com")
    XCTAssertEqual(url.path, "/hotel/detail")
    XCTAssertEqual(url.queryItems?.first { $0.name == "hotelId" }?.value, "0100206")
    XCTAssertTrue(ji.hasHistoricalPhone)
    let current = try XCTUnwrap(catalog.hotels.first { $0.id == "ji:2000516" })
    XCTAssertNotNil(current.telephoneURL)
    XCTAssertFalse(current.hasHistoricalPhone)
    XCTAssertEqual(Self.fixtures[0].bookingURL.host, "mobile.yaduo.com")
  }

  func testChineseQuerySearchesNameAddressAndAdministrativeArea() {
    let hotels = Self.fixtures
    XCTAssertEqual(ids(matching: HotelFilter(query: "静安寺"), in: hotels), ["sh-s"])
    XCTAssertEqual(ids(matching: HotelFilter(query: "中山东一路"), in: hotels), ["sh-a"])
    XCTAssertEqual(ids(matching: HotelFilter(query: "西湖区"), in: hotels), ["hz-light"])
    XCTAssertEqual(ids(matching: HotelFilter(query: "浙江省"), in: hotels), ["hz-light"])
    XCTAssertTrue(ids(matching: HotelFilter(query: "不存在的酒店"), in: hotels).isEmpty)
  }

  func testCityBrandAndFavoritesFiltersAreAppliedTogether() {
    let favorites: Set<String> = ["sh-s", "hz-light"]
    let filter = HotelFilter(city: "上海市", brand: .atourS, favoritesOnly: true)
    XCTAssertEqual(ids(matching: filter, in: Self.fixtures, favorites: favorites), ["sh-s"])
    XCTAssertTrue(ids(matching: filter, in: Self.fixtures, favorites: ["hz-light"]).isEmpty)
    XCTAssertTrue(
      ids(matching: HotelFilter(city: "杭州市", brand: .atourS), in: Self.fixtures).isEmpty)
  }

  func testMultiwordQueryRequiresAllWordsAndIgnoresExtraWhitespace() {
    XCTAssertEqual(
      ids(matching: HotelFilter(query: "  上海市\n 静安寺 \t s  "), in: Self.fixtures),
      ["sh-s"]
    )
    XCTAssertTrue(ids(matching: HotelFilter(query: "上海 西湖"), in: Self.fixtures).isEmpty)
    XCTAssertEqual(
      ids(matching: HotelFilter(query: " \n\t "), in: Self.fixtures), Set(Self.fixtures.map(\.id)))
  }

  func testMapURLRoundTripsChineseAndReservedCharacters() throws {
    let hotel = Self.hotel(id: "reserved", name: "上海静安寺 亚朵 S · A&B #1", brand: .atourS)
    let components = try XCTUnwrap(URLComponents(url: hotel.mapURL, resolvingAgainstBaseURL: false))
    XCTAssertEqual(components.scheme, "https")
    XCTAssertEqual(components.host, "maps.apple.com")
    XCTAssertEqual(components.queryItems?.first(where: { $0.name == "q" })?.value, hotel.name)
    XCTAssertEqual(
      components.queryItems?.first(where: { $0.name == "ll" })?.value, "31.2304,121.4737")
    XCTAssertNil(components.fragment)
    XCTAssertTrue(hotel.shareText.contains(hotel.name))
    XCTAssertTrue(hotel.shareText.contains(hotel.address))
    XCTAssertTrue(hotel.shareText.contains(hotel.mapURL.absoluteString))
  }

  func testTelephoneURLHandlesMissingAndMultiplePhoneNumbers() {
    XCTAssertNil(Self.hotel(id: "missing", phone: nil).telephoneURL)
    XCTAssertNil(Self.hotel(id: "empty", phone: "").telephoneURL)
    XCTAssertNil(Self.hotel(id: "unavailable", phone: "暂无").telephoneURL)
    XCTAssertEqual(
      Self.hotel(id: "domestic", phone: "021-12345678;021-87654321").telephoneURL?.absoluteString,
      "tel:02112345678")
    XCTAssertEqual(
      Self.hotel(id: "international", phone: "+86-21-12345678/021-87654321").telephoneURL?
        .absoluteString, "tel:+862112345678")
  }

  private func bundledCatalogData() throws -> Data {
    // Hosted unit tests run in DuoSeek.app, so this verifies the resource
    // actually shipped with the application rather than a separate test copy.
    let url = try XCTUnwrap(Bundle.main.url(forResource: "hotels", withExtension: "json"))
    return try Data(contentsOf: url)
  }

  private func ids(matching filter: HotelFilter, in hotels: [Hotel], favorites: Set<String> = [])
    -> Set<String>
  {
    Set(hotels.filter { filter.matches($0, favorites: favorites) }.map(\.id))
  }

  private struct CatalogCount: Decodable {
    let expectedHotelCount: Int
  }

  fileprivate static let fixtures = [
    hotel(id: "sh-s", name: "上海静安寺亚朵S酒店", brand: .atourS, district: "静安区", address: "上海市静安区愚园路1号"),
    hotel(id: "sh-a", name: "上海外滩亚朵酒店", address: "上海市黄浦区中山东一路1号"),
    hotel(
      id: "hz-light", name: "杭州西湖轻居酒店", brand: .light, city: "杭州市", province: "浙江省",
      district: "西湖区", address: "浙江省杭州市西湖区文三路1号"),
  ]

  fileprivate static func hotel(
    id: String,
    name: String = "上海亚朵酒店",
    brand: HotelBrand = .atour,
    city: String = "上海市",
    province: String = "上海市",
    district: String = "黄浦区",
    address: String = "上海市黄浦区人民大道1号",
    phone: String? = nil
  ) -> Hotel {
    Hotel(
      id: id, name: name, brand: brand, city: city, address: address,
      latitude: 31.2304, longitude: 121.4737, province: province, district: district, phone: phone)
  }
}

@MainActor
final class HotelFavoritesTests: XCTestCase {
  func testExistingAtourFavoriteAndJiWithSameSourceIDRemainIndependent() throws {
    let suite = "DuoSeekTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(["6505001"], forKey: "savedHotelIDs")
    let store = HotelStore(defaults: defaults)
    let atour = try XCTUnwrap(store.hotels.first { $0.id == "6505001" })
    let ji = try XCTUnwrap(store.hotels.first { $0.id == "ji:6505001" })
    XCTAssertEqual(atour.brand, .atour)
    XCTAssertEqual(ji.brand, .ji)
    XCTAssertEqual(store.snapshotDate(for: atour), "2026-11-09")
    XCTAssertEqual(store.snapshotDate(for: ji), "2026-12-27")
    store.filter.favoritesOnly = true
    XCTAssertEqual(store.filteredHotels.map(\.id), [atour.id])
    store.toggleFavorite(ji)
    XCTAssertEqual(Set(store.filteredHotels.map(\.id)), [atour.id, ji.id])
    store.toggleFavorite(atour)
    XCTAssertEqual(HotelStore(defaults: defaults).favorites, [ji.id])
  }

  func testFavoritesPersistAcrossStoreInstancesAndCanBeRemoved() throws {
    let suiteName = "DuoSeekTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let hotel = HotelCatalogTests.fixtures[0]

    let firstStore = HotelStore(defaults: defaults)
    XCTAssertTrue(firstStore.favorites.isEmpty)
    firstStore.toggleFavorite(hotel)

    let restoredStore = HotelStore(defaults: defaults)
    XCTAssertEqual(restoredStore.favorites, [hotel.id])
    restoredStore.toggleFavorite(hotel)
    XCTAssertTrue(HotelStore(defaults: defaults).favorites.isEmpty)
  }
}
