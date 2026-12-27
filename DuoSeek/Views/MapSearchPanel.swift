import SwiftUI

struct MapSearchPanel: View {
  @Binding var query: String
  let search: PlaceSearchService
  let store: HotelStore
  let recentPlaces: [PlaceResult]
  let isExpanded: Bool
  let fieldHeight: CGFloat
  let canCollapse: Bool
  let onExpand: () -> Void
  let onCollapse: () -> Void
  let onSearch: () -> Void
  let onSelectPlace: (PlaceResult) -> Void
  let onSuggestion: (PlaceSuggestion) -> Void
  let onSelectHotel: (Hotel) -> Void
  let onMapArea: () -> Void
  let onFavorites: () -> Void
  let onAbout: () -> Void
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @FocusState private var focused: Bool

  private var hotelMatches: [Hotel] {
    guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
    return store.searchHotels(query: query, filter: store.filter, limit: 8)
  }

  private var isHotelQuery: Bool {
    store.isHotelQuery(query)
  }

  private var controlSize: CGFloat {
    dynamicTypeSize.isAccessibilitySize ? MapPanelMetrics.controlSize : fieldHeight
  }

  var body: some View {
    VStack(spacing: 0) {
      Group {
        if dynamicTypeSize.isAccessibilitySize {
          HStack {
            BrandFilterMenu(store: store, diameter: controlSize)
            Spacer()
            searchControls
          }
        } else {
          HStack(spacing: 12) {
            searchField
            BrandFilterMenu(store: store, diameter: controlSize)
            searchControls
          }
        }
      }
      .padding(.horizontal, 18).padding(.top, 22).padding(.bottom, 16)
      .layoutPriority(1)
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("searchPanelHeader")

      if isExpanded || dynamicTypeSize.isAccessibilitySize {
        ScrollView {
          VStack(spacing: 0) {
            if dynamicTypeSize.isAccessibilitySize {
              searchField
                .padding(.horizontal, 18).padding(.bottom, 16)
            }
            if isExpanded { searchResultsContent }
          }
        }
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("placeSearchResults")
      }
    }
    .onChange(of: focused) { _, value in if value { onExpand() } }
    .onChange(of: isExpanded) { _, expanded in if !expanded { focused = false } }
  }

