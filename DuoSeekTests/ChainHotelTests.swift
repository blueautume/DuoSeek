import XCTest

@testable import DuoSeek

@MainActor
final class ChainHotelTests: XCTestCase {
  func testMarkerLabelsUseTheFirstTwoBrandCharacters() throws {
    let store = HotelStore()
    XCTAssertFalse(store.availableBrands.isEmpty)
    for brand in store.availableBrands {
      let label = brand.shortName
      XCTAssertFalse(label.isEmpty, brand.name)
      XCTAssertTrue(label.allSatisfy { $0.isNumber || $0.isLetter }, brand.name)
      XCTAssertLessThanOrEqual(label.count, 2, brand.name)
      XCTAssertFalse(label.contains("酒店"), brand.name)
    }
    for (key, label) in [
      "bth:睿柏·云酒店": "睿柏", "bth:如家·neo": "如家", "bth:逸扉酒店": "逸扉",
      "jinjiang:锦江之星": "锦江", "jinjiang:维也纳国际酒店": "维也",
      "hilton:希尔顿欢朋": "希尔", "hilton:希尔顿花园": "希尔", "ihg:智选假日": "智选",
      "marriott:JW万豪": "JW", "hworld:桔子水晶": "桔子", "bth:未来·新品牌": "未来",
      "marriott:喜来登": "喜来", "marriott:W酒店": "W", "ihg:假日酒店": "假日",
    ] {
      XCTAssertEqual(HotelBrand(rawValue: key)?.shortName, label, key)
    }
  }

  func testGroupSummaryCountsOnlySelectionsInTheGroup() {
    let group = HotelBrandGroup(group: .atour, brands: [.atour, .light, .atourS], count: 10)
    XCTAssertNil(group.selectionSummary([]))
    XCTAssertNil(group.selectionSummary([.ji]))
    XCTAssertEqual(group.selectionSummary([.light]), "已选1/3")
    XCTAssertEqual(group.selectionSummary([.atourS, .light, .ji]), "已选2/3")
    XCTAssertEqual(group.selectionSummary(Set(group.brands)), "已选3/3")
  }

  func testAtHouseUsesTheExistingIDAndIsSearchableByEitherName() throws {
    let store = HotelStore()
    let atour = try XCTUnwrap(store.brandGroups.first { $0.group == .atour })
    XCTAssertFalse(atour.brands.contains { $0.name == "其他品牌" })
    XCTAssertEqual(HotelBrand(rawValue: "other"), .atHouse)
    XCTAssertEqual(HotelBrand.atHouse.name, "A.T.HOUSE")
    XCTAssertEqual(HotelBrand.atHouse.shortName, "AT")
    XCTAssertEqual(store.brandCounts[.atHouse], 1)
    for query in ["A.T.HOUSE", "Athouse", "嘉邸", "上海athouse"] {
      XCTAssertTrue(store.isHotelQuery(query))
      let hits = store.searchHotels(query: query, filter: HotelFilter(brands: [.atHouse]), limit: 2)
      XCTAssertEqual(hits.map(\.id), ["3100075"], query)
    }
  }

  func testDeferredDirectoryKeepsSavedIDsAndAllGroupCounts() async throws {
    let suite = "ChainHotelTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let saved = ["ji:0100206", "330403"]
    defaults.set(saved, forKey: "savedHotelIDs")
    let store = HotelStore(defaults: defaults, deferLoading: true)
    XCTAssertTrue(store.filteredHotels.isEmpty)
    await store.loadIfNeeded()
    XCTAssertNil(store.loadError)
    XCTAssertEqual(store.filteredHotels.count, 40_129)
    XCTAssertEqual(Set(store.hotels.map(\.id)).count, 40_129)
    XCTAssertEqual(Set(store.brandGroups.map(\.group)), Set(HotelGroup.allCases))
    XCTAssertEqual(store.brandCounts[.ji], 4_055)
    XCTAssertEqual(store.brandGroups.map(\.count).reduce(0, +), 40_129 + 1_072)
    for group in store.brandGroups {
      XCTAssertGreaterThan(group.count, 0)
      XCTAssertTrue(group.brands.allSatisfy { $0.group == group.group })
      store.filter = HotelFilter(brands: Set(group.brands))
      XCTAssertEqual(store.filteredHotels.count, group.count, group.group.name)
    }
    store.filter = HotelFilter(favoritesOnly: true)
    XCTAssertEqual(Set(store.filteredHotels.map(\.id)), Set(saved))
  }

