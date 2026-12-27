import MapKit
import SwiftUI
import UniformTypeIdentifiers

struct HotelDetailView: View {
  let hotel: Hotel
  let store: HotelStore
  let origin: PlaceResult?
  let onClose: () -> Void
  let onContentHeight: (CGFloat) -> Void
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.openURL) private var openURL
  @Environment(\.verticalSizeClass) private var verticalSizeClass
  @State private var copied = false
  @State private var showBookingOptions = false
  @State private var failedBooking: HotelBooking?

  private var shareText: String {
    guard hotel.isApproximate else { return hotel.shareText }
    return "\(hotel.shareText)\n位置约略，请核对门店地址。"
  }

  private var distance: String? {
    guard let origin else { return nil }
    let meters = CLLocation(latitude: hotel.latitude, longitude: hotel.longitude).distance(
      from: CLLocation(latitude: origin.latitude, longitude: origin.longitude))
    return NearbyHotel(hotel: hotel, distance: meters).formattedDistance
  }

  var body: some View {
    MapDetailPanel(
      name: hotel.name, subtitle: "\(hotel.brand.name) · \(hotel.city)",
      shareText: shareText, compactTitle: "酒店详情",
      headerID: "hotelPanelHeader", titleID: "hotelPanelTitle", contentID: "hotelDetails",
      shareID: "shareHotel", closeID: "closeHotelDetails", onClose: onClose,
      onContentHeight: onContentHeight
    ) {
      DetailActionsLayout(stack: dynamicTypeSize.isAccessibilitySize) {
        Button {
          if hotel.isApproximate {
            openURL(hotel.mapURL)
          } else {
            openDirections(name: hotel.name, coordinate: hotel.coordinate)
          }
        } label: {
          Label(
            hotel.isApproximate ? "地图查找" : "导航",
            systemImage: hotel.isApproximate ? "map" : "arrow.triangle.turn.up.right.diamond.fill"
          ).detailActionLabel()
        }
        .mapPrimaryButton()
        .accessibilityIdentifier("navigateToHotel")
        bookingButton
      }
    } content: {
      VStack(alignment: .leading, spacing: 12) {
        if hotel.isApproximate {
          Label("位置约略，距离仅供参考。请在地图中核对门店地址。", systemImage: "location.magnifyingglass")
            .font(.subheadline).foregroundStyle(.primary.opacity(0.8))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("approximateHotelLocation")
        } else if let distance, let origin {
          Text("距\(origin.name)直线 \(distance)")
            .font(.subheadline).foregroundStyle(.primary.opacity(0.8))
        }
        HStack(spacing: 12) {
          Image(systemName: "mappin.and.ellipse")
            .foregroundStyle(.secondary).frame(width: 22).accessibilityHidden(true)
          Text(hotel.address)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
          Button {
            UIPasteboard.general.string = hotel.address
            copied = true
          } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
              .frame(width: 44, height: 44).contentShape(Rectangle())
          }
          .accessibilityLabel(copied ? "已复制地址" : "复制地址")
          .accessibilityIdentifier("copyHotelAddress")
        }
        if let phone = hotel.phone, let url = hotel.telephoneURL {
          Divider()
          VStack(alignment: .leading, spacing: 2) {
            Link(destination: url) {
              HStack(spacing: 12) {
                Image(systemName: "phone").frame(width: 22)
                Text(phone).fixedSize(horizontal: false, vertical: true)
              }
              .frame(minHeight: 44)
            }
            .accessibilityIdentifier("hotelPhone")
            if hotel.hasHistoricalPhone {
              Text("历史号码，尚未复核。").font(.caption).foregroundStyle(.primary.opacity(0.8))
            }
          }
        }
        Divider()
        if hotel.listingSource == "detail_only" {
          Text("采集时仅官网详情页可查，出发前请确认营业状态。")
            .font(.caption).foregroundStyle(.primary.opacity(0.8))
        }
        Text("目录更新于 \(store.snapshotDate(for: hotel)) · 营业及预订信息以官方为准")
          .font(.caption).foregroundStyle(.primary.opacity(0.8))
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityIdentifier("hotelSnapshot")
      }
    }
    .alert(
      "暂时无法打开预订页面",
      isPresented: Binding(
        get: { failedBooking != nil },
        set: { if !$0 { failedBooking = nil } }
      ),
      presenting: failedBooking
    ) { destination in
      Button("复制门店链接") { UIPasteboard.general.url = destination.webURL }
      Button("取消", role: .cancel) {}
    } message: { destination in
      Text("可复制\(destination.group.name)的门店链接，在浏览器中打开。")
    }
  }

  private var bookingButton: some View {
    let destinations = hotel.bookingDestinations
    let multiple = destinations.count > 1
    let title = switch hotel.brand.group {
    case .atour: "亚朵预订"
    case .hworld: "华住会预订"
    default: "官方预订"
    }
    return Button {
      showBookingOptions = true
    } label: {
      Label(multiple ? "官方预订" : title, systemImage: "bed.double.fill").detailActionLabel()
    }
    .mapSecondaryButton()
    .tint(colorScheme == .dark ? Color.primary : hotel.brand.color)
    .accessibilityLabel(multiple ? "选择官方预订渠道" : hotel.bookingLabel)
    .accessibilityIdentifier("bookHotel")
    .popover(isPresented: $showBookingOptions) {
      let expanded = multiple || dynamicTypeSize.isAccessibilitySize || verticalSizeClass == .compact
      HotelBookingOptions(
        hotelName: hotel.name, destinations: destinations, expanded: expanded,
        copyName: { copyHotelName(hotel.name) }
      ) { route, index in
        showBookingOptions = false
        openBooking(route, at: index)
      }
      .presentationCompactAdaptation(expanded ? .sheet : .popover)
      .presentationBackground(Color(uiColor: .secondarySystemGroupedBackground))
    }
    .contextMenu {
      ForEach(destinations.indices, id: \.self) { index in
        let group = destinations[index].group
        Button(multiple ? "打开\(group.name)门店网页" : "打开门店网页", systemImage: "safari") {
          openBooking(.web, at: index)
        }
      }
      Button("复制店名", systemImage: "doc.on.doc") {
        copyHotelName(hotel.name)
      }
    }
    .accessibilityAction(named: "打开门店网页") { openBooking(.web) }
  }

  private func copyHotelName(_ name: String) {
    UIPasteboard.general.setItems(
      [[UTType.utf8PlainText.identifier: name]], options: [.localOnly: true])
    copied = false
  }

  private func openBooking(_ route: HotelBooking.Route, at index: Int = 0) {
    // Resolve the chosen channel at tap time so dated links survive an overnight selection.
    let destinations = hotel.bookingDestinations
    guard destinations.indices.contains(index) else { return }
    let destination = destinations[index]
    Task { @MainActor in
      let opened = await destination.open(route, copyHotelName: copyHotelName) { url in
        await UIApplication.shared.open(url)
      }
      if !opened { failedBooking = destination }
    }
  }
}