  private var searchResultsContent: some View {
    let matches = hotelMatches
    return LazyVStack(alignment: .leading, spacing: 18) {
      if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        emptySearch
      } else {
        if search.isSearching {
          HStack(spacing: 10) {
            ProgressView()
            Text("正在搜索地点…").foregroundStyle(.secondary)
          }
          .padding(.vertical, 12)
        }
        if isHotelQuery { localHotelResults(matches) }
        if !search.results.isEmpty {
          sectionTitle("地点")
          ForEach(search.results) { place in
            Button {
              focused = false
              onSelectPlace(place)
            } label: {
              SearchResultLabel(
                title: place.name, subtitle: place.address, symbol: "mappin.circle.fill")
            }
            .accessibilityIdentifier("placeResult_\(place.id)")
            Divider()
          }
        } else if !search.suggestions.isEmpty {
          sectionTitle("地点建议")
          ForEach(search.suggestions) { suggestion in
            Button {
              focused = false
              onSuggestion(suggestion)
            } label: {
              SearchResultLabel(
                title: suggestion.title, subtitle: suggestion.subtitle,
                symbol: "mappin.circle.fill")
            }
            .accessibilityIdentifier("suggestion_\(suggestion.id)")
            Divider()
          }
        }
        if !isHotelQuery { localHotelResults(matches) }
        if let error = search.errorMessage {
          VStack(alignment: .leading, spacing: 12) {
            Text(error).font(.subheadline).foregroundStyle(.secondary)
            Button("重新搜索") {
              focused = false
              onSearch()
            }
          }
          .padding(.vertical, 12)
        } else if !search.isSearching && search.results.isEmpty && search.suggestions.isEmpty
          && matches.isEmpty
        {
          Text("试试其他地点、集团、品牌或酒店名，也可以调整筛选条件。")
            .font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 16)
        }
      }
    }
    .buttonStyle(.plain)
    .padding(.horizontal, 24).padding(.bottom, 30)
  }

  private var searchField: some View {
    HStack(spacing: 10) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
      TextField("搜索地点、酒店或品牌", text: $query)
        .focused($focused).submitLabel(.search).autocorrectionDisabled()
        .accessibilityIdentifier("placeSearch")
        .onSubmit {
          focused = false
          onSearch()
        }
      if !query.isEmpty {
        Button {
          query = ""
        } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("清除搜索")
      }
    }
    .padding(.leading, 15).padding(.trailing, query.isEmpty ? 15 : 3)
    .frame(minHeight: fieldHeight)
    .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
  }

  @ViewBuilder private var searchControls: some View {
    if focused || (isExpanded && canCollapse) {
      Button {
        if focused { focused = false } else { onCollapse() }
      } label: {
        Image(systemName: focused ? "keyboard.chevron.compact.down" : "chevron.down")
          .font(.system(size: 18, weight: .semibold))
          .mapPanelControl(diameter: controlSize)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(focused ? "收起键盘" : "收起搜索")
      .accessibilityIdentifier(focused ? "dismissSearchKeyboard" : "collapseSearch")
    }
  }

  @ViewBuilder private func localHotelResults(_ hotels: [Hotel]) -> some View {
    if !hotels.isEmpty {
      sectionTitle("酒店")
      ForEach(hotels) { hotel in
        Button {
          focused = false
          onSelectHotel(hotel)
        } label: {
          SearchResultLabel(
            title: hotel.name, subtitle: hotel.address, symbol: "bed.double.circle.fill",
            color: hotel.brand.color)
        }
        .accessibilityIdentifier("hotelSearchResult_\(hotel.id)")
        .hotelFavoriteMenu(hotel: hotel, store: store)
        Divider()
      }
    }
  }

  private var emptySearch: some View {
    VStack(alignment: .leading, spacing: 22) {
      if let error = store.loadError {
        Text(error).foregroundStyle(.secondary)
        Button("重新加载酒店", action: store.load)
      }
      if !recentPlaces.isEmpty {
        sectionTitle("最近搜索")
        ForEach(recentPlaces) { place in
          Button {
            focused = false
            onSelectPlace(place)
          } label: {
            SearchResultLabel(title: place.name, subtitle: place.address, symbol: "clock.fill")
          }
        }
        Divider()
      }
      Button {
        focused = false
        onMapArea()
      } label: {
        SearchResultLabel(
          title: "地图附近的酒店", subtitle: "以当前位置或地图中心为起点", symbol: "bed.double.circle.fill")
      }
      .accessibilityIdentifier("mapAreaAtour")
      Button {
        focused = false
        onFavorites()
      } label: {
        SearchResultLabel(
          title: "收藏的酒店", subtitle: "\(store.favorites.count) 家", symbol: "heart.circle.fill")
      }
      .accessibilityIdentifier("savedHotels")
      Divider()
      Text("搜索目的地查看附近酒店，也可以按集团或品牌查找。")
        .font(.subheadline).foregroundStyle(.secondary)
      Button {
        focused = false
        onAbout()
      } label: {
        Text("关于酒店目录").font(.footnote).frame(minHeight: 44).contentShape(Rectangle())
      }
      .accessibilityIdentifier("aboutDirectory")
    }
  }

  private func sectionTitle(_ title: String) -> some View {
    Text(title).font(.title3.weight(.bold)).foregroundStyle(.primary)
  }
}

struct BrandFilterMenu: View {
  let store: HotelStore
  var diameter = MapPanelMetrics.controlSize
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @State private var showingFilters = false

  private var active: Bool {
    !store.filter.brands.isEmpty || store.filter.hideApproximate
  }

  var body: some View {
    let count = store.filter.brands.count
    let summary = count == 0 ? "全部品牌" : "已选 \(count) 个品牌"
    Button {
      showingFilters = true
    } label: {
      VStack(spacing: 3) {
        Image(
          systemName: active
            ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease"
        )
        .font(.system(size: 18, weight: .semibold))
        if !dynamicTypeSize.isAccessibilitySize {
          Text(count == 0 ? "筛选" : "筛选 \(count)")
            .font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
        }
      }
      .mapPanelControl(diameter: diameter)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("筛选酒店品牌")
    .accessibilityValue(summary + (store.filter.hideApproximate ? "，已隐藏约略位置" : ""))
    .accessibilityIdentifier("brandFilter")
    .sheet(isPresented: $showingFilters) {
      BrandFilterSheet(store: store)
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .presentationContentInteraction(.scrolls)
    }
  }
}

private struct BrandFilterSheet: View {
  let store: HotelStore
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var selection: Set<HotelBrand>
  @State private var hideApproximate: Bool
  @State private var expanded: Set<HotelGroup> = []
  @State private var search = ""
  @FocusState private var searching: Bool

