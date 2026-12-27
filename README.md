# 寻朵 DuoSeek

独立开发的亚朵酒店位置查询工具，与亚朵集团无隶属关系。中文名称为「寻朵」，英文名称为 **DuoSeek**；系统应用显示名随语言显示为「寻朵」或「DuoSeek」。

原生 SwiftUI iOS 与 macOS 应用，使用 Apple MapKit 在地图上展示亚朵官方预订目录的 **2,291 家酒店**。最低支持 iOS 17 和 macOS 14，适配 iPhone、iPad 与 Mac，无第三方依赖，无需地图 API Key。

[查看界面预览](Docs/preview.png)

[查看学校附近酒店与距离](Docs/nearby-atour.png)

[查看弹窗与面板检查记录](Docs/MODAL_REVIEW.md)

## 运行

1. 用 Xcode 26 或更新版本打开 `DuoSeek.xcodeproj`。
2. iPhone / iPad 选择 `DuoSeek` scheme 和对应模拟器；Mac 选择 `DuoSeekMac` scheme 和 `My Mac`，点击 Run。
3. 在真机运行时，在 Signing & Capabilities 选择自己的开发团队。

两个原生 target 位于同一个项目内。Mac 版使用独立的 macOS 窗口与交互，共享酒店模型、搜索服务与目录资源。

Mac 调试版默认使用本地签名，可直接在 `My Mac` 运行，无需开发证书。

命令行构建模拟器版本：

```sh
xcodebuild -project DuoSeek.xcodeproj -scheme DuoSeek \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/DuoSeekDerivedData \
  CODE_SIGNING_ALLOWED=NO build
```

命令行构建 Mac 版本：

```sh
xcodebuild -project DuoSeek.xcodeproj -scheme DuoSeekMac \
  -destination 'platform=macOS' \
  -derivedDataPath /tmp/DuoSeekMacDerivedData \
  build
```

## iPhone / iPad 功能

- 全屏地图与底部可上拉搜索面板，移除顶部宣传区和常驻“发现”卡片。
- 搜索学校、车站、商圈或地址，显示真实 Apple Maps 地点建议与结果；地点查询不会清空周围酒店标点。
- 点地点进入低位详情，选择“附近亚朵”查看 5 / 10 / 20 公里内门店，按直线距离从近到远排序。
- 附近列表收起后保留标题、返回、筛选、范围与数量摘要；地点、酒店详情及收藏使用各自合适的最低高度，避免套用搜索栏高度裁切内容。
- 地点和酒店详情固定主要操作及关闭入口；横屏或辅助功能大字号下统一使用全高面板、固定简洁操作栏并滚动正文。搜索可随字号调整高度，键盘开启时保留收起入口。
- “筛选”下拉菜单支持同时选择多个品牌，空选集代表全部品牌。
- 点击地图或列表中的酒店，默认打开低位详情，可拖动或点击“查看更多信息”展开。
- iOS 26+ 使用原生 Liquid Glass，iOS 17–25 回退到系统毛玻璃；低位和中位面板允许继续操作地图。
- 酒店标点自动聚合；支持地址复制、分享、拨号及 Apple 地图导航。
- 收藏保存在设备本地，重新打开应用后保留。
- 点击定位按钮后请求位置权限，首次启动默认展示全国。
- 支持深色外观、VoiceOver 标签、横屏和搜索键盘下的紧凑布局。

## Mac 功能

- 原生侧边栏、地图与右侧详情栏，可调整窗口和栏宽，支持多窗口。
- 侧边栏搜索学校、车站或地址，选择地点后点击详情中的“附近亚朵”，查看 5 / 10 / 20 公里内酒店与直线距离；也可直接查看地图中心附近的酒店。
- 多品牌筛选、酒店聚合标点、收藏列表与地图选择联动；每个窗口独立保留搜索、品牌选择和所选地点。
- 详情栏提供地点或酒店信息、附近距离、地址复制、分享、收藏和 Apple 地图导航。
- 使用原生菜单、工具栏与设置窗口，遵循系统外观；点击“我的位置”时才请求定位权限。
- 收藏保存在这台 Mac 上，各 Mac 窗口共享；目前不会与 iPhone 自动同步。

“地图”菜单提供以下快捷键；系统菜单还提供侧边栏控制与设置入口：

| 操作 | 快捷键 |
| --- | --- |
| 搜索地点或地址 | ⌘F |
| 放大 / 缩小 | ⌘= / ⌘− |
| 显示所有酒店 | ⌘0 |
| 我的位置 | ⇧⌘L |
| 附近亚朵 | ⇧⌘N |
| 显示 / 隐藏详细信息 | ⌘I |
| 关闭当前详情 | Esc |

## 数据范围与更新

随应用打包的是 **2026-11-09** 的官方目录快照，269 个官方城市查询全部成功，按官方门店 ID 去重。应用不会在启动时发起数百次官网请求；门店文本与收藏可离线使用，地图底图和导航需要网络。

iOS 与 Mac target 直接共用 `DuoSeek/Models/` 中的三个 Swift 文件和 `DuoSeek/Resources/hotels.json`，不维护两份目录。刷新数据后，两个平台都会打包同一份最新目录快照。

覆盖范围是官方移动预订接口当次可列出的中国大陆酒店，包含部分满房门店。未上架或暂停展示门店可能不在目录内。品牌包含亚朵、亚朵 S、亚朵 X、轻居、见野、萨和，以及目录中的 A.T.HOUSE 嘉邸。

