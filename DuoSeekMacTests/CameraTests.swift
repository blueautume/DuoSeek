import AppKit
import MapKit
import XCTest

@testable import DuoSeekMac

@MainActor
final class CameraTests: XCTestCase {
  func testCenterCommandMovesImmediatelyWithoutWaitingForMapTiles() {
    let (map, coordinator) = makeMap()
    let beijing = CLLocationCoordinate2D(latitude: 39.9042, longitude: 116.4074)
    let school = CLLocationCoordinate2D(latitude: 30.812356, longitude: 120.914034)

    coordinator.perform(.center(beijing, span: 0.05), in: map)
    assertRegion(map.region, contains: beijing)
    XCTAssertLessThan(map.region.span.latitudeDelta, 0.2)

    // A second command must take effect synchronously even without a window,
    // rendered tiles, or an animation completion callback.
    coordinator.perform(.center(school, span: 0.04), in: map)
    assertRegion(map.region, contains: school)
    XCTAssertFalse(map.visibleMapRect.contains(MKMapPoint(beijing)))
    XCTAssertLessThan(map.region.span.latitudeDelta, 0.2)
    XCTAssertLessThan(map.region.span.longitudeDelta, 0.2)
  }

  func testZoomCommandsChangeScaleAndPreserveTheSelectedArea() {
    let (map, coordinator) = makeMap()
    let hotel = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
    coordinator.perform(.center(hotel, span: 0.08), in: map)
    let initial = map.visibleMapRect

    coordinator.perform(.zoomIn, in: map)
    let closer = map.visibleMapRect
    XCTAssertGreaterThan(closer.width, 0)
    XCTAssertGreaterThan(closer.height, 0)
    XCTAssertLessThan(closer.width, initial.width * 0.7)
    XCTAssertLessThan(closer.height, initial.height * 0.7)
    assertRegion(map.region, contains: hotel)

    coordinator.perform(.zoomOut, in: map)
    let restored = map.visibleMapRect
    XCTAssertGreaterThan(restored.width, closer.width * 1.5)
    XCTAssertGreaterThan(restored.height, closer.height * 1.5)
    XCTAssertEqual(restored.width, initial.width, accuracy: initial.width * 0.05)
    XCTAssertEqual(restored.height, initial.height, accuracy: initial.height * 0.05)
    assertRegion(map.region, contains: hotel)
  }

  private func makeMap() -> (MKMapView, MacHotelMapView.Coordinator) {
    let map = MKMapView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
    let parent = MacHotelMapView(
      hotels: [], selectedHotelID: nil, selectedPlace: nil, command: nil,
      onSelect: { _ in }, onSelectPlace: {}, onRegionChange: { _ in })
    return (map, parent.makeCoordinator())
  }

  private func assertRegion(
    _ region: MKCoordinateRegion, contains coordinate: CLLocationCoordinate2D,
    file: StaticString = #filePath, line: UInt = #line
  ) {
    XCTAssertTrue(CLLocationCoordinate2DIsValid(region.center), file: file, line: line)
    XCTAssertGreaterThan(region.span.latitudeDelta, 0, file: file, line: line)
    XCTAssertGreaterThan(region.span.longitudeDelta, 0, file: file, line: line)
    XCTAssertLessThanOrEqual(
      abs(region.center.latitude - coordinate.latitude), region.span.latitudeDelta / 2,
      file: file, line: line)
    XCTAssertLessThanOrEqual(
      abs(region.center.longitude - coordinate.longitude), region.span.longitudeDelta / 2,
      file: file, line: line)
  }
}