private struct HotelBookingOptions: View {
  let hotelName: String
  let destinations: [HotelBooking]
  let expanded: Bool
  let copyName: () -> Void
  let select: (HotelBooking.Route, Int) -> Void
  @State private var copiedFor: Int?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    if expanded {
      VStack(spacing: 0) {
        MapCloseButton(id: "closeBookingOptions") { dismiss() }
          .tint(.primary)
          .frame(maxWidth: .infinity, alignment: .trailing)
          .padding([.top, .horizontal], 16)
        ScrollView { options }
          .scrollBounceBehavior(.basedOnSize)
          .accessibilityIdentifier("bookingOptions")
      }
      .frame(idealWidth: 440, idealHeight: 540)
    } else {
      ViewThatFits(in: .vertical) {
        options.fixedSize(horizontal: false, vertical: true)
        ScrollView { options }
      }
      .frame(idealWidth: 312)
    }
  }

  private var options: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(hotelName)
        .font(.headline).fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
        .padding(.vertical, 16)
      ForEach(destinations.indices, id: \.self) { index in
        let destination = destinations[index]
        let group = destination.group
        let multiple = destinations.count > 1
        Divider()
        if multiple {
          Text(group.name)
            .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 16)
        }
        if group == .hworld && destination.appURL != nil {
          Button { select(.app, index) } label: {
            row("打开华住会 App", icon: "arrow.up.forward.app")
          }
          .accessibilityIdentifier("openHworldApp")
          Divider()
        }
        if destination.weChatURL != nil {
          Button { select(.weChat, index) } label: {
            row("\(group.miniProgramName)微信小程序", icon: "message", hint: weChatHint(for: group))
          }
          .accessibilityIdentifier(group == .atour ? "微信小程序" : "openHotelWeChat_\(index)")
        } else {
          Button {
            copyName()
            copiedFor = index
            // This launches WeChat itself. No undocumented mini-program path is assumed.
            if let weChat = URL(string: "weixin://") {
              openURL(weChat) { _ in }
            }
          } label: {
            row(
              copiedFor == index ? "已复制店名" : "复制店名并打开微信",
              icon: copiedFor == index ? "checkmark" : "doc.on.doc",
              hint: "在微信打开「\(group.miniProgramName)」小程序，粘贴店名搜索"
            )
          }
          .accessibilityIdentifier("copyHotelName_\(index)")
        }
        if group == .atour && destination.appURL != nil {
          Divider()
          Button { select(.app, index) } label: {
            row("打开亚朵 App", icon: "doc.on.doc", hint: "自动复制店名，粘贴即可搜索")
          }
          .accessibilityIdentifier("openAtourApp")
        }
        Divider()
        Button { select(.web, index) } label: {
          row(multiple ? "打开\(group.name)门店网页" : "打开门店网页", icon: "safari")
        }
      }
    }
    .foregroundStyle(.primary)
    .buttonStyle(.plain)
    .padding(.horizontal, 20)
    .padding(.vertical, 6)
  }

  private func weChatHint(for group: HotelGroup) -> String? {
    switch group {
    case .jinjiang, .hworld: "若未定位到这家门店，可改用下方网页"
    case .hilton: "先打开希尔顿官方页面，再按提示前往微信"
    default: nil
    }
  }

  private func row(_ title: String, icon: String, hint: String? = nil) -> some View {
    HStack(spacing: 12) {
      if !dynamicTypeSize.isAccessibilitySize {
        Image(systemName: icon).frame(width: 24).accessibilityHidden(true)
      }
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.body.weight(.medium))
        if let hint { Text(hint).font(.subheadline).foregroundStyle(.primary.opacity(0.8)) }
      }
      .fixedSize(horizontal: false, vertical: true)
    }
    .multilineTextAlignment(.leading)
    .padding(.vertical, 12)
    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
    .contentShape(Rectangle())
  }
}