官方前端直接使用返回坐标绘制高德地图，因此推断原坐标系为 GCJ-02；打包工具将坐标转换成 WGS-84 供 MapKit 使用，并保留原值及推断依据。1,670 个电话号码来自既有历史资料，详情页已标明；621 家没有号码，应用不显示拨号按钮。

```sh
# 检查应用数据，不修改任何文件
python3 Tools/refresh_hotels.py --check

# 从现有已核验资料重新打包
python3 Tools/refresh_hotels.py

# 重新查询全部官方城市并更新，通常需要数分钟
python3 Tools/refresh_hotels.py --fetch
```

更新工具在城市查询失败、结构异常、坐标校验失败或门店数量异常下降时保留旧数据。原有 `data/`、`scripts/` 与复核证据均保留。详细来源与限制见 [Tools/DATA_SOURCES.md](Tools/DATA_SOURCES.md)。

## 测试

在 Xcode 中选择 `DuoSeek` scheme 后按 Command-U。也可以将下面的 `SIMULATOR_ID` 替换为 `xcrun simctl list devices available` 中的设备 ID：

```sh
xcodebuild -project DuoSeek.xcodeproj -scheme DuoSeek \
  -destination 'platform=iOS Simulator,id=SIMULATOR_ID' \
  -derivedDataPath /tmp/DuoSeekDerivedData \
  CODE_SIGNING_ALLOWED=NO test
```

21 个单元与地图集成用例覆盖目录完整性、多品牌筛选、附近半径、直线距离排序、距离单位、中文 URL、电话缺失、收藏持久化，以及标记复用、选择角色和反复缩放后的真实地图聚合。14 个默认界面用例覆盖极简首屏、多选菜单、低位详情展开、收藏重启、各面板下拉后的控件完整性与返回路径、酒店选择后的反复缩放，以及横屏、辅助功能大字和键盘同时出现的场景。

另有真实地图服务的联网验收用例：搜索“上海大学附属嘉善实验学校”→地点详情→附近亚朵及距离→酒店详情。该测试默认跳过，在 Xcode scheme 的 Test 环境变量中设置 `ATOUR_LIVE_MAP_SEARCH_TESTS=1` 可启用；不使用假地点或固定生产结果替代网络服务。

既有 iOS 验收记录：在 Xcode 27.2 / iOS 27.2 模拟器执行了全部 21 个用例（包括联网验收），均通过。本轮增加 Mac 支持后，已重新运行并通过 16 个 iOS 单元用例；此回归不包含界面和联网验收用例。

Mac 在 Xcode 中选择 `DuoSeekMac` scheme 和 `My Mac` 后按 Command-U，或运行：

```sh
xcodebuild -project DuoSeek.xcodeproj -scheme DuoSeekMac \
  -destination 'platform=macOS' \
  -derivedDataPath /tmp/DuoSeekMacDerivedData \
  test
```

Mac 测试 target 包含 17 个单元与地图集成用例，覆盖应用内完整共享目录、品牌与中文搜索组合、附近半径与距离排序、无效范围、中文地图链接、电话缺失、收藏持久化、多窗口共享收藏与各窗口独立的搜索状态、真实 MKMapView 的立即定位与缩放，以及标记复用、反复缩放平移后的数字聚合、酒店选择与关闭后的聚合恢复。本轮在 macOS 27.2 运行，17 项均通过；另人工检查了窄窗口酒店详情与实际缩小后的数字显示。这些不包含完整 Mac 界面自动化或真实地图服务的联网验收。

另在 Mac 上人工验证了真实地点搜索、学校详情、附近亚朵列表、酒店详情、收藏、多品牌菜单及原生全屏地图。搜索“上海大学附属嘉善实验学校”后，10 公里内列出 3 家酒店，直线距离约为 1.0、2.9、3.1 公里，底图及地点和酒店标点正常显示。

地图通过摘要入口提供 VoiceOver 操作，酒店列表支持逐店浏览，避免无障碍系统枚举数千个地图标点。

## 代码结构

```text
DuoSeek/
  DuoSeekApp.swift          iOS 应用入口
  Models/Hotel.swift         酒店、品牌、目录与搜索条件
  Models/HotelStore.swift    目录读取、筛选、收藏和按需定位
  Models/PlaceSearchService.swift 真实地点建议、搜索与取消
  Views/ExploreView.swift    地图与原生面板路由
  Views/MapSearchPanel.swift 地点搜索与多品牌菜单
  Views/HotelMapView.swift   酒店聚合、地点蓝针及地图操作
  Views/HotelSheets.swift    地点/酒店详情、附近列表与原生玻璃样式
  Resources/hotels.json      完整门店快照与来源元数据
DuoSeekMac/
  DuoSeekMacApp.swift       Mac 应用入口、原生菜单与设置
  MacExploreSession.swift   每个窗口独立的搜索、筛选与选择状态
  MacExploreView.swift      侧边栏、地图、工具栏与详情栏布局
  MacHotelMapView.swift     原生 AppKit 地图、聚合与镜头控制
  MacInspectorView.swift    地点/酒店详情与设置页
Tools/                      数据更新与校验
DuoSeekTests/              iOS 单元测试
DuoSeekUITests/            iOS 关键交互测试
DuoSeekMacTests/           Mac 共享模型与窗口会话测试
```
