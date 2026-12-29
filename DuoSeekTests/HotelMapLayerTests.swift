import MapKit
import XCTest

@testable import DuoSeek

@MainActor
final class HotelMapLayerTests: XCTestCase {
  func testVisibleOverviewTraversesIntermediateScalesInBothDirections() async throws {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let previous = scene.windows.first(where: \.isKeyWindow)
    let window = UIWindow(windowScene: scene)
    let map = nationalMap()
    let host = UIViewController()
    host.view = map
    window.rootViewController = host
    window.makeKeyAndVisible()
    defer {
      window.isHidden = true
      previous?.makeKey()
    }
    map.layoutIfNeeded()

    let hotels = HotelStore().hotels
    let hotel = try XCTUnwrap(hotels.first { $0.brand == .atHouse })
    let coordinator = HotelMapView(
      hotels: hotels, selectedHotelID: nil, command: nil,
      onSelect: { _ in }, onRegionChange: { _ in }).makeCoordinator()
    map.setRegion(MKCoordinateRegion(
      center: hotel.coordinate, span: .init(latitudeDelta: 0.025, longitudeDelta: 0.025)),
      animated: false)
    for results in [hotels, [hotel]] {
      coordinator.hotelLayer.update(hotels: results, selectedID: nil, in: map)
      let start = map.visibleMapRect.width
      coordinator.perform(.fit, in: map)
      var widths = [Double]()
      let deadline = ContinuousClock.now + .seconds(4)
      while ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(20))
        let width = map.visibleMapRect.width
        widths.append(width)
        if widths.count > 4, width != start, widths.suffix(4).allSatisfy({ $0 == width }) { break }
      }
      let end = map.visibleMapRect.width
      let lower = min(start, end), upper = max(start, end)
      XCTAssertGreaterThan(upper / lower, 100)
      if !UIAccessibility.isReduceMotionEnabled {
        let intermediate = Set(widths.filter { $0 > lower * 1.05 && $0 < upper / 1.05 })
        XCTAssertGreaterThanOrEqual(intermediate.count, 3, "Overview should zoom continuously")
      }
      XCTAssertTrue(map.visibleMapRect.contains(coordinator.hotelLayer.hotelBounds))
    }

    // A new user interaction must leave the camera where the zoom was interrupted.
    if !UIAccessibility.isReduceMotionEnabled {
      coordinator.hotelLayer.update(hotels: hotels, selectedID: nil, in: map)
      coordinator.perform(.fit, in: map)
      try await Task.sleep(for: .milliseconds(250))
      coordinator.cancelOverview()
      let stopped = map.visibleMapRect
      try await Task.sleep(for: .milliseconds(150))
      XCTAssertTrue(MKMapRectEqualToRect(map.visibleMapRect, stopped))
      XCTAssertFalse(stopped.contains(coordinator.hotelLayer.hotelBounds))
    }
  }

  func testOverviewFitsTheWholeFilterBeforeAndAfterIndexing() async throws {
    let store = HotelStore()
    store.filter.brands = [.light, .atourS]
    let hotels = store.filteredHotels
    let first = try XCTUnwrap(hotels.first)
    let map = nationalMap()
    map.insetsLayoutMarginsFromSafeArea = false
    map.layoutMargins = UIEdgeInsets(top: 64, left: 8, bottom: 112, right: 12)
    let framing = UIEdgeInsets(top: 64, left: 24, bottom: 380, right: 84)
    let coordinator = HotelMapView(
      hotels: hotels, selectedHotelID: nil, command: nil,
      attributionMargins: map.layoutMargins, contentInsets: framing,
      onSelect: { _ in }, onRegionChange: { _ in }).makeCoordinator()
    coordinator.updateAnnotations(in: map)
    let bounds = coordinator.hotelLayer.hotelBounds
    XCTAssertTrue(hotels.allSatisfy { bounds.contains(MKMapPoint($0.coordinate)) })
    coordinator.perform(.fit, in: map)
    try await waitForTotal(hotels.count, in: map)
    XCTAssertTrue(MKMapRectEqualToRect(coordinator.hotelLayer.hotelBounds, bounds))

    // Zoom in so that the active pins no longer include the whole filter.
    map.setRegion(MKCoordinateRegion(
      center: first.coordinate, span: .init(latitudeDelta: 0.02, longitudeDelta: 0.02)),
      animated: false)
    coordinator.hotelLayer.refresh(in: map)
    XCTAssertLessThan(pins(in: map).reduce(0) { $0 + $1.count }, hotels.count)
    coordinator.perform(.fit, in: map)
    let usable = map.bounds.inset(by: framing)
    let outside = hotels.filter { !usable.contains(map.convert($0.coordinate, toPointTo: map)) }
    XCTAssertTrue(outside.isEmpty, "\(outside.count) hotels outside the usable map area")
    coordinator.hotelLayer.refresh(in: map)
    try await waitForTotal(hotels.count, in: map)
  }

  func testChangingSheetHeightFramesHotelWithoutMovingMapAttribution() throws {
    let hotel = try XCTUnwrap(HotelStore().hotels.first)
    let map = nationalMap()
    let margins = UIEdgeInsets(top: 64, left: 8, bottom: 112, right: 12)
    map.insetsLayoutMarginsFromSafeArea = false
    map.layoutMargins = margins
    let coordinator = HotelMapView(
      hotels: [hotel], selectedHotelID: nil, command: nil, attributionMargins: margins,
      onSelect: { _ in }, onRegionChange: { _ in }).makeCoordinator()
    coordinator.updateAnnotations(in: map)

    for bottom: CGFloat in [150, 450, 380, 150] {
      coordinator.parent.contentInsets.bottom = bottom
      coordinator.perform(.fit, in: map)

      let usable = map.bounds.inset(by: coordinator.parent.contentInsets)
      let point = map.convert(hotel.coordinate, toPointTo: map)
      XCTAssertEqual(point.x, usable.midX, accuracy: 2)
      XCTAssertEqual(point.y, usable.midY, accuracy: 2)
      XCTAssertEqual(map.layoutMargins, margins)
    }
  }

  func testOverviewUsesUpdatedSingleHotelAndIgnoresAnEmptyResult() throws {
    let store = HotelStore()
    let map = nationalMap()
    let coordinator = HotelMapView(
      hotels: store.hotels, selectedHotelID: nil, command: nil,
      onSelect: { _ in }, onRegionChange: { _ in }).makeCoordinator()
    coordinator.updateAnnotations(in: map)
    coordinator.perform(.fit, in: map)
    XCTAssertTrue(map.visibleMapRect.contains(coordinator.hotelLayer.hotelBounds))

    store.filter.brands = [.atHouse]
    let hotel = try XCTUnwrap(store.filteredHotels.first)
    coordinator.hotelLayer.update(hotels: store.filteredHotels, selectedID: nil, in: map)
    coordinator.perform(.fit, in: map)
    XCTAssertTrue(map.visibleMapRect.contains(MKMapPoint(hotel.coordinate)))
    XCTAssertLessThan(map.region.span.longitudeDelta, 0.1)
    let previous = map.visibleMapRect
    coordinator.hotelLayer.update(hotels: [], selectedID: nil, in: map)
    coordinator.perform(.fit, in: map)
    XCTAssertTrue(MKMapRectEqualToRect(map.visibleMapRect, previous))
  }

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
