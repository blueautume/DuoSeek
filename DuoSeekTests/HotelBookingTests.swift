import Foundation
import XCTest

@testable import DuoSeek

@MainActor
final class HotelBookingTests: XCTestCase {
  private func destination(_ id: String) throws -> HotelBooking {
    let hotel = try XCTUnwrap(HotelStore().hotels.first { $0.id == id })
    // Just after midnight on New Year's Day in Shanghai.
    let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-31T16:01:00Z"))
    return HotelBooking(hotel: hotel, now: now)
  }

  private func query(_ url: URL, _ key: String) throws -> String {
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
    return try XCTUnwrap(items?.first { $0.name == key }?.value)
  }

  func testAtourCopiesTheFullNameBeforeLaunchingWithoutPageOrParameters() async throws {
    for (id, name) in [
      ("330403", "嘉兴南湖世贸中心亚朵酒店"), ("510115", "成都太古里亚朵S酒店"),
    ] {
      let target = try destination(id)
      var events: [String] = []
      let opened = await target.open(.app, copyHotelName: { events.append($0) }) { url in
        events.append(url.absoluteString)
        return true
      }
      XCTAssertTrue(opened)
      XCTAssertEqual(events, [name, "atourlife://"])

      events.removeAll()
      let fallback = await target.open(.app, copyHotelName: { events.append($0) }) { url in
        events.append(url.absoluteString)
        return url.scheme == "https"
      }
      XCTAssertTrue(fallback)
      XCTAssertEqual(
        events, [name, "atourlife://", "https://mobile.yaduo.com/atour/hotel/detail?id=\(id)"])
    }
  }

  func testAtourWeChatLinkEncodesExactlyOneHotelQuery() throws {
    for id in ["5401012", "200003", "6505001"] {
      let target = try destination(id)
      let weChat = try XCTUnwrap(target.weChatURL)
      XCTAssertEqual(weChat.scheme, "weixin")
      XCTAssertEqual(weChat.host, "dl")
      XCTAssertEqual(weChat.path(percentEncoded: true), "/business/")
      XCTAssertEqual(try query(weChat, "appid"), "wx42c1491feb6d12a1")
      XCTAssertEqual(try query(weChat, "path"), "subpacks/NormalModule/HotelDetails/HotelDetails")
      XCTAssertEqual(try query(weChat, "query"), "chainId=\(id)")
      XCTAssertTrue(weChat.absoluteString.contains("query=chainId%3D\(id)"))
      XCTAssertEqual(try query(target.webURL, "id"), id)
    }
  }

  func testJiPreservesLeadingZeroAndLocalDatesOnAllRoutes() throws {
    let target = try destination("ji:0100206")
    let mini = try XCTUnwrap(target.weChatURL)
    XCTAssertEqual(try query(mini, "appid"), "wx286efc12868f2559")
    XCTAssertEqual(try query(mini, "path"), "packages/booking/pages/hotel/detail/index")
    XCTAssertEqual(try query(mini, "query"),
      "hotelId=0100206&checkInDate=2027-01-01&checkOutDate=2027-01-02&dayCount=1")
    let app = try XCTUnwrap(target.appURL)
    XCTAssertEqual(app.scheme, "hanting")
    XCTAssertEqual(app.host?.lowercased(), "hotel")
    XCTAssertEqual(app.path, "/Detail")
    XCTAssertEqual(try query(app, "hotelid"), "0100206")
    XCTAssertEqual(try query(app, "checkindate"), "2027/01/01")
    XCTAssertEqual(try query(app, "checkoutdate"), "2027/01/02")
    XCTAssertEqual(try query(target.webURL, "hotelId"), "0100206")
    XCTAssertEqual(try query(target.webURL, "checkInDate"), "2027-01-01")
    XCTAssertEqual(try query(target.webURL, "checkOutDate"), "2027-01-02")
  }

  func testWeChatHuazhuAndDirectWebsiteNeverCopyTheName() async throws {
    let unexpectedCopy: (String) -> Void = { XCTFail("Unexpected copy of \($0)") }
    let choices: [(String, HotelBooking.Route)] = [
      ("5401012", .weChat), ("ji:3130093", .app), ("ji:3130093", .weChat),
    ]
    for (id, route) in choices {
      let booking = try destination(id)
      let app = try XCTUnwrap(route == .weChat ? booking.weChatURL : booking.appURL)
      var calls: [URL] = []
      let accepted = await booking.open(route, copyHotelName: unexpectedCopy) { url in
        calls.append(url)
        return true
      }
      XCTAssertTrue(accepted)
      XCTAssertEqual(calls, [app])

      calls.removeAll()
      let fallback = await booking.open(route, copyHotelName: unexpectedCopy) { url in
        calls.append(url)
        return url.scheme == "https"
      }
      XCTAssertTrue(fallback)
      XCTAssertEqual(calls, [app, booking.webURL])

      calls.removeAll()
      let manual = await booking.open(.web, copyHotelName: unexpectedCopy) { url in
        calls.append(url)
        return true
      }
      XCTAssertTrue(manual)
      XCTAssertEqual(calls, [booking.webURL])

      calls.removeAll()
      let failed = await booking.open(route, copyHotelName: unexpectedCopy) { url in
        calls.append(url)
        return false
      }
      XCTAssertFalse(failed)
      XCTAssertEqual(calls, [app, booking.webURL])
    }
  }
}
