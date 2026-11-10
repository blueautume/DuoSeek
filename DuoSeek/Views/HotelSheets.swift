import MapKit
import SwiftUI

struct HotelDetailView: View {
  let hotel: Hotel
  let store: HotelStore
  let origin: PlaceResult?
  let onClose: () -> Void
  let onExpand: () -> Void
  @State private var copied = false

  private var distance: String? {
    guard let origin else { return nil }
    let meters = CLLocation(latitude: hotel.latitude, longitude: hotel.longitude).distance(
      from: CLLocation(latitude: origin.latitude, longitude: origin.longitude))
    return NearbyHotel(hotel: hotel, distance: meters).formattedDistance
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        MapPlaceHeader(
          name: hotel.name, subtitle: "\(hotel.brand.name) · \(hotel.city)",
          shareText: hotel.shareText,
          closeID: "closeHotelDetails", onClose: onClose
        )
        HStack(spacing: 12) {
          Button {
            openDirections(name: hotel.name, coordinate: hotel.coordinate)
          } label: {
            Label("导航", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
              .font(.headline).frame(maxWidth: .infinity, minHeight: 52)
          }
          .mapPrimaryButton()
          .accessibilityIdentifier("navigateToHotel")
          Button {
            store.toggleFavorite(hotel)
          } label: {
            Image(systemName: store.favorites.contains(hotel.id) ? "heart.fill" : "heart")
              .font(.title3).frame(width: 54, height: 52)
          }
          .mapSecondaryButton()
          .accessibilityLabel(store.favorites.contains(hotel.id) ? "已收藏" : "收藏酒店")
          .accessibilityIdentifier("detailFavorite")
        }
        if let distance, let origin {
          Label(
            "距\(origin.name) \(distance) · 直线距离",
            systemImage: "point.topleft.down.to.point.bottomright.curvepath"
          )
          .font(.subheadline).foregroundStyle(.secondary)
        }
        Button(action: onExpand) {
          HStack {
            Text("查看更多信息")
            Spacer()
            Image(systemName: "chevron.up").font(.caption.weight(.semibold))
          }
          .font(.subheadline.weight(.medium))
        }
        .accessibilityIdentifier("expandDetails")
        Divider()
        Text("详细信息").font(.title2.bold())
        VStack(alignment: .leading, spacing: 10) {
          Text("地址").font(.subheadline).foregroundStyle(.secondary)
          Text(hotel.address).font(.body).textSelection(.enabled)
          Button(copied ? "已复制地址" : "复制地址") {
            UIPasteboard.general.string = hotel.address
            copied = true
          }
          .font(.subheadline)
        }
        if let phone = hotel.phone, let url = hotel.telephoneURL {
          Divider()
          VStack(alignment: .leading, spacing: 8) {
            Text("电话").font(.subheadline).foregroundStyle(.secondary)
            Link(phone, destination: url)
            if hotel.phoneSource == "confirmed_local_match" {
              Text("历史门店资料中的号码，尚未经本次官方目录复核。")
                .font(.caption).foregroundStyle(.secondary)
            }
          }
        }
        Divider()
        Link(destination: URL(string: "https://mobile.yaduo.com/atour/hotel")!) {
          Label("前往亚朵官方查询与预订", systemImage: "safari")
        }
        .font(.subheadline)
        Text("门店目录更新于 \(store.snapshotDate)。营业和预订状态以官方渠道为准。")
          .font(.caption).foregroundStyle(.secondary)
      }
      .padding(.horizontal, 22).padding(.top, 28).padding(.bottom, 30)
    }
    .accessibilityIdentifier("hotelDetails")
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

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        MapPlaceHeader(
          name: place.name, subtitle: place.category ?? "地点", shareText: place.shareText,
          closeID: "closePlaceDetails", onClose: onClose
        )
        HStack(spacing: 12) {
          Button(action: onNearby) {
            Label("附近亚朵", systemImage: "bed.double.fill")
              .font(.headline).frame(maxWidth: .infinity, minHeight: 52)
          }
          .mapPrimaryButton()
          .accessibilityIdentifier("nearbyAtour")
          Button {
            openDirections(name: place.name, coordinate: place.coordinate)
          } label: {
            Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
              .font(.title3).frame(width: 54, height: 52)
          }
          .mapSecondaryButton()
          .accessibilityLabel("导航到\(place.name)")
        }
        Text("\(Int(radius / 1_000))公里内 \(nearbyCount) 家 · 按直线距离查看")
          .font(.subheadline).foregroundStyle(.secondary)
        Button(action: onExpand) {
          HStack {
            Text("查看更多信息")
            Spacer()
            Image(systemName: "chevron.up").font(.caption.weight(.semibold))
          }
          .font(.subheadline.weight(.medium))
        }
        .accessibilityIdentifier("expandDetails")
        Divider()
        Text("详细信息").font(.title2.bold())
        VStack(alignment: .leading, spacing: 10) {
          Text("地址").font(.subheadline).foregroundStyle(.secondary)
          Text(place.address.isEmpty ? "该地点未提供详细地址" : place.address).textSelection(.enabled)
          if !place.address.isEmpty {
            Button(copied ? "已复制地址" : "复制地址") {
              UIPasteboard.general.string = place.address
              copied = true
            }
            .font(.subheadline)
          }
        }
        Divider()
        Link(destination: place.mapURL) { Label("在 Apple 地图中查看", systemImage: "map") }
          .font(.subheadline)
      }
      .padding(.horizontal, 22).padding(.top, 28).padding(.bottom, 30)
    }
    .accessibilityIdentifier("placeDetails")
  }
}