extension View {
  func hotelFavoriteMenu(hotel: Hotel, store: HotelStore) -> some View {
    let action = store.favorites.contains(hotel.id) ? "取消收藏" : "收藏酒店"
    return contextMenu {
      Button(action) { store.toggleFavorite(hotel) }
        .accessibilityIdentifier("toggleHotelFavorite")
    }
    .accessibilityAction(named: Text(action)) { store.toggleFavorite(hotel) }
  }
}

struct PlaceDetailView: View {
  let place: PlaceResult
  let nearbyCount: Int
  let radius: Double
  let onClose: () -> Void
  let onExpand: () -> Void
  let onNearby: () -> Void
  @State private var copied = false
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    MapDetailPanel(
      name: place.name, subtitle: place.category ?? "地点", shareText: place.shareText,
      compactTitle: "地点详情", headerID: "placePanelHeader", titleID: "placePanelTitle",
      contentID: "placeDetails", shareID: "sharePlace", closeID: "closePlaceDetails", onClose: onClose
    ) {
      DetailActionsLayout(stack: dynamicTypeSize.isAccessibilitySize) {
        Button(action: onNearby) {
          Label("附近酒店", systemImage: "bed.double.fill")
            .detailActionLabel()
        }
        .mapPrimaryButton()
        .accessibilityIdentifier("nearbyAtour")

        Button {
          openDirections(name: place.name, coordinate: place.coordinate)
        } label: {
          Label("导航", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
            .detailActionLabel()
        }
        .mapSecondaryButton()
        .accessibilityLabel("导航到\(place.name)")
        .accessibilityIdentifier("navigateToPlace")
      }
    } content: {
      Text("\(Int(radius / 1_000))公里内 \(nearbyCount) 家 · 按直线距离查看")
        .font(.subheadline).foregroundStyle(.secondary)
      Button(action: onExpand) {
        HStack {
          Text("查看更多信息")
          Spacer()
          Image(systemName: "chevron.up").font(.caption.weight(.semibold))
        }
        .font(.subheadline.weight(.medium))
        .frame(minHeight: 44).contentShape(Rectangle())
      }
      .accessibilityIdentifier("expandDetails")
      Divider()
      Text("详细信息").font(.title2.bold())
      VStack(alignment: .leading, spacing: 10) {
        Text("地址").font(.subheadline).foregroundStyle(.secondary)
        Text(place.address.isEmpty ? "该地点未提供详细地址" : place.address).textSelection(.enabled)
        if !place.address.isEmpty {
          Button {
            UIPasteboard.general.string = place.address
            copied = true
          } label: {
            Text(copied ? "已复制地址" : "复制地址")
              .font(.subheadline).frame(minHeight: 44).contentShape(Rectangle())
          }
        }
      }
      Divider()
      Link(destination: place.mapURL) {
        Label("在 Apple 地图中查看", systemImage: "map")
          .font(.subheadline).frame(minHeight: 44).contentShape(Rectangle())
      }
    }
  }
}