  func testPartnerIsFoundByEitherBrandWithoutDuplicatePinsOrBookings() throws {
    let store = HotelStore()
    let hotel = try XCTUnwrap(store.hotels.first { $0.id == "hilton:SHATZHX" })
    let channels = try XCTUnwrap(hotel.channels)
    for brand in channels.map(\.brand) {
      XCTAssertTrue(HotelFilter(brand: brand).matches(hotel, favorites: []))
    }
    store.filter.brands = Set(channels.map(\.brand))
    XCTAssertEqual(store.filteredHotels.filter { $0.id == hotel.id }.count, 1)
    let routes = hotel.bookingDestinations
    XCTAssertEqual(routes.map(\.group), [.hilton, .jinjiang])
    let link = try XCTUnwrap(routes.last?.weChatURL)
    XCTAssertEqual(URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?
      .first { $0.name == "query" }?.value, "innId=XRH000116")
  }

  func testJinjiangSendsOneEncodedStoreIDAndFallsBackToTheSameStore() async throws {
    let store = HotelStore()
    let hotel = try XCTUnwrap(store.hotels.first { $0.id == "jinjiang:WYN1481732" })
    let route = HotelBooking(hotel: hotel)
    let weChat = try XCTUnwrap(route.weChatURL)
    XCTAssertEqual(weChat.absoluteString,
      "weixin://dl/business/?appid=wx4e5614dba2dc7974&path=project/hotel/views/detail/detail&query=innId%3DWYN1481732")
    var requested: [URL] = []
    let opened = await route.open(.weChat, copyHotelName: { _ in XCTFail() }) {
      requested.append($0)
      return $0.scheme == "https"
    }
    XCTAssertTrue(opened)
    XCTAssertEqual(requested, [weChat, route.webURL])
    XCTAssertEqual(route.webURL.query, "hotelId=WYN1481732")
  }

  func testHiltonKeepsOfficialHandoffFragmentAndRejectsUnknownHosts() throws {
    let store = HotelStore()
    let hotel = try XCTUnwrap(store.hotels.first { $0.id == "hilton:SHASHHI" })
    let route = HotelBooking(hotel: hotel)
    XCTAssertEqual(route.weChatURL?.absoluteString, "https://digital.hilton.com.cn/mp/t#EdqdxJx2")
    let channel = HotelChannel(brand: hotel.brand, hotelId: nil, url: "file:///tmp/invalid",
                               wechatURL: "https://digital.hilton.com.cn.example.org/mp/t#test")
    let invalid = HotelBooking(hotel: hotel, channel: channel)
    XCTAssertNil(invalid.weChatURL)
    XCTAssertEqual(invalid.webURL, HotelGroup.hilton.website)
  }

  func testApproximateLocationsRemainSearchableAndUseMapSearch() throws {
    let store = HotelStore()
    let hotel = try XCTUnwrap(store.hotels.first { $0.id == "ihg:SHGPJ" })
    XCTAssertTrue(hotel.isApproximate)
    let parts = try XCTUnwrap(URLComponents(url: hotel.mapURL, resolvingAgainstBaseURL: false))
    XCTAssertEqual(parts.queryItems?.map(\.name), ["q"])
    XCTAssertTrue(parts.queryItems?.first?.value?.contains(hotel.name) == true)
    XCTAssertNil(HotelBooking(hotel: hotel).weChatURL)
    XCTAssertEqual(hotel.bookingURL.host, "www.ihg.com.cn")
    store.filter.brands = [hotel.brand]
    XCTAssertTrue(store.filteredHotels.contains { $0.id == hotel.id })
    XCTAssertTrue(store.searchHotels(query: hotel.name, filter: store.filter, limit: 8)
      .contains { $0.id == hotel.id })
  }

  func testSearchUnderstandsGroupsBrandsAliasesAndCityOrdering() throws {
    let store = HotelStore()
    for text in ["上海希尔顿", "上海全季", "Hilton", "上海假日", "麗枫", "上海万豪", "汉庭上海"] {
      XCTAssertTrue(store.isHotelQuery(text), text)
      let hotels = store.searchHotels(query: text, filter: HotelFilter(), limit: 5)
      XCTAssertEqual(hotels.count, 5, text)
      if text.contains("上海") { XCTAssertTrue(hotels.allSatisfy { $0.searchText.contains("上海") }) }
    }
  }
}