struct NearbyHotelsView: View {
  let place: PlaceResult
  let store: HotelStore
  @Binding var radius: Double
  let onBack: () -> Void
  let onClose: () -> Void
  let onSelectHotel: (Hotel) -> Void

  private var hotels: [NearbyHotel] { store.nearbyHotels(to: place.coordinate, radius: radius) }

  var body: some View {
    VStack(spacing: 16) {
      HStack(alignment: .center, spacing: 14) {
        Button(action: onBack) {
          Image(systemName: "chevron.left").font(.headline).frame(width: 40, height: 40)
        }
        .mapSecondaryButton().accessibilityLabel("返回地点详情")
        VStack(alignment: .leading, spacing: 4) {
          Text("附近亚朵").font(.title2.bold())
          Text(place.name).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
        }
        Spacer(minLength: 0)
        BrandFilterMenu(store: store)
        MapCloseButton(id: "closeNearbyHotels", action: onClose)
      }
      .padding(.top, 25)
      Picker("查找范围", selection: $radius) {
        Text("5公里").tag(5_000.0)
        Text("10公里").tag(10_000.0)
        Text("20公里").tag(20_000.0)
      }
      .pickerStyle(.segmented)
      .accessibilityIdentifier("nearbyRadius")
      HStack {
        Text("\(hotels.count) 家酒店")
        Spacer()
        Text("直线距离 · 由近到远")
      }
      .font(.caption).foregroundStyle(.secondary)
      ScrollView {
        LazyVStack(spacing: 0) {
          if hotels.isEmpty {
            ContentUnavailableView(
              "这个范围内暂无亚朵", systemImage: "bed.double",
              description: Text("试试扩大范围，或在筛选中选择更多品牌。")
            )
            .padding(.top, 10)
          } else {
            ForEach(hotels) { item in
              NearbyHotelRow(
                hotel: item.hotel, distance: item.formattedDistance,
                onSelect: { onSelectHotel(item.hotel) })
              Divider().padding(.leading, 53)
            }
          }
        }
        .padding(.bottom, 28)
      }
      .accessibilityIdentifier("nearbyHotelsList")
    }
    .padding(.horizontal, 20)
  }
}