/// Give each action half the row only when both labels fit at their preferred size.
private struct DetailActionsLayout: Layout {
  let stack: Bool
  private let spacing: CGFloat = 12

  func makeCache(subviews: Subviews) -> CGFloat {
    subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
  }

  func sizeThatFits(
    proposal: ProposedViewSize, subviews: Subviews, cache widest: inout CGFloat
  ) -> CGSize {
    let preferred = stack ? widest : widest * 2 + spacing
    let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? preferred
    let vertical = stack || width < preferred
    let cell = ProposedViewSize(width: vertical ? width : (width - spacing) / 2, height: nil)
    let height = subviews.map { $0.sizeThatFits(cell).height }.max() ?? 0
    return CGSize(width: width, height: vertical ? height * 2 + spacing : height)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache widest: inout CGFloat
  ) {
    let vertical = stack || bounds.width < widest * 2 + spacing
    let width = vertical ? bounds.width : (bounds.width - spacing) / 2
    let height = vertical ? max(0, (bounds.height - spacing) / 2) : bounds.height
    for (index, view) in subviews.enumerated() {
      let x = bounds.minX + (vertical ? 0 : CGFloat(index) * (width + spacing))
      let y = bounds.minY + (vertical ? CGFloat(index) * (height + spacing) : 0)
      view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: width, height: height))
    }
  }
}

struct NearbyHotelsView: View {
  let place: PlaceResult
  let store: HotelStore
  @Binding var radius: Double
  let isCompact: Bool
  let onBack: () -> Void
  let onClose: () -> Void
  let onSelectHotel: (Hotel) -> Void
  @Environment(\.verticalSizeClass) private var verticalSizeClass
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  private var usesScrollingLayout: Bool {
    verticalSizeClass == .compact || dynamicTypeSize.isAccessibilitySize
  }

  var body: some View {
    let hotels = store.nearbyHotels(to: place.coordinate, radius: radius)
    VStack(spacing: 16) {
      header.layoutPriority(1)
      if usesScrollingLayout {
        ScrollView {
          VStack(spacing: 16) {
            title
            radiusPicker
            summary(count: hotels.count)
            hotelRows(hotels)
          }
          .padding(.bottom, 28)
        }
        .accessibilityIdentifier("nearbyHotelsList")
      } else {
        radiusPicker
        summary(count: hotels.count)
        if isCompact {
          Spacer(minLength: 0)
        } else {
          ScrollView {
            hotelRows(hotels).padding(.bottom, 28)
          }
          .accessibilityIdentifier("nearbyHotelsList")
        }
      }
    }
    .padding(.horizontal, 20)
  }

  private var header: some View {
    Group {
      if usesScrollingLayout {
        HStack {
          backButton
          Spacer()
          BrandFilterMenu(store: store)
          MapCloseButton(id: "closeNearbyHotels", action: onClose)
        }
      } else {
        HStack(spacing: 12) {
          backButton
          title
          BrandFilterMenu(store: store)
          MapCloseButton(id: "closeNearbyHotels", action: onClose)
        }
      }
    }
    .padding(.top, 25)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("nearbyPanelHeader")
  }

