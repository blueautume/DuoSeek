# 寻朵 DuoSeek

「寻朵」是独立开发的酒店位置查询工具，与所收录的酒店集团均无隶属关系。英文名称为 **DuoSeek**。

原生 SwiftUI iOS 与 macOS 应用，使用 Apple MapKit 在地图上展示**10 个集团的 40,129 家酒店**，覆盖亚朵、华住、锦江、首旅如家、东呈、希尔顿、洲际、万豪、雅高和温德姆。最低支持 iOS 17 和 macOS 14，适配 iPhone、iPad 与 Mac，无第三方依赖，无需地图 API Key。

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
- 可直接搜索“上海全季”“上海希尔顿”、集团、品牌或门店名。学校、车站、商圈或地址的地点建议来自 Apple Maps。地点查询不会清空周围酒店标点。
- 点地点进入低位详情，选择“附近酒店”查看 5 / 10 / 20 公里内门店，按直线距离从近到远排序。
- 附近列表收起后保留标题、返回、筛选、范围与数量摘要；地点、酒店详情及收藏使用各自合适的最低高度，避免套用搜索栏高度裁切内容。
- 地点和酒店详情固定主要操作及关闭入口；横屏或辅助功能大字号下统一使用全高面板、固定简洁操作栏并滚动正文。搜索可随字号调整高度，键盘开启时保留收起入口。
- “筛选”按集团展开旗下品牌。可整组选取、跨集团多选和搜索品牌。有选择时，集团名后显示已选品牌数和集团品牌总数，例如“已选3/8”。点“完成”统一生效，清空选择后显示全部品牌。
- 地图右侧“＋”上方的双向斜箭头可一次显示所有符合当前筛选的酒店。没有筛选时显示全部酒店，只有一家时定位到该门店。
- 点击酒店直接展开地址、可用电话和目录日期。酒店和地点详情的两个主要操作等宽并排，空间不足时改为上下排列。酒店面板随内容调整高度。点关闭时，系统面板平滑返回搜索栏或原来的列表高度。
- iOS 26+ 使用原生 Liquid Glass，iOS 17–25 回退到系统毛玻璃；低位和中位面板允许继续操作地图。
- 酒店标点自动聚合。单店图标显示品牌前两个有效字符，地图标签保留完整店名。比如“如家·neo”显示“如家”，“喜来登”显示“喜来”。A.T.HOUSE 标为“AT”，可以用“嘉邸”或“Athouse”搜索。
- 筛选列表平滑展开和收起，跟随系统的“减弱动态效果”设置。支持地址复制、分享、拨号和 Apple 地图导航。
- 点“亚朵预订”可选亚朵 App、微信小程序或门店官网。选择“打开亚朵 App”会自动复制完整店名，进入亚朵后可粘贴搜索。华住可选华住会 App、微信或网页。锦江提供微信入口，希尔顿使用官方微信引导页。缺少单店路径时可复制店名并打开微信，按提示搜索。系统无法打开所选应用时转到门店官网，长按预订也可直接[打开门店网页](Docs/HOTEL_BOOKING.md)。
- 长按搜索结果或附近列表中的酒店可收藏，长按收藏列表中的酒店可取消。收藏保存在本机。
- 点击定位按钮后请求位置权限，首次启动默认展示全国。
- 支持深色外观、VoiceOver 标签、横屏和搜索键盘下的紧凑布局。

## Mac 功能

- 原生侧边栏、地图与右侧详情栏，可调整窗口和栏宽，支持多窗口。
- 侧边栏搜索学校、车站或地址，选择地点后点击详情中的“附近酒店”，查看 5 / 10 / 20 公里内酒店与直线距离；也可直接查看地图中心附近的酒店。
- 在筛选弹窗中输入集团、品牌或别名即可缩小选择范围。可按集团全选或跨集团勾选，地图即时更新，每个窗口独立保留筛选条件。
- 详情栏提供地址复制、分享、收藏、Apple 地图导航和官方预订渠道。点渠道箭头可选择本机支持的 App、微信入口，或复制店名。
- 按 ⌘0 可看全筛选结果。地图定位与缩放平滑过渡，可用鼠标或触控板中断，并遵循系统的“减弱动态效果”。点击“我的位置”时请求定位权限。
- 收藏保存在这台 Mac 上，各 Mac 窗口共享；目前不会与 iPhone 自动同步。

“地图”菜单提供以下快捷键；系统菜单还提供侧边栏控制与设置入口：

| 操作 | 快捷键 |
| --- | --- |
| 搜索地点或地址 | ⌘F |
| 放大 / 缩小 | ⌘= / ⌘− |
| 显示所有酒店 | ⌘0 |
| 我的位置 | ⇧⌘L |
| 附近酒店 | ⇧⌘N |
| 显示 / 隐藏详细信息 | ⌘I |
| 关闭当前详情 | Esc |

## 数据范围与更新

iOS 和 Mac 共用 `DuoSeek/Models/` 与 `DuoSeek/Resources/` 下的两份目录。门店信息、筛选和收藏可离线使用。底图、地点搜索、导航和预订需要网络。

