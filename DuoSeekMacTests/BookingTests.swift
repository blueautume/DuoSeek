import XCTest

@testable import DuoSeekMac

@MainActor
final class BookingTests: XCTestCase {
  private func hotel(_ id: String) throws -> Hotel {
    try XCTUnwrap(HotelStore().hotels.first { $0.id == id })
  }

  func testMenuUsesAvailableAppsAndKeepsEachPartnerChannel() throws {
    let atour = try XCTUnwrap(hotel("5401012").bookingDestinations.first)
    XCTAssertEqual(MacBookingAction.options(for: atour) { _ in false }, [.website, .copyName])
    XCTAssertEqual(MacBookingAction.options(for: atour) { _ in true },
                   [.website, .app, .miniProgram, .searchInWeChat])

    let shared = try hotel("hilton:SHATZHX").bookingDestinations
    let hilton = try XCTUnwrap(shared.first { $0.group == .hilton })
    let jinjiang = try XCTUnwrap(shared.first { $0.group == .jinjiang })
    XCTAssertEqual(hilton.weChatURL?.scheme, "https")
    XCTAssertEqual(MacBookingAction.options(for: hilton) { _ in false },
                   [.website, .miniProgram, .copyName])
    XCTAssertNotEqual(hilton.webURL, jinjiang.webURL)
    XCTAssertEqual(MacBookingAction.options(for: jinjiang) { $0.scheme == "weixin" },
                   [.website, .miniProgram, .searchInWeChat])
  }

  func testAppAndMiniProgramUseTheSelectedHotelWebsiteWhenOpeningFails() async throws {
    let property = try hotel("5401012")
    let booking = try XCTUnwrap(property.bookingDestinations.first)
    for action in [MacBookingAction.app, .miniProgram] {
      var names: [String] = []
      var urls: [URL] = []
      let result = await action.perform(
        booking: booking, hotelName: property.name, copy: { names.append($0); return true }
      ) { urls.append($0); return $0 == booking.webURL }
      let preferred = try XCTUnwrap(action == .app ? booking.appURL : booking.weChatURL)
      XCTAssertEqual(urls, [preferred, booking.webURL])
      XCTAssertEqual(names, action == .app ? [property.name] : [])
      XCTAssertEqual(result, action == .app ? .copiedName : .opened)
    }
  }

  func testManualWeChatSearchCopiesBeforeLaunchAndFallsBackToTheRightWebsite() async throws {
    let property = try hotel("ihg:SHAPD")
    let booking = try XCTUnwrap(property.bookingDestinations.first)
    XCTAssertEqual(MacBookingAction.options(for: booking) { _ in true }, [.website, .searchInWeChat])
    var events: [String] = []
    let accepted = await MacBookingAction.searchInWeChat.perform(
      booking: booking, hotelName: property.name, copy: { events.append($0); return true }
    ) { events.append($0.absoluteString); return true }
    XCTAssertEqual(events, [property.name, "weixin://"])
    XCTAssertEqual(accepted, .searchInMiniProgram("洲际优悦会"))

    events.removeAll()
    let result = await MacBookingAction.searchInWeChat.perform(
      booking: booking, hotelName: property.name, copy: { events.append($0); return true }
    ) { events.append($0.absoluteString); return false }
    XCTAssertEqual(events, [property.name, "weixin://", booking.webURL.absoluteString])
    XCTAssertEqual(result, .openFailed(booking.webURL))

    let failure = await MacBookingAction.searchInWeChat.perform(
      booking: booking, hotelName: property.name, copy: { _ in false }
    ) { _ in XCTFail("A failed copy must keep the hotel visible"); return true }
    XCTAssertEqual(failure, .copyFailed)
  }
}