  private var backButton: some View {
    Button(action: onBack) {
      Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold))
        .mapPanelControl()
    }
    .buttonStyle(.plain)
    .accessibilityLabel("返回地点详情")
    .accessibilityIdentifier("backToPlaceDetails")
  }

  private var title: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("附近酒店").font(.title2.bold()).lineLimit(usesScrollingLayout ? nil : 1)
        .accessibilityIdentifier("nearbyPanelTitle")
      Text(place.name).font(.subheadline).foregroundStyle(.secondary)
        .lineLimit(usesScrollingLayout ? nil : 1)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var radiusPicker: some View {
    Picker("查找范围", selection: $radius) {
      Text("5公里").tag(5_000.0)
      Text("10公里").tag(10_000.0)
      Text("20公里").tag(20_000.0)
    }
    .pickerStyle(.segmented)
    .accessibilityIdentifier("nearbyRadius")
  }

  private func summary(count: Int) -> some View {
    Group {
      if dynamicTypeSize.isAccessibilitySize {
        VStack(alignment: .leading, spacing: 6) {
          Text("\(count) 家酒店")
          Text("直线距离 · 由近到远")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      } else {
        HStack {
          Text("\(count) 家酒店")
          Spacer()
          Text("直线距离 · 由近到远")
        }
      }
    }
    .font(.caption).foregroundStyle(.secondary)
  }

  private func hotelRows(_ hotels: [NearbyHotel]) -> some View {
    LazyVStack(spacing: 0) {
      if hotels.isEmpty {
        ContentUnavailableView(
          "这个范围内暂无酒店", systemImage: "bed.double",
          description: Text("试试扩大范围，或在筛选中选择更多品牌。")
        )
        .padding(.top, 10)
      } else {
        ForEach(hotels) { item in
          NearbyHotelRow(
            hotel: item.hotel, distance: item.formattedDistance,
            onSelect: { onSelectHotel(item.hotel) })
          .hotelFavoriteMenu(hotel: item.hotel, store: store)
          Divider().padding(.leading, 53)
        }
      }
    }
  }
}

struct SavedHotelsView: View {
  let store: HotelStore
  let onClose: () -> Void
  let onSelectHotel: (Hotel) -> Void

  var body: some View {
    let favorites = store.favorites
    let hotels: [Hotel] = favorites.isEmpty ? [] : store.filteredHotels.filter { favorites.contains($0.id) }
    VStack(spacing: 18) {
      HStack(spacing: 12) {
        Text("收藏的酒店").font(.title2.bold()).lineLimit(2)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)
          .accessibilityIdentifier("savedPanelTitle")
        MapCloseButton(id: "closeSavedHotels", action: onClose)
      }
      .padding(.top, 25)
      .layoutPriority(1)
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("savedPanelHeader")
      ScrollView {
        LazyVStack(spacing: 0) {
          if hotels.isEmpty {
            ContentUnavailableView(
              "还没有收藏的酒店", systemImage: "heart", description: Text("长按搜索结果或附近列表中的酒店，即可收藏。"))
          }
          ForEach(hotels) { hotel in
            NearbyHotelRow(hotel: hotel, distance: nil, onSelect: { onSelectHotel(hotel) })
              .hotelFavoriteMenu(hotel: hotel, store: store)
            Divider()
          }
        }
        .padding(.bottom, 28)
      }
      .accessibilityIdentifier("savedHotelsList")
    }
    .padding(.horizontal, 22)
  }
}

struct NearbyHotelRow: View {
  let hotel: Hotel
  let distance: String?
  let onSelect: () -> Void
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    Button(action: onSelect) {
      Group {
        if dynamicTypeSize.isAccessibilitySize {
          VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 13) {
              icon
              description
            }
            distanceLabel
          }
        } else {
          HStack(spacing: 13) {
            icon
            description
            Spacer(minLength: 5)
            distanceLabel
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .multilineTextAlignment(.leading).padding(.vertical, 15).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("hotelRow_\(hotel.id)")
  }

  private var icon: some View {
    Image(systemName: "bed.double.fill").foregroundStyle(hotel.brand.color)
      .font(.system(size: 22)).frame(width: 40, height: 46)
  }

  private var description: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(hotel.name).font(.body.weight(.semibold)).foregroundStyle(.primary)
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
      Text(hotel.address).font(.caption).foregroundStyle(.secondary)
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
      Text(hotel.isApproximate ? "\(hotel.brand.name) · 位置约略" : hotel.brand.name)
        .font(.caption).foregroundStyle(colorScheme == .dark ? Color.primary.opacity(0.8) : hotel.brand.color)
    }
  }

  @ViewBuilder private var distanceLabel: some View {
    if let distance {
      Text(hotel.isApproximate ? "约\(distance)" : distance)
        .font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(.blue)
    }
  }
}

