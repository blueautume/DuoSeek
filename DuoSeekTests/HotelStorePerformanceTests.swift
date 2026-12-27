import CoreLocation
import Observation
import XCTest

@testable import DuoSeek

@MainActor
final class HotelStorePerformanceTests: XCTestCase {
  func testCameraChangesReuseFilteredAndNearbyArraysUntilCatalogReload() throws {
    try withStore { store, hotel in
      store.filter.brands = [.ji]
      let filtered = store.filteredHotels
      let nearby = store.nearbyHotels(to: hotel.coordinate)
      XCTAssertFalse(nearby.isEmpty)
      store.region.center = hotel.coordinate
      store.region.span.latitudeDelta = 0.01
      store.selectedHotelID = hotel.id
      store.toggleFavorite(hotel)
      XCTAssertTrue(sharesStorage(filtered, store.filteredHotels))
      XCTAssertTrue(sharesStorage(nearby, store.nearbyHotels(to: hotel.coordinate)))

      store.load()
      XCTAssertNil(store.loadError)
      XCTAssertFalse(sharesStorage(filtered, store.filteredHotels))
      XCTAssertFalse(sharesStorage(nearby, store.nearbyHotels(to: hotel.coordinate)))
    }
  }

  func testWarmNearbyResultsStillObserveFavoritesAndRespectFilters() throws {
    try withStore { store, hotel in
      store.toggleFavorite(hotel)
      store.filter.favoritesOnly = true
      XCTAssertEqual(store.nearbyHotels(to: hotel.coordinate).map(\.id), [hotel.id])
      let changed = expectation(description: "Favorites invalidate a cached nearby list")
      withObservationTracking {
        _ = store.nearbyHotels(to: hotel.coordinate)
      } onChange: {
        changed.fulfill()
      }
      store.toggleFavorite(hotel)
      wait(for: [changed], timeout: 1)
      XCTAssertTrue(store.nearbyHotels(to: hotel.coordinate).isEmpty)
      store.filter = HotelFilter(query: "虹桥中山西路", brands: [.ji])
      XCTAssertTrue(store.nearbyHotels(to: hotel.coordinate).contains { $0.id == hotel.id })
      store.filter.brands = [.atour]
      XCTAssertFalse(store.nearbyHotels(to: hotel.coordinate).contains { $0.id == hotel.id })
    }
  }

  func testChangingRadiusAndOriginMatchesFullDistanceScan() throws {
    try withStore { store, hotel in
      let other = try XCTUnwrap(store.hotels.first { $0.id == "ji:3130093" })
      for anchor in [hotel, other] {
        let center = CLLocation(latitude: anchor.latitude, longitude: anchor.longitude)
        for radius in [5_000.0, 10_000.0, 20_000.0] {
          let expected = store.hotels.filter {
            CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: center) <= radius
          }
          let results = store.nearbyHotels(to: anchor.coordinate, radius: radius)
          XCTAssertEqual(Set(results.map(\.id)), Set(expected.map(\.id)))
        }
      }
    }
  }

  private func sharesStorage<T>(_ lhs: [T], _ rhs: [T]) -> Bool {
    lhs.withUnsafeBufferPointer { a in
      rhs.withUnsafeBufferPointer { b in a.baseAddress == b.baseAddress }
    }
  }

  private func withStore(_ body: (HotelStore, Hotel) throws -> Void) throws {
    let suite = "DuoSeekHotelStorePerformanceTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = HotelStore(defaults: defaults)
    try body(store, XCTUnwrap(store.hotels.first { $0.id == "ji:2000516" }))
  }
}
