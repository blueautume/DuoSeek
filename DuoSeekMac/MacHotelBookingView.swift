import AppKit
import SwiftUI

enum MacBookingAction: Hashable {
  case website, app, miniProgram, searchInWeChat, copyName

  static let weChat = URL(string: "weixin://")!

  static func options(for booking: HotelBooking, canOpen: (URL) -> Bool) -> [Self] {
    var actions: [Self] = [.website]
    if let app = booking.appURL, canOpen(app) { actions.append(.app) }
    if let link = booking.weChatURL, link.scheme == "https" || canOpen(link) {
      actions.append(.miniProgram)
    }
    actions.append(canOpen(weChat) ? .searchInWeChat : .copyName)
    return actions
  }

  func label(for group: HotelGroup) -> String {
    switch self {
    case .website: "打开门店网页"
    case .app: group == .atour ? "复制店名并打开亚朵 App" : "打开华住会 App"
    case .miniProgram:
      group == .hilton ? "打开希尔顿微信引导页" : "通过\(group.miniProgramName)小程序查询"
    case .searchInWeChat: "复制店名并打开微信"
    case .copyName: "复制店名"
    }
  }

  enum Result: Equatable {
    case opened, copiedName, copyFailed, openFailed(URL)
    case searchInMiniProgram(String)
  }

  @MainActor
  func perform(
    booking: HotelBooking, hotelName: String,
    copy: (String) -> Bool, open: (URL) async -> Bool
  ) async -> Result {
    switch self {
    case .copyName:
      return copy(hotelName) ? .copiedName : .copyFailed
    case .searchInWeChat:
      guard copy(hotelName) else { return .copyFailed }
      if await open(Self.weChat) { return .searchInMiniProgram(booking.group.miniProgramName) }
      return await open(booking.webURL) ? .copiedName : .openFailed(booking.webURL)
    case .website, .app, .miniProgram:
      let route: HotelBooking.Route = switch self {
      case .app: .app
      case .miniProgram: .weChat
      default: .web
      }
      var copied: Bool?
      let opened = await booking.open(route, copyHotelName: { copied = copy($0) }, using: open)
      guard opened else { return .openFailed(booking.webURL) }
      if let copied { return copied ? .copiedName : .copyFailed }
      return .opened
    }
  }
}

struct MacHotelBookingView: View {
  let hotel: Hotel
  @State private var result: MacBookingAction.Result = .opened

  var body: some View {
    GroupBox {
      VStack(alignment: .leading, spacing: 8) {
        ForEach(hotel.bookingDestinations, id: \.group) { booking in
          Menu {
            ForEach(MacBookingAction.options(for: booking, canOpen: canOpen), id: \.self) { action in
              Button(action.label(for: booking.group)) { select(action, group: booking.group) }
            }
          } label: {
            Label("\(booking.group.name)官网", systemImage: "safari")
          } primaryAction: {
            select(.website, group: booking.group)
          }
          .help("打开官网，或点箭头选择其他预订方式")
          .accessibilityIdentifier("macBookHotel_\(booking.group.rawValue)")
        }
        switch result {
        case .opened: EmptyView()
        case .copiedName: Text("已复制完整店名").font(.caption)
        case .searchInMiniProgram(let name):
          Text("店名已复制。在微信的「\(name)」小程序中粘贴搜索。").font(.caption)
        case .copyFailed: Text("无法写入剪贴板，可选中上方店名复制。").font(.caption)
        case .openFailed(let url):
          Text("暂时无法打开预订页面，可复制网址到浏览器。").font(.caption)
          Text(url.absoluteString).font(.caption).textSelection(.enabled)
          Button("复制门店网址") { _ = copy(url.absoluteString) }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(4)
    } label: {
      Label("官方预订渠道", systemImage: "bed.double")
    }
  }

  private func canOpen(_ url: URL) -> Bool {
    NSWorkspace.shared.urlForApplication(toOpen: url) != nil
  }

  private func copy(_ value: String) -> Bool {
    NSPasteboard.general.clearContents()
    return NSPasteboard.general.setString(value, forType: .string)
  }

  private func select(_ action: MacBookingAction, group: HotelGroup) {
    // A window can stay open overnight. Resolve this channel with today's dates.
    guard let booking = hotel.bookingDestinations.first(where: { $0.group == group }) else { return }
    Task { @MainActor in
      result = await action.perform(booking: booking, hotelName: hotel.name, copy: copy) { url in
        guard canOpen(url) else { return false }
        return NSWorkspace.shared.open(url)
      }
    }
  }
}