// Add the fixed header and the scroll view's natural content height. Measuring
// the scroll view itself would report the old detent and clip long addresses.
private struct DetailHeight: PreferenceKey {
  static let defaultValue: CGFloat = 0
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
    value += nextValue()
  }
}

private extension View {
  func detailActionLabel() -> some View {
    font(.headline).frame(maxWidth: .infinity, minHeight: 42, maxHeight: .infinity)
  }

  func measureDetailHeight(_ enabled: Bool) -> some View {
    background {
      if enabled {
        GeometryReader { proxy in
          Color.clear.preference(key: DetailHeight.self, value: proxy.size.height)
        }
      }
    }
  }
}

private struct MapDetailPanel<Actions: View, Content: View>: View {
  let name: String
  let subtitle: String
  let shareText: String
  let compactTitle: String
  let headerID: String
  let titleID: String
  let contentID: String
  let shareID: String
  let closeID: String
  let onClose: () -> Void
  var onContentHeight: ((CGFloat) -> Void)? = nil
  @ViewBuilder let actions: () -> Actions
  @ViewBuilder let content: () -> Content
  @Environment(\.verticalSizeClass) private var verticalSizeClass
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  private var scrollsActions: Bool {
    verticalSizeClass == .compact || dynamicTypeSize.isAccessibilitySize
  }

  var body: some View {
    let measure = onContentHeight != nil && !scrollsActions
    VStack(spacing: 0) {
      MapPlaceHeader(
        name: name, subtitle: subtitle, shareText: shareText,
        compactTitle: compactTitle, showsFullTitle: !scrollsActions,
        allowsLongTitle: measure,
        headerID: headerID, titleID: titleID, shareID: shareID, closeID: closeID, onClose: onClose
      )
      .padding(.horizontal, 22).padding(.top, 25).padding(.bottom, 16)
      .measureDetailHeight(measure)
      .layoutPriority(1)

      if !scrollsActions {
        actions()
          .padding(.horizontal, 22).padding(.bottom, 18)
          .measureDetailHeight(measure)
          .layoutPriority(1)
      }

      ScrollView {
        VStack(alignment: .leading, spacing: 22) {
          if scrollsActions {
            VStack(alignment: .leading, spacing: 6) {
              Text(name).font(.title3.bold())
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(titleID)
              Text(subtitle).font(.subheadline).foregroundStyle(.primary.opacity(0.8))
            }
            actions()
          }
          content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 22).padding(.bottom, measure ? 18 : 30)
        .measureDetailHeight(measure)
      }
      .accessibilityIdentifier(contentID)
    }
    .onPreferenceChange(DetailHeight.self) { height in
      if measure && height > 0 { onContentHeight?(ceil(height)) }
    }
  }
}

private struct MapPlaceHeader: View {
  let name: String
  let subtitle: String
  let shareText: String
  let compactTitle: String
  let showsFullTitle: Bool
  let allowsLongTitle: Bool
  let headerID: String
  let titleID: String
  let shareID: String
  let closeID: String
  let onClose: () -> Void

  var body: some View {
    HStack(spacing: 12) {
      ShareLink(item: shareText) {
        Image(systemName: "square.and.arrow.up").font(.system(size: 20))
          .mapPanelControl()
      }
      .buttonStyle(.plain).accessibilityLabel("分享地点").accessibilityIdentifier(shareID)
      VStack(spacing: 6) {
        Text(showsFullTitle ? name : compactTitle)
          .font(showsFullTitle ? .title3.weight(.bold) : .system(size: 17, weight: .semibold))
          .multilineTextAlignment(.center).lineLimit(allowsLongTitle ? nil : showsFullTitle ? 2 : 1)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityIdentifier(showsFullTitle ? titleID : "\(titleID)Toolbar")
        if showsFullTitle {
          Text(subtitle).font(.subheadline).foregroundStyle(.primary.opacity(0.8)).lineLimit(1)
        }
      }
      .frame(maxWidth: .infinity)
      MapCloseButton(id: closeID, action: onClose)
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(headerID)
  }
}

struct MapCloseButton: View {
  let id: String
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      Image(systemName: "xmark").font(.system(size: 17, weight: .semibold))
        .mapPanelControl()
    }
    .buttonStyle(.plain).accessibilityLabel("关闭").accessibilityIdentifier(id)
  }
}

