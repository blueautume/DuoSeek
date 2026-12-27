import MapKit
import XCTest

@testable import DuoSeek

@MainActor
final class HotelMapLayerTests: XCTestCase {
  func testNationalPinsKeepCountsSelectionAndNativeClusterGeometry() async throws {
    let hotels = HotelStore().hotels
    let map = nationalMap()
    let layer = HotelMapLayer()
    layer.update(hotels: hotels, selectedID: nil, in: map)
    try await waitForTotal(hotels.count, in: map)
    let original = pins(in: map)
    XCTAssertLessThan(original.count, 256)
    XCTAssertGreaterThan(original.count, 1)
    let largest = try XCTUnwrap(original.max { $0.count < $1.count })
    XCTAssertGreaterThan(largest.count, 1)
    let other = try XCTUnwrap(original.first { $0 !== largest })
    let native = MKClusterAnnotation(memberAnnotations: [largest, other])
    let summary = HotelMapPin.summary(of: native)
    XCTAssertEqual(summary.count, largest.count + other.count)
    XCTAssertTrue(summary.bounds.contains(largest.bounds))
    XCTAssertTrue(summary.bounds.contains(other.bounds))

    let selected = try XCTUnwrap(hotels.first { $0.id == "ji:2000516" })
    layer.update(hotels: hotels, selectedID: selected.id, in: map)
    let selectedPin = try XCTUnwrap(layer.selectedAnnotation)
    XCTAssertEqual(selectedPin.hotel, selected)
    XCTAssertTrue(selectedPin.isSelected)
    XCTAssertEqual(pins(in: map).filter { !$0.isSelected }.reduce(0) { $0 + $1.count }, hotels.count - 1)
    layer.update(hotels: hotels, selectedID: nil, in: map)
    XCTAssertNil(layer.selectedAnnotation)
    XCTAssertEqual(pins(in: map).reduce(0) { $0 + $1.count }, hotels.count)
    XCTAssertFalse(pins(in: map).contains { $0.isSelected })
  }

  func testSmallPansPreservePinIdentityAndLargePansRefreshCoverage() async throws {
    let hotels = HotelStore().hotels
    let map = nationalMap()
    let layer = HotelMapLayer()
    layer.update(hotels: hotels, selectedID: nil, in: map)
    try await waitForTotal(hotels.count, in: map)

    for id in ["ji:2000516", "ji:0100206", "ji:3130093"] {
      let hotel = try XCTUnwrap(hotels.first { $0.id == id })
      let point = MKMapPoint(hotel.coordinate)
      let area = MKMapRect(x: point.x - 1_000, y: point.y - 1_000, width: 2_000, height: 2_000)
      map.setVisibleMapRect(area, animated: false)
      layer.refresh(in: map)
      let local = pins(in: map)
      XCTAssertTrue(local.contains { $0.hotel?.id == id }, id)
      XCTAssertLessThan(local.count, 256)
      let before = Set(local.map(ObjectIdentifier.init))
      map.setVisibleMapRect(map.visibleMapRect.offsetBy(dx: 10, dy: 10), animated: false)
      layer.refresh(in: map)
      layer.update(hotels: hotels, selectedID: nil, in: map)
      XCTAssertEqual(Set(pins(in: map).map(ObjectIdentifier.init)), before)
    }
    layer.reset()
    XCTAssertTrue(pins(in: map).isEmpty)
  }

  func testRapidFilteringCannotRestoreObsoletePinsOrSelection() async throws {
    let hotels = HotelStore().hotels
    let ji = hotels.filter { $0.brand == .ji }
    let map = nationalMap()
    let layer = HotelMapLayer()
    let unrelated = MKPointAnnotation()
    unrelated.coordinate = map.centerCoordinate
    map.addAnnotation(unrelated)
    layer.update(hotels: hotels, selectedID: "200003", in: map)
    layer.update(hotels: ji, selectedID: "200003", in: map)
    try await waitForTotal(ji.count, in: map)
    XCTAssertNil(layer.selectedAnnotation)
    layer.update(hotels: hotels, selectedID: nil, in: map)
    layer.update(hotels: Array(ji.prefix(2)), selectedID: nil, in: map)
    try await Task.sleep(for: .milliseconds(250))
    XCTAssertEqual(Set(pins(in: map).compactMap { $0.hotel?.id }), Set(ji.prefix(2).map(\.id)))
    XCTAssertEqual(pins(in: map).count, 2)
    layer.update(hotels: [], selectedID: nil, in: map)
    XCTAssertTrue(pins(in: map).isEmpty)
    XCTAssertTrue(map.annotations.contains { $0 === unrelated })
  }

  private func nationalMap() -> MKMapView {
    let map = MKMapView(frame: CGRect(x: 0, y: 0, width: 430, height: 932))
    map.setRegion(MKCoordinateRegion(
      center: CLLocationCoordinate2D(latitude: 35, longitude: 105),
      span: MKCoordinateSpan(latitudeDelta: 40, longitudeDelta: 68)), animated: false)
    return map
  }

  private func pins(in map: MKMapView) -> [HotelMapPin] {
    map.annotations.compactMap { $0 as? HotelMapPin }
  }

  private func waitForTotal(_ total: Int, in map: MKMapView) async throws {
    let deadline = ContinuousClock.now + .seconds(5)
    while pins(in: map).reduce(0, { $0 + $1.count }) != total, ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(20))
    }
    XCTAssertEqual(pins(in: map).reduce(0) { $0 + $1.count }, total)
  }
}
