import MapKit
import SwiftUI
import XCTest

@testable import DuoSeek

@MainActor
final class BrandPinRenderingTests: XCTestCase {
  private func sample(_ ids: [String]) throws -> [Hotel] {
    let catalog = HotelStore().hotels
    return try ids.map { id in try XCTUnwrap(catalog.first { $0.id == id }, id) }
  }

  private func show(_ host: UIViewController) throws -> UIWindow {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap {
      $0 as? UIWindowScene
    }.first)
    let window = UIWindow(windowScene: scene)
    window.frame = scene.coordinateSpace.bounds
    window.rootViewController = host
    window.isHidden = false
    host.view.layoutIfNeeded()
    return window
  }

  private func capture(_ view: UIView, named name: String) {
    let image = UIGraphicsImageRenderer(size: view.bounds.size).image { _ in
      _ = view.drawHierarchy(in: view.bounds, afterScreenUpdates: true)
    }
    let attachment = XCTAttachment(image: image)
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  func testReusedBrandPinsInLightAndDarkAppearance() throws {
    let hotels = try sample([
      "marriott:XMNSI", "hilton:XMNHIHI", "jinjiang:WYN3610011", "3100075",
      "bth:R57301", "bth:M57303", "bth:UC0041", "jinjiang:JJ60566",
    ])
    XCTAssertEqual(hotels.map(\.brand.shortName),
                   ["喜来", "希尔", "维也", "AT", "睿柏", "如家", "逸扉", "锦江"])
    let host = UIViewController()
    let window = try show(host)
    defer { window.isHidden = true }

    // Position the actual MapKit markers independently of map tiles and camera zoom.
    // Each row shows the ordinary and selected reuse pools beside the source name.
    let sheet = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: CGFloat(hotels.count * 100)))
    sheet.backgroundColor = .systemGroupedBackground
    host.view.addSubview(sheet)
    for style in [UIUserInterfaceStyle.light, .dark] {
      window.overrideUserInterfaceStyle = style
      sheet.subviews.forEach { $0.removeFromSuperview() }
      for (row, hotel) in hotels.enumerated() {
        let previous = hotels[(row + hotels.count - 1) % hotels.count]
        let y = CGFloat(row * 100 + 62)
        for selected in [false, true] {
          let marker = HotelMarkerView(
            annotation: HotelMapPin(hotel: previous, selected: selected),
            reuseIdentifier: selected ? HotelMarkerView.selectedReuseID : HotelMarkerView.reuseID)
          sheet.addSubview(marker)
          marker.configure(previous)
          marker.prepareForDisplay()
          let originalScale = marker.transform.a
          func glyph() -> UIImage? {
            selected ? marker.selectedGlyphImage ?? marker.glyphImage : marker.glyphImage
          }
          let previousGlyph = glyph()

          marker.prepareForReuse()
          marker.annotation = HotelMapPin(hotel: hotel, selected: selected)
          marker.configure(hotel)
          marker.prepareForDisplay()
          XCTAssertEqual(marker.transform.a, originalScale, accuracy: 0.001)
          XCTAssertGreaterThan(originalScale, 1)
          marker.setSelected(selected, animated: false)
          marker.center = CGPoint(x: selected ? 120 : 44, y: selected ? y + 10 : y - 10)
          let traits = marker.traitCollection
          XCTAssertEqual(marker.markerTintColor?.resolvedColor(with: traits),
                         UIColor(hotel.brand.color).resolvedColor(with: traits), hotel.id)
          XCTAssertEqual(marker.clusteringIdentifier, selected ? nil : HotelMarkerView.groupID)
          XCTAssertEqual((marker.annotation as? HotelMapPin)?.title, hotel.name)
          XCTAssertTrue(marker.accessibilityLabel?.contains(hotel.name) == true, hotel.id)
          if let image = glyph() {
            XCTAssertFalse(image.size == .zero, hotel.id)
            if let previousGlyph, previous.brand.shortName != hotel.brand.shortName {
              XCTAssertNotEqual(image.pngData(), previousGlyph.pngData(), hotel.id)
            }
          } else {
            XCTAssertEqual(marker.glyphText, hotel.brand.shortName, hotel.id)
          }
        }

        let caption = UILabel(frame: CGRect(x: 172, y: y - 52, width: 204, height: 80))
        caption.font = .systemFont(ofSize: 14)
        caption.numberOfLines = 0
        caption.text = "\(hotel.brand.shortName) · \(hotel.brand.name)\n\(hotel.name)"
        sheet.addSubview(caption)
      }
      window.layoutIfNeeded()
      capture(sheet, named: style == .light ? "品牌标记浅色（普通、选中）" : "品牌标记深色（普通、选中）")
    }
  }

  func testOrdinaryPinsNearSheratonXiamen() async throws {
    let hotels = try sample([
      "marriott:XMNSI", "jinjiang:WYN3610011", "3502049", "hworld:9001167", "bth:AY2561",
    ])
    let host = UIHostingController(rootView: HotelMapView(
      hotels: hotels, selectedHotelID: nil, command: nil, contentInsets: .zero,
      onSelect: { _ in }, onRegionChange: { _ in }))
    let window = try show(host)
    defer { window.isHidden = true }
    let map = try XCTUnwrap(findMap(in: host.view))
    let bounds = hotels.reduce(MKMapRect.null) {
      $0.union(HotelMapPin(hotel: $1, selected: false).bounds)
    }
    map.setVisibleMapRect(bounds, edgePadding: UIEdgeInsets(top: 106, left: 72, bottom: 84, right: 72),
                          animated: false)

    // Wait for native annotation views only. Tile loading can be offline.
    func visiblePins() -> [HotelMarkerView] {
      map.annotations.compactMap { map.view(for: $0) as? HotelMarkerView }.filter {
        !$0.isHidden && $0.alpha > 0 && map.bounds.intersects($0.convert($0.bounds, to: map))
      }
    }
    for _ in 0..<60 {
      if visiblePins().count == hotels.count { break }
      try await Task.sleep(for: .milliseconds(50))
    }
    let pins = visiblePins()
    capture(map, named: "厦门喜来登与江头地铁站附近的普通标记")
    XCTAssertGreaterThanOrEqual(pins.count, 3)
    let sheraton = try XCTUnwrap(pins.first {
      ($0.annotation as? HotelMapPin)?.hotel?.id == hotels[0].id
    })
    XCTAssertFalse(sheraton.isSelected)
    XCTAssertGreaterThan(sheraton.transform.a, 1.1)
    XCTAssertEqual(sheraton.clusteringIdentifier, HotelMarkerView.groupID)
    XCTAssertTrue(sheraton.accessibilityLabel?.contains(hotels[0].name) == true)
  }

  private func findMap(in view: UIView) -> MKMapView? {
    if let map = view as? MKMapView { return map }
    for child in view.subviews {
      if let map = findMap(in: child) { return map }
    }
    return nil
  }
}