struct NativeMapSheetBackground: View {
  var body: some View {
    if #available(iOS 26.0, *) {
      Color.clear.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
        .ignoresSafeArea()
    } else {
      Rectangle().fill(.regularMaterial).ignoresSafeArea()
    }
  }
}

enum MapPanelMetrics {
  static let controlSize: CGFloat = 50
}

extension View {
  // Apply the material to the label so Menu, ShareLink and Button have the same outer size.
  func mapPanelControl(diameter: CGFloat = MapPanelMetrics.controlSize) -> some View {
    frame(width: diameter, height: diameter)
      .foregroundStyle(.tint)
      .mapGlass(cornerRadius: diameter / 2)
      .contentShape(Circle())
  }

  @ViewBuilder func mapGlass(cornerRadius: CGFloat) -> some View {
    if #available(iOS 26.0, *) {
      self.glassEffect(
        .regular.interactive(), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
      )
    } else {
      self.background(
        .regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
  }

  @ViewBuilder func mapPrimaryButton() -> some View {
    if #available(iOS 26.0, *) {
      self.buttonStyle(.glassProminent).buttonBorderShape(.roundedRectangle(radius: 20))
    } else {
      self.buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 20))
    }
  }

  @ViewBuilder func mapSecondaryButton() -> some View {
    if #available(iOS 26.0, *) {
      self.buttonStyle(.glass).buttonBorderShape(.roundedRectangle(radius: 20))
    } else {
      self.buttonStyle(.bordered).buttonBorderShape(.roundedRectangle(radius: 20))
    }
  }
}

@MainActor private func openDirections(name: String, coordinate: CLLocationCoordinate2D) {
  let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
  item.name = name
  item.openInMaps(launchOptions: [
    MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving
  ])
}
struct AboutView: View {
  let store: HotelStore
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      List {
        Section {
          VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "leaf.fill").font(.largeTitle).foregroundStyle(Theme.forest)
            Text("寻朵").font(.largeTitle.weight(.semibold)).tracking(5)
            Text("DuoSeek").font(.headline).foregroundStyle(.secondary)
            Text("让每一次出发，都有安心的落脚处。")
              .font(.subheadline).foregroundStyle(.secondary)
          }
          .padding(.vertical, 16)
        }
        Section("门店目录") {
          LabeledContent("收录门店", value: "\(store.hotels.count.formatted()) 家")
          LabeledContent("目的地", value: "\(store.cities.count) 个")
          if let catalog = store.catalog {
            Text(catalog.coverage).font(.footnote).foregroundStyle(.secondary)
            if let sources = catalog.sources, !sources.isEmpty {
              ForEach(sources) { source in
                if let url = URL(string: source.sourceURL) {
                  Link(destination: url) {
                    VStack(alignment: .leading, spacing: 4) {
                      Label(source.sourceName, systemImage: "safari")
                      Text("\(source.hotelCount.formatted()) 家 · \(source.fetchedAt.prefix(10))")
                        .font(.subheadline).foregroundStyle(.secondary)
                    }
                  }
                }
              }
            } else {
              LabeledContent("数据日期", value: store.snapshotDate)
              if let url = URL(string: catalog.sourceURL) {
                Link(catalog.sourceName, destination: url)
              }
            }
          }
        }
        Section("使用说明") {
          Label("缩放地图时，相邻门店会聚合显示。点击数字可展开。", systemImage: "circle.grid.2x2")
          Label("标注“位置约略”的门店可能有定位偏差，出发前请核对地址。", systemImage: "map")
          Label("点击定位按钮后才会请求位置权限。", systemImage: "location")
          Label("门店目录可离线浏览，地图底图和导航需要网络。", systemImage: "wifi")
        }
        .font(.subheadline)
        Section {
          Text("寻朵是独立的门店地图工具，与所收录的酒店集团均无隶属关系。营业及预订信息请以各集团官方渠道为准。")
            .font(.footnote).foregroundStyle(.secondary)
        }
      }
      .navigationTitle("关于寻朵")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("完成") { dismiss() }.accessibilityIdentifier("aboutDone")
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("aboutContent")
    .presentationDetents([.large])
    .presentationDragIndicator(.visible)
  }
}