  init(store: HotelStore) {
    self.store = store
    _selection = State(initialValue: store.filter.brands)
    _hideApproximate = State(initialValue: store.filter.hideApproximate)
  }

  private var keyword: String {
    search.filter { !$0.isWhitespace }.normalizedHotelText
  }

  private var disclosureAnimation: Animation? {
    reduceMotion ? nil : .smooth(duration: 0.24)
  }

  private var results: [(entry: HotelBrandGroup, brands: [HotelBrand])] {
    let term = keyword
    func matches(_ name: String) -> Bool {
      name.filter { !$0.isWhitespace }.normalizedHotelText.localizedStandardContains(term)
    }
    return store.brandGroups.compactMap { entry in
      let all = term.isEmpty || matches(entry.group.name) || matches(entry.group.rawValue)
        || matches(entry.group.miniProgramName)
      let brands = all ? entry.brands : entry.brands.filter { brand in
        matches(brand.name) || brand.searchAliases.contains(where: matches)
      }
      return brands.isEmpty ? nil : (entry, brands)
    }
  }

  var body: some View {
    let visible = results
    NavigationStack {
      VStack(spacing: 0) {
        searchBar
        List {
          if keyword.isEmpty {
            Toggle("隐藏约略位置", isOn: $hideApproximate)
              .accessibilityIdentifier("hideApproximate")
          }
          if let error = store.loadError {
            Text(error)
            Button("重新加载酒店", action: store.load)
          } else if store.brandGroups.isEmpty {
            ProgressView("正在加载品牌…")
          } else if visible.isEmpty {
            ContentUnavailableView(
              "没有匹配的集团或品牌", systemImage: "magnifyingglass",
              description: Text("试试更短的关键词"))
              .listRowBackground(Color.clear)
              .accessibilityElement(children: .combine)
              .accessibilityIdentifier("noMatchingBrands")
          } else {
            Section {
              ForEach(visible, id: \.entry.id) { match in
                groupRow(match.entry, visibleCount: match.brands.count)
                if !keyword.isEmpty || expanded.contains(match.entry.group) {
                  ForEach(match.brands, id: \.self) { brand in
                    brandRow(brand)
                  }
                }
              }
            } header: {
              Text(keyword.isEmpty ? "酒店集团" : "搜索结果")
            }
          }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("brandFilterList")
      }
      .background(Color(uiColor: .systemGroupedBackground))
      .navigationTitle("筛选酒店")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("取消") { dismiss() }
            .accessibilityIdentifier("cancelBrandFilter")
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("完成") {
            // Commit once so selecting several brands only refreshes the map once.
            var filter = store.filter
            filter.brands = selection
            filter.hideApproximate = hideApproximate
            store.filter = filter
            dismiss()
          }
          .accessibilityIdentifier("applyBrandFilter")
        }
      }
    }
    .interactiveDismissDisabled(
      selection != store.filter.brands || hideApproximate != store.filter.hideApproximate)
  }

