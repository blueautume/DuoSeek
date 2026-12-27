import MapKit
import SwiftUI
import XCTest

@testable import DuoSeek

@MainActor
final class BrandPinRenderingTests: XCTestCase {
  func testReusedBrandPinsInLightAndDarkAppearance() throws {
    let catalog = HotelStore().hotels
    let ids = [
      "bth:R57301", "bth:M57303", "bth:UC0041", "jinjiang:JJ60566",
      "jinjiang:WYN1481732", "3100075",
    ]
    let hotels = try ids.map { id in try XCTUnwrap(catalog.first { $0.id == id }, id) }
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap {
      $0 as? UIWindowScene
    }.first)
    let window = UIWindow(windowScene: scene)
    let host = UIViewController()
    window.rootViewController = host
    window.isHidden = false
    defer { window.isHidden = true }

    // Position the actual MapKit markers independently of map tiles and camera zoom.
    // Each row shows the ordinary and selected reuse pools beside the source name.
    let sheet = UIView(frame: CGRect(x: 0, y: 0, width: 370, height: 600))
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
          let previousGlyph = marker.glyphImage

          marker.prepareForReuse()
          marker.annotation = HotelMapPin(hotel: hotel, selected: selected)
          marker.configure(hotel)
          marker.prepareForDisplay()
          marker.setSelected(selected, animated: false)
          marker.center = CGPoint(x: selected ? 91 : 32, y: selected ? y + 10 : y - 10)
          let traits = marker.traitCollection
          XCTAssertEqual(marker.markerTintColor?.resolvedColor(with: traits),
                         UIColor(hotel.brand.color).resolvedColor(with: traits), hotel.id)
          XCTAssertEqual(marker.clusteringIdentifier, selected ? nil : HotelMarkerView.groupID)
          XCTAssertEqual((marker.annotation as? HotelMapPin)?.title, hotel.name)
          XCTAssertTrue(marker.accessibilityLabel?.contains(hotel.name) == true, hotel.id)
          if let image = marker.glyphImage {
            XCTAssertFalse(image.size == .zero, hotel.id)
            if let previousGlyph, previous.brand.shortName != hotel.brand.shortName {
              XCTAssertNotEqual(image.pngData(), previousGlyph.pngData(), hotel.id)
            }
          } else {
            XCTAssertEqual(marker.glyphText, hotel.brand.shortName, hotel.id)
          }
        }

        let caption = UILabel(frame: CGRect(x: 136, y: y - 52, width: 224, height: 80))
        caption.font = .systemFont(ofSize: 14)
        caption.numberOfLines = 0
        caption.text = "\(hotel.brand.shortName) · \(hotel.brand.name)\n\(hotel.name)"
        sheet.addSubview(caption)
      }
      window.layoutIfNeeded()
      let image = UIGraphicsImageRenderer(size: sheet.bounds.size).image { _ in
        XCTAssertTrue(sheet.drawHierarchy(in: sheet.bounds, afterScreenUpdates: true))
      }
      let attachment = XCTAttachment(image: image)
      attachment.name = style == .light ? "品牌标记浅色（普通、选中）" : "品牌标记深色（普通、选中）"
      attachment.lifetime = .keepAlways
      add(attachment)
    }
  }
}
