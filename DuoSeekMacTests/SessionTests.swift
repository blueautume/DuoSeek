import CoreLocation
import XCTest

@testable import DuoSeekMac

@MainActor
final class SessionTests: XCTestCase {
  func testMapResultStorageStaysLocalToEachWindowAcrossCameraChanges() throws {
    try withStore { store, _ in
      let first = MacExploreSession(store: store)
      let second = MacExploreSession(store: store)
      first.brands = [.ji]
      let initial = first.filteredHotels
      let hotel = try XCTUnwrap(initial.first)
      first.region.center = hotel.coordinate
      first.showMapAreaHotels()
      let nearby = first.nearbyHotels
      XCTAssertFalse(nearby.isEmpty)

      second.brands = [.atour]
      XCTAssertTrue(second.filteredHotels.allSatisfy { $0.brand == .atour })
      first.region.span.latitudeDelta = 0.01
      first.selectHotel(hotel)
      initial.withUnsafeBufferPointer { original in
        first.filteredHotels.withUnsafeBufferPointer { current in
          XCTAssertEqual(current.baseAddress, original.baseAddress)
        }
      }
      nearby.withUnsafeBufferPointer { original in
        first.nearbyHotels.withUnsafeBufferPointer { current in
          XCTAssertEqual(current.baseAddress, original.baseAddress)
        }
      }
    }
  }

  func testWindowsShareCatalogButKeepSearchBrandsAndSelectionIndependent() throws {
    try withStore { store, _ in
      let first = MacExploreSession(store: store)
      let second = MacExploreSession(store: store)
      let hotel = try XCTUnwrap(store.hotels.first)

      first.query = "上海亚朵"
      first.brands = [.atourS, .light]
      first.selectHotel(hotel)

      XCTAssertTrue(first.store === second.store)
      XCTAssertEqual(first.store.hotels.count, second.store.hotels.count)
      XCTAssertTrue(second.query.isEmpty)
      XCTAssertTrue(second.brands.isEmpty)
      XCTAssertNil(second.selection)
      XCTAssertEqual(first.selection, .hotel(hotel))
    }
  }

  func testPlaceQueryDoesNotClearMapHotelsAndBrandChoicesAreAUnion() throws {
    try withStore { store, _ in
      let session = MacExploreSession(store: store)
      let originalIDs = Set(session.filteredHotels.map(\.id))
      session.query = "上海大学附属嘉善实验学校"
      session.updateQuery()
      XCTAssertEqual(Set(session.filteredHotels.map(\.id)), originalIDs)

      session.brands = [.atourS, .light]
      let selectedIDs = Set(
        store.hotels.filter { $0.brand == .atourS || $0.brand == .light }.map(\.id))
      XCTAssertFalse(selectedIDs.isEmpty)
      XCTAssertLessThan(selectedIDs.count, originalIDs.count)
      XCTAssertEqual(Set(session.filteredHotels.map(\.id)), selectedIDs)
      XCTAssertTrue(session.filteredHotels.contains { $0.brand == .atourS })
      XCTAssertTrue(session.filteredHotels.contains { $0.brand == .light })
    }
  }

  func testClosingHotelPreservesNearbyPlaceAndDistanceOrderedResults() throws {
    try withStore { store, _ in
      let session = MacExploreSession(store: store)
      let school = PlaceResult(
        name: "上海大学附属嘉善实验学校", address: "浙江省嘉兴市嘉善县白水塘西路",
        latitude: 30.812356, longitude: 120.914034, category: "学校")
      session.selectPlace(school)
      session.showNearbyHotels()
      let initial = session.nearbyHotels
      let nearest = try XCTUnwrap(initial.first)
      session.selectHotel(nearest.hotel)
      session.clearSelection()

      XCTAssertNil(session.selection)
      XCTAssertEqual(session.selectedPlace, school)
      XCTAssertTrue(session.showingNearby)
      XCTAssertEqual(session.nearbyHotels.map(\.id), initial.map(\.id))
      XCTAssertTrue(session.nearbyHotels.allSatisfy { $0.distance <= session.radius })
      XCTAssertTrue(zip(initial, initial.dropFirst()).allSatisfy { $0.distance <= $1.distance })
      XCTAssertNotNil(session.mapCommand)
    }
  }

  func testJISearchAndNearbyResultsRespectSelectedBrands() throws {
    try withStore { store, _ in
      let session = MacExploreSession(store: store)
      session.query = "全季 上海"
      XCTAssertTrue(session.isHotelQuery)
      session.brands = [.ji]
      let results = session.hotelSearchResults
      let anchor = try XCTUnwrap(results.first)
      XCTAssertTrue(results.allSatisfy { $0.brand == .ji })
      XCTAssertLessThanOrEqual(results.count, 30)
      session.selectPlace(
        PlaceResult(
          name: anchor.name, address: anchor.address, latitude: anchor.latitude,
          longitude: anchor.longitude, category: "酒店"))
      session.showNearbyHotels()
      let nearby = session.nearbyHotels
      XCTAssertEqual(session.sidebarTitle, "附近酒店")
      XCTAssertEqual(nearby.first?.id, anchor.id)
      XCTAssertTrue(nearby.allSatisfy { $0.hotel.brand == .ji })
      session.brands = [.atour]
      XCTAssertFalse(session.filteredHotels.contains { $0.id == anchor.id })
      XCTAssertTrue(session.nearbyHotels.allSatisfy { $0.hotel.brand == .atour })
    }
  }

  func testFavoriteChangesAppearAcrossWindowsAndPersistAcrossStores() throws {
    try withStore { store, defaults in
      let first = MacExploreSession(store: store)
      let second = MacExploreSession(store: store)
      let hotel = try XCTUnwrap(store.hotels.first)
      first.store.toggleFavorite(hotel)

      XCTAssertTrue(first.savedHotels.contains { $0.id == hotel.id })
      XCTAssertTrue(second.savedHotels.contains { $0.id == hotel.id })
      XCTAssertTrue(HotelStore(defaults: defaults).favorites.contains(hotel.id))

      second.store.toggleFavorite(hotel)
      XCTAssertFalse(first.savedHotels.contains { $0.id == hotel.id })
      XCTAssertFalse(second.savedHotels.contains { $0.id == hotel.id })
      XCTAssertTrue(HotelStore(defaults: defaults).favorites.isEmpty)
    }
  }

  private func withStore(_ body: (HotelStore, UserDefaults) throws -> Void) throws {
    let suite = "DuoSeekMacSessionTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    try body(HotelStore(defaults: defaults), defaults)
  }
}