  private var searchBar: some View {
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
        TextField("搜索集团或品牌", text: $search)
          .focused($searching)
          .autocorrectionDisabled()
          .submitLabel(.done)
          .accessibilityIdentifier("brandSearch")
          .onSubmit { searching = false }
        if !search.isEmpty {
          Button { search = "" } label: {
            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
              .frame(width: 44, height: 44).contentShape(Rectangle())
          }
          .accessibilityLabel("清除品牌搜索")
          .accessibilityIdentifier("clearBrandSearch")
        }
      }
      .padding(.leading, 14).padding(.trailing, search.isEmpty ? 14 : 0)
      .frame(minHeight: 44)
      .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14))
      HStack {
        Text(selection.isEmpty ? "全部品牌" : "已选 \(selection.count) 个品牌")
          .foregroundStyle(.secondary).accessibilityIdentifier("brandSelectionSummary")
        Spacer(minLength: 8)
        Button {
          selection.removeAll()
          hideApproximate = false
          search = ""
          searching = false
        } label: {
          Text("重置")
            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .disabled(selection.isEmpty && !hideApproximate && search.isEmpty)
        .accessibilityIdentifier("resetBrandFilter")
      }
      .font(.subheadline)
    }
    .padding(.horizontal, 20).padding(.top, 8)
  }

  private func groupRow(_ entry: HotelBrandGroup, visibleCount: Int) -> some View {
    let group = entry.group
    let selected = entry.brands.filter(selection.contains).count
    let allSelected = selected == entry.brands.count
    let isExpanded = expanded.contains(group)
    let showAll = visibleCount == entry.brands.count
    let summary = showAll
      ? groupSummary(entry, selected: selected) : "匹配 \(visibleCount) 个品牌"
    let layout = dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
      : AnyLayout(HStackLayout(spacing: 8))
    let label = HStack(spacing: 10) {
      if keyword.isEmpty {
        Image(systemName: "chevron.right")
          .font(.footnote.bold()).foregroundStyle(.secondary).frame(width: 16)
          .rotationEffect(.degrees(isExpanded ? 90 : 0))
          .animation(disclosureAnimation, value: isExpanded)
      }
      RoundedRectangle(cornerRadius: 3).fill(group.color).frame(width: 11, height: 11)
      VStack(alignment: .leading, spacing: 3) {
        Text(group.name).font(.headline)
        Text(summary).font(.subheadline).foregroundStyle(.secondary)
      }
      .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
    }
    .multilineTextAlignment(.leading)
    .frame(minHeight: 48).contentShape(Rectangle())

    return layout {
      if keyword.isEmpty {
        Button {
          // Leave row insertion and removal to List, without animating search or selection.
          withAnimation(disclosureAnimation) {
            expanded.formSymmetricDifference([group])
          }
        } label: {
          label
        }
        .buttonStyle(.plain)
        .accessibilityLabel(group.name)
        .accessibilityValue(summary)
        .accessibilityHint(isExpanded ? "收起品牌" : "展开品牌")
        .accessibilityIdentifier("brandGroup_\(group.rawValue)")
      } else {
        label.accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
      }

      if showAll {
        Button {
          if allSelected { selection.subtract(entry.brands) }
          else { selection.formUnion(entry.brands) }
        } label: {
          Text(allSelected ? "清空" : "全选")
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(.tint.opacity(0.1), in: Capsule())
            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel((allSelected ? "清空" : "全选") + group.name)
        .accessibilityIdentifier("selectBrandGroup_\(group.rawValue)")
      }
    }
  }

  private func groupSummary(_ entry: HotelBrandGroup, selected: Int) -> String {
    let count = entry.brands.count
    let brands = selected == 0 ? "\(count) 个品牌" : "已选 \(selected)/\(count) 个品牌"
    return "\(brands) · \(entry.count.formatted()) 家"
  }

  private func brandRow(_ brand: HotelBrand) -> some View {
    let selected = selection.contains(brand)
    let count = store.brandCounts[brand, default: 0]
    let layout = dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
      : AnyLayout(HStackLayout(spacing: 10))
    return Button {
      if !selection.insert(brand).inserted { selection.remove(brand) }
    } label: {
      HStack(spacing: 10) {
        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
          .font(.title3)
          .foregroundStyle(selected ? Color.accentColor : Color.secondary)
        layout {
          Text(brand.name).fixedSize(horizontal: false, vertical: true)
          if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
          Text("\(count.formatted()) 家")
            .font(.subheadline).foregroundStyle(.secondary).layoutPriority(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .multilineTextAlignment(.leading)
      .padding(.leading, dynamicTypeSize.isAccessibilitySize ? 0 : 20)
      .frame(minHeight: 44).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(brand.name)
    .accessibilityValue("\(count.formatted()) 家酒店")
    .accessibilityAddTraits(selected ? .isSelected : [])
    .accessibilityIdentifier("brandOption_\(brand.rawValue)")
  }
}

struct SearchResultLabel: View {
  let title: String
  let subtitle: String
  let symbol: String
  var color: Color = .blue
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    HStack(alignment: .center, spacing: 14) {
      Image(systemName: symbol).font(.system(size: 32)).foregroundStyle(color)
        .frame(width: 40).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 5) {
        Text(title).font(.body.weight(.medium)).foregroundStyle(.primary)
        if !subtitle.isEmpty {
          Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
        }
      }
      .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
      .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
    }
    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, 3).frame(minHeight: 44).contentShape(Rectangle())
  }
}
