import AppKit
import CoreLocation
import MapKit
import SwiftUI

/// Desktop details stay in a resizable inspector rather than an iPhone sheet.
struct MacInspectorView: View {
  let session: MacExploreSession
  @Environment(\.openURL) private var openURL
  @State private var copiedAddress = false

  var body: some View {
    Group {
      if let selection = session.selection {
        ScrollView {
          VStack(alignment: .leading, spacing: 20) {
            switch selection {
            case .place(let place): placeDetails(place)
            case .hotel(let hotel): hotelDetails(hotel)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(20)
        }
        .accessibilityIdentifier("macInspectorDetails")
      } else {
        ContentUnavailableView(
          "选择一个地点或酒店", systemImage: "map",
          description: Text("从搜索结果或地图中选择，即可查看详情。")
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .onChange(of: session.selection?.id) { _, _ in copiedAddress = false }
  }

  private func placeDetails(_ place: PlaceResult) -> some View {
    VStack(alignment: .leading, spacing: 20) {
      title(place.name, subtitle: place.category ?? "地点", symbol: "mappin.circle.fill")

      Button(action: session.showNearbyHotels) {
        Label("附近酒店", systemImage: "bed.double.fill")
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.large)
      .accessibilityIdentifier("macNearbyAtour")

      Text("\(Int(session.radius / 1_000))公里内 \(session.nearbyHotels.count) 家酒店 · 按直线距离排序")
        .font(.caption).foregroundStyle(.secondary)

      Button {
        openDirections(name: place.name, coordinate: place.coordinate)
      } label: {
        Label("在地图中导航", systemImage: "arrow.triangle.turn.up.right.diamond")
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(.bordered).controlSize(.large)
      .accessibilityIdentifier("macNavigateToPlace")

      addressGroup(place.address)
      ShareLink(item: place.shareText) { Label("分享地点", systemImage: "square.and.arrow.up") }
        .buttonStyle(.bordered)
      Link("在 Apple 地图中查看", destination: place.mapURL).font(.subheadline)
    }
  }

  private func hotelDetails(_ hotel: Hotel) -> some View {
    let shared = hotel.isApproximate ? "\(hotel.shareText)\n位置约略，请核对门店地址。" : hotel.shareText
    return VStack(alignment: .leading, spacing: 20) {
      title(
        hotel.name, subtitle: "\(hotel.brand.group.name) · \(hotel.brand.name) · \(hotel.city)",
        symbol: "bed.double.circle.fill")

      if hotel.isApproximate {
        Label("位置约略，距离仅供参考。请在地图中核对门店地址。", systemImage: "location.magnifyingglass")
          .font(.callout).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        Link(destination: hotel.mapURL) {
          Label("在地图中搜索酒店", systemImage: "magnifyingglass")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent).controlSize(.large)
        .accessibilityIdentifier("macSearchHotelOnMap")
      } else {
        Button {
          openDirections(name: hotel.name, coordinate: hotel.coordinate)
        } label: {
          Label("在地图中导航", systemImage: "arrow.triangle.turn.up.right.diamond")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent).controlSize(.large)
        .accessibilityIdentifier("macNavigateToHotel")
      }

      HStack(spacing: 10) {
        Button {
          session.store.toggleFavorite(hotel)
        } label: {
          Label(
            session.store.favorites.contains(hotel.id) ? "已收藏" : "收藏酒店",
            systemImage: session.store.favorites.contains(hotel.id) ? "heart.fill" : "heart"
          )
          .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("macDetailFavorite")

        ShareLink(item: shared) {
          Label("分享", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
      }

      if let origin = session.selectedPlace {
        let meters = CLLocation(latitude: hotel.latitude, longitude: hotel.longitude).distance(
          from: CLLocation(latitude: origin.latitude, longitude: origin.longitude))
        GroupBox {
          VStack(alignment: .leading, spacing: 8) {
            Text(origin.name).font(.subheadline).textSelection(.enabled)
            LabeledContent(hotel.isApproximate ? "估算直线距离" : "直线距离") {
              Text(NearbyHotel(hotel: hotel, distance: meters).formattedDistance)
                .monospacedDigit()
            }
            .font(.subheadline)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(4)
        } label: {
          Label("从所选地点出发", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
        }
      }

      addressGroup(hotel.address)

      if let phone = hotel.phone, let phoneURL = hotel.telephoneURL {
        GroupBox {
          VStack(alignment: .leading, spacing: 10) {
            Link(phone, destination: phoneURL)
              .textSelection(.enabled)
            if hotel.hasHistoricalPhone {
              Text("号码来自历史门店资料，尚未经本次官方目录复核。")
                .font(.caption).foregroundStyle(.secondary)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(4)
        } label: {
          Label("电话", systemImage: "phone")
        }
      }

      bookingLinks(hotel)
      if hotel.listingSource == "detail_only" {
        Text("采集时仅官网详情页可查，出发前请确认营业状态。")
          .font(.caption).foregroundStyle(.secondary)
      }

      Text("门店目录更新于 \(session.store.snapshotDate(for: hotel))。营业和预订状态以官方渠道为准。")
        .font(.caption).foregroundStyle(.secondary)
    }
  }

  private func bookingLinks(_ hotel: Hotel) -> some View {
    let destinations = hotel.bookingDestinations
    return VStack(alignment: .leading, spacing: 10) {
      if destinations.count > 1 { Text("官方预订渠道").font(.headline) }
      ForEach(destinations, id: \.group) { destination in
        Button {
          // Rebuild dated links if a window stayed open past midnight.
          if let current = hotel.bookingDestinations.first(where: { $0.group == destination.group }) {
            openURL(current.webURL)
          }
        } label: {
          let label = destinations.count > 1 ? "\(destination.group.name)官网" : hotel.bookingLabel
          Label(label, systemImage: "safari")
        }
        .buttonStyle(.link)
        .accessibilityIdentifier("macBookHotel_\(destination.group.rawValue)")
      }
    }
  }

  private func title(_ name: String, subtitle: String, symbol: String) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Image(systemName: symbol).font(.system(size: 32)).foregroundStyle(.blue)
        .accessibilityHidden(true)
      Text(name).font(.title2.weight(.semibold)).textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
      Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
    }
  }

  private func addressGroup(_ address: String) -> some View {
    GroupBox {
      VStack(alignment: .leading, spacing: 12) {
        Text(address.isEmpty ? "该地点未提供详细地址" : address)
          .font(.body).textSelection(.enabled)
          .fixedSize(horizontal: false, vertical: true)
        if !address.isEmpty {
          Button {
            NSPasteboard.general.clearContents()
            copiedAddress = NSPasteboard.general.setString(address, forType: .string)
          } label: {
            Label(
              copiedAddress ? "地址已复制" : "复制地址",
              systemImage: copiedAddress ? "checkmark" : "doc.on.doc")
          }
          .buttonStyle(.bordered)
          .accessibilityIdentifier("macCopyAddress")
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(4)
    } label: {
      Label("地址", systemImage: "mappin.and.ellipse")
    }
  }

  private func openDirections(name: String, coordinate: CLLocationCoordinate2D) {
    let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
    item.name = name
    item.openInMaps(launchOptions: [
      MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving
    ])
  }
}

struct MacSettingsView: View {
  let store: HotelStore

  var body: some View {
    Form {
      Section("酒店目录") {
        if let catalog = store.catalog {
          LabeledContent("收录门店", value: "\(store.hotels.count.formatted()) 家")
          if let sources = catalog.sources, !sources.isEmpty {
            ForEach(sources, id: \.sourceURL) { source in
              LabeledContent {
                Text("\(source.hotelCount.formatted()) 家 · \(String(source.fetchedAt.prefix(10)))")
              } label: {
                if let url = URL(string: source.sourceURL) {
                  Link(source.sourceName, destination: url)
                } else {
                  Text(source.sourceName)
                }
              }
            }
          } else {
            LabeledContent("数据日期", value: store.snapshotDate)
            if let url = URL(string: catalog.sourceURL) {
              Link(catalog.sourceName, destination: url)
            }
          }
          Text(catalog.coverage).font(.footnote).foregroundStyle(.secondary)
        } else if store.loadError == nil {
          ProgressView("正在加载酒店…").controlSize(.small)
        }
        if let error = store.loadError {
          Text(error).foregroundStyle(.secondary)
          Button("重新加载目录", action: store.load)
        }
      }

      Section("收藏与定位") {
        LabeledContent("本机收藏", value: "\(store.favorites.count) 家")
        Text("收藏保存在这台 Mac 上，暂不与 iPhone 自动同步。")
          .font(.footnote).foregroundStyle(.secondary)
        Text("点击“我的位置”时才会请求定位权限，用于查看周围酒店。")
          .font(.footnote).foregroundStyle(.secondary)
      }

      Section {
        Text("寻朵（DuoSeek）是独立的酒店地图工具，与所列集团及品牌均无隶属关系。门店目录可离线浏览，地点搜索、地图底图、导航及预订需要网络。营业状态与预订信息以各酒店官方渠道为准。")
          .font(.footnote).foregroundStyle(.secondary)
      }
    }
    .formStyle(.grouped)
    .frame(minWidth: 460, idealWidth: 500, minHeight: 420)
    .accessibilityIdentifier("macSettings")
  }
}