struct SavedHotelsView: View {
  let store: HotelStore
  let onClose: () -> Void
  let onSelectHotel: (Hotel) -> Void
  private var hotels: [Hotel] { store.filteredHotels.filter { store.favorites.contains($0.id) } }

  var body: some View {
    VStack(spacing: 18) {
      HStack {
        Text("收藏的酒店").font(.title2.bold())
        Spacer()
        MapCloseButton(id: "closeSavedHotels", action: onClose)
      }
      .padding(.top, 25)
      ScrollView {
        LazyVStack(spacing: 0) {
          if hotels.isEmpty {
            ContentUnavailableView(
              "还没有收藏的酒店", systemImage: "heart", description: Text("在酒店详情中轻点爱心，即可保存到这里。"))
          }
          ForEach(hotels) { hotel in
            NearbyHotelRow(hotel: hotel, distance: nil, onSelect: { onSelectHotel(hotel) })
            Divider()
          }
        }
      }
    }
    .padding(.horizontal, 22)
  }
}

struct NearbyHotelRow: View {
  let hotel: Hotel
  let distance: String?
  let onSelect: () -> Void

  var body: some View {
    Button(action: onSelect) {
      HStack(spacing: 13) {
        Image(systemName: "bed.double.fill").foregroundStyle(hotel.brand.color)
          .font(.title3).frame(width: 40, height: 46)
        VStack(alignment: .leading, spacing: 6) {
          Text(hotel.name).font(.body.weight(.semibold)).foregroundStyle(.primary).lineLimit(2)
          Text(hotel.address).font(.caption).foregroundStyle(.secondary).lineLimit(2)
          Text(hotel.brand.name).font(.caption).foregroundStyle(hotel.brand.color)
        }
        Spacer(minLength: 5)
        if let distance {
          Text(distance).font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(.blue)
        }
      }
      .multilineTextAlignment(.leading).padding(.vertical, 15).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("hotelRow_\(hotel.id)")
  }
}

private struct MapPlaceHeader: View {
  let name: String
  let subtitle: String
  let shareText: String
  let closeID: String
  let onClose: () -> Void

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      ShareLink(item: shareText) {
        Image(systemName: "square.and.arrow.up").font(.title3).frame(width: 42, height: 42)
      }
      .mapSecondaryButton().accessibilityLabel("分享地点")
      VStack(spacing: 6) {
        Text(name).font(.title3.weight(.bold)).multilineTextAlignment(.center).fixedSize(
          horizontal: false, vertical: true)
        Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity)
      MapCloseButton(id: closeID, action: onClose)
    }
  }
}

struct MapCloseButton: View {
  let id: String
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).frame(
        width: 42, height: 42)
    }
    .mapSecondaryButton().accessibilityLabel("关闭").accessibilityIdentifier(id)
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

extension View {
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
      self.buttonStyle(.glass).buttonBorderShape(.capsule)
    } else {
      self.buttonStyle(.bordered).buttonBorderShape(.capsule)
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
          LabeledContent("数据日期", value: store.snapshotDate)
          if let catalog = store.catalog {
            Text(catalog.coverage).font(.footnote).foregroundStyle(.secondary)
            if let url = URL(string: catalog.sourceURL) {
              Link("数据来源：\(catalog.sourceName)", destination: url)
            }
          }
        }
        Section("使用说明") {
          Label("缩放地图时，相邻门店会聚合显示；点击数字可展开。", systemImage: "circle.grid.2x2")
          Label("点击定位按钮后才会请求位置权限。", systemImage: "location")
          Label("门店目录可离线浏览，地图底图和导航需要网络。", systemImage: "wifi")
        }
        .font(.subheadline)
        Section {
          Text("寻朵是独立的门店地图工具，与亚朵集团无隶属关系。营业、价格及预订信息请以官方渠道为准。")
            .font(.footnote).foregroundStyle(.secondary)
        }
      }
      .navigationTitle("关于寻朵")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
    }
    .presentationDragIndicator(.visible)
  }
}