| 目录 | 采集日期 | 门店数 | 范围 |
| --- | --- | ---: | --- |
| 亚朵 | 2026-11-09 | 2,291 | 269 个官方城市，含亚朵、亚朵 S、亚朵 X、轻居、见野、萨和与嘉邸等 |
| 全季 | 2026-12-27 | 4,055 | 中国大陆 31 个省级地区，华住会预订列表 4,046 家，另有 9 家仅在官方详情页查到 |
| 其他门店 | 2026-12-28 | 33,783 | 34,855 个预订渠道，1,072 家同时收录于两个集团 |

目录反映采集时可查的门店，可能遗漏暂停展示或仅在特定日期展示的酒店。实时营业和可订情况请在对应品牌官网确认。全季门店 ID 添加 `ji:` 前缀，保留前导零并与亚朵的同号门店区分。亚朵的原有 ID 和收藏键保持不变。

共 37,384 家有 WGS-84 坐标。2,745 家原始坐标基准待核，标记为约略位置，详情打开地图搜索。雅高与华住、希尔顿与锦江合作门店在双方均可筛选，合计门店数按地图上的唯一记录计算。缺少街道地址时显示已知行政区。

亚朵和全季均保留原坐标，按官网地图使用方式推断为 GCJ-02，转换为 WGS-84 后交给 MapKit。亚朵有 1,670 家附历史电话。全季有 385 家附电话，其中 22 家来自本次官网详情，363 家来自历史匹配。详情页会标明历史电话，缺少号码时隐藏拨号按钮。

```sh
# 检查亚朵与全季，不修改任何文件
python3 Tools/refresh_hotels.py --check

# 从现有已核验资料重新打包
python3 Tools/refresh_hotels.py

# 重新查询亚朵官方城市，合并已核验的全季目录
python3 Tools/refresh_hotels.py --fetch

# 用本地九集团原始目录和地图候选校验增量，去掉 --check 可重新导出
python3 Tools/export_chain_hotels.py /path/to/九集团门店与微信入口 --check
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

[地图性能设计与同机对比结果](Docs/MAP_PERFORMANCE.md)

单元与地图集成用例覆盖十个集团、合作门店去重、约略位置、分层聚合、平移复用、快速切换筛选、附近结果缓存、缩放性能、目录完整性、同号门店收藏隔离、预订跳转、店名复制与网页回退、多品牌筛选、附近半径、直线距离排序、距离单位、中文 URL、电话缺失、收藏持久化，以及标记复用、选择角色和反复缩放后的真实地图聚合。界面用例覆盖集团与品牌联动、微信入口、酒店关闭后恢复搜索高度与附近列表范围、搜索栏与详情按钮对齐、全季搜索与详情、亚朵预订菜单的选择、关闭和最大字号显示、极简首屏、多选菜单、酒店完整首屏、长按收藏与重启、各面板下拉后的控件完整性与返回路径、酒店选择后的反复缩放，以及横屏、辅助功能大字和键盘同时出现的场景。

另有真实地图服务的联网验收用例：搜索“上海大学附属嘉善实验学校”→地点详情→附近酒店及距离→酒店详情。该测试默认跳过，在 Xcode scheme 的 Test 环境变量中设置 `ATOUR_LIVE_MAP_SEARCH_TESTS=1` 可启用；不使用假地点或固定生产结果替代网络服务。

Mac 在 Xcode 中选择 `DuoSeekMac` scheme 和 `My Mac` 后按 Command-U，或运行：

```sh
xcodebuild -project DuoSeek.xcodeproj -scheme DuoSeekMac \
  -destination 'platform=macOS' \
  -derivedDataPath /tmp/DuoSeekMacDerivedData \
  test
```

Mac 单元与地图集成测试覆盖应用内完整共享目录、品牌与中文搜索组合、附近半径与距离排序、无效范围、中文地图链接、电话缺失、收藏持久化、多窗口共享收藏与各窗口独立的搜索状态、品牌与集团筛选、预订渠道回退、真实 MKMapView 的定位与缩放，以及标记复用、反复缩放平移后的数字聚合、酒店选择与关闭后的聚合恢复。

地图通过摘要入口提供 VoiceOver 操作，酒店列表支持逐店浏览，避免无障碍系统枚举数千个地图标点。

## 代码结构

```text
DuoSeek/
  DuoSeekApp.swift          iOS 应用入口
  Models/Hotel.swift         酒店、预订、目录与搜索条件
  Models/HotelGroup.swift    集团、品牌与合作渠道
  Models/HotelStore.swift    目录读取、筛选、收藏和按需定位
  Models/HotelMapLayer.swift 分层聚合、可视区域查询和标注复用
  Models/PlaceSearchService.swift 真实地点建议、搜索与取消
  Views/ExploreView.swift    地图与原生面板路由
  Views/MapSearchPanel.swift 地点搜索与多品牌菜单
  Views/HotelMapView.swift   酒店聚合、地点蓝针及地图操作
  Views/HotelSheets.swift    地点/酒店详情、附近列表与原生玻璃样式
  Resources/hotels.json      亚朵与全季基础目录
  Resources/chain-hotels.json  其他品牌与合作渠道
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
