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

  var body: some View {
    let count = store.filter.brands.count
    let summary = count == 0 ? "全部品牌" : "已选 \(count) 项"
    Button {
      showingFilters = true
    } label: {
      VStack(spacing: 3) {
        Image(
          systemName: count > 0
            ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease"
        )
        .font(.system(size: 18, weight: .semibold))
        if !dynamicTypeSize.isAccessibilitySize {
          Text("筛选")
            .font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
        }
      }
      .mapPanelControl(diameter: diameter)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("筛选酒店品牌")
    .accessibilityValue(summary)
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
  @State private var closing: Set<HotelGroup> = []
  @State private var expanded: Set<HotelGroup> = []
  @State private var search = ""
  @FocusState private var searching: Bool

  init(store: HotelStore) {
    self.store = store
    _selection = State(initialValue: store.filter.brands)
  }

  private var keyword: String {
    search.filter { !$0.isWhitespace }.normalizedHotelText
  }

  private var disclosureAnimation: Animation? {
    reduceMotion ? nil : .easeInOut(duration: 0.32)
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
        GeometryReader { area in
          ScrollView {
            if let error = store.loadError {
              Text(error)
              Button("重新加载酒店", action: store.load)
            } else if store.brandGroups.isEmpty {
              ProgressView("正在加载品牌…")
            } else if visible.isEmpty {
              ContentUnavailableView(
                "没有匹配的集团或品牌", systemImage: "magnifyingglass",
                description: Text("试试更短的关键词"))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("noMatchingBrands")
            } else {
              VStack(spacing: 0) {
                ForEach(visible, id: \.entry.id) { match in
                  let entry = match.entry
                  let isOpen = !keyword.isEmpty || expanded.contains(entry.group)
                  if entry.id != visible.first?.entry.id { Divider().padding(.leading, 42) }
                  groupRow(entry, showAll: match.brands.count == entry.brands.count)
                  BrandRevealLayout(progress: isOpen ? 1 : 0, viewport: area.size.height) {
                    if isOpen || closing.contains(entry.group) {
                      VStack(spacing: 0) {
                        ForEach(match.brands, id: \.self) { brand in
                          Divider().padding(.leading, 48)
                          brandRow(brand)
                        }
                      }
                      .transition(.identity)
                    }
                  }
                  .clipped()
                  .allowsHitTesting(isOpen)
                  .accessibilityHidden(!isOpen)
                }
              }
              .background(Color(uiColor: .secondarySystemGroupedBackground),
                          in: RoundedRectangle(cornerRadius: 18))
              .padding(.horizontal, 20)
              .padding(.bottom, 20)
            }
          }
          .scrollDismissesKeyboard(.interactively)
          .accessibilityIdentifier("brandFilterList")
        }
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
            store.filter.brands = selection
            dismiss()
          }
          .accessibilityIdentifier("applyBrandFilter")
        }
      }
    }
    .interactiveDismissDisabled(selection != store.filter.brands)
  }

  private var searchBar: some View {
    HStack(spacing: 8) {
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
      if !selection.isEmpty {
        Button {
          selection.removeAll()
          search = ""
          searching = false
        } label: {
          Text("重置").font(.subheadline).foregroundStyle(.secondary)
            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("resetBrandFilter")
      }
    }
    .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 14)
  }

  private func toggleGroup(_ group: HotelGroup) {
    guard expanded.contains(group) else {
      withAnimation(disclosureAnimation) { _ = expanded.insert(group) }
      return
    }
    // Keep the rows mounted until the clip has closed.
    closing.insert(group)
    withAnimation(disclosureAnimation, completionCriteria: .removed) {
      _ = expanded.remove(group)
    } completion: {
      closing.remove(group)
    }
  }

  private func groupRow(_ entry: HotelBrandGroup, showAll: Bool) -> some View {
    let group = entry.group
    let allSelected = entry.brands.allSatisfy(selection.contains)
    let isExpanded = expanded.contains(group)
    let summary = entry.selectionSummary(selection)
    let layout = dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
      : AnyLayout(HStackLayout(spacing: 8))
    let label = HStack(spacing: 10) {
      if keyword.isEmpty {
        Image(systemName: "chevron.right")
          .font(.footnote.bold()).foregroundStyle(.secondary).frame(width: 16)
          .rotationEffect(.degrees(isExpanded ? 90 : 0))
      }
      RoundedRectangle(cornerRadius: 3).fill(group.color).frame(width: 11, height: 11)
      Text(group.name).font(.headline)
        .fixedSize(horizontal: false, vertical: true)
      if let summary {
        Text(summary).font(.subheadline).monospacedDigit()
          .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
          .layoutPriority(1)
      }
      Spacer(minLength: 0)
    }
    .multilineTextAlignment(.leading)
    .padding(.vertical, 8).frame(minHeight: 54).contentShape(Rectangle())

    return layout {
      if keyword.isEmpty {
        Button {
          toggleGroup(group)
        } label: {
          label
        }
        .buttonStyle(.plain)
        .accessibilityLabel(group.name)
        .accessibilityValue(summary ?? "")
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
            .font(.footnote.weight(.medium))
            .foregroundStyle(allSelected ? Color.red : Color.secondary)
            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel((allSelected ? "清空" : "全选") + group.name)
        .accessibilityIdentifier("selectBrandGroup_\(group.rawValue)")
      }
    }
    .padding(.leading, 14).padding(.trailing, 12)
  }

  private func brandRow(_ brand: HotelBrand) -> some View {
    let selected = selection.contains(brand)
    return Button {
      if !selection.insert(brand).inserted { selection.remove(brand) }
    } label: {
      HStack(spacing: 10) {
        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
          .font(.title3)
          .foregroundStyle(selected ? Color.accentColor : Color.secondary)
        Text(brand.name).fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .multilineTextAlignment(.leading)
      .padding(.leading, dynamicTypeSize.isAccessibilitySize ? 14 : 40)
      .padding(.trailing, 16).padding(.vertical, 6)
      .frame(minHeight: 48).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(brand.name)
    .accessibilityAddTraits(selected ? .isSelected : [])
    .accessibilityIdentifier("brandOption_\(brand.rawValue)")
  }
}

// Keep the rows at their natural height and reveal a single clipped block.
// A long group should take about as long to fill the screen as a short one.
private struct BrandRevealLayout: Layout {
  var progress: CGFloat
  let viewport: CGFloat

  var animatableData: CGFloat {
    get { progress }
    set { progress = newValue }
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    // A zero width here would animate the clip horizontally as well.
    guard let content = subviews.first else {
      return CGSize(width: proposal.width ?? 0, height: 0)
    }
    let size = content.sizeThatFits(.init(width: proposal.width, height: nil))
    let visible = min(viewport, size.height)
    let t = min(1, max(0, progress))
    // Defer most of the off-screen part until the end of the reveal.
    let height = visible * t + (size.height - visible) * pow(t, 10)
    return CGSize(width: size.width, height: height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews,
                     cache: inout ()) {
    subviews.first?.place(at: bounds.origin, anchor: .topLeading,
                          proposal: .init(width: bounds.width, height: nil))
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
