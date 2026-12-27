# 弹窗与面板检查记录

更新日期：2026-11-11。范围包含 iOS 自有面板、原生系统展示入口，以及 macOS 对应界面。本文记录已实施的布局规则；验收结果见文末。

## 展示清单

| 平台 | 界面 | 普通竖屏最低状态 | 内容与退出方式 |
| --- | --- | --- | --- |
| iOS | 搜索面板 | 默认 92 点，随文字尺寸增加 | 展开后结果滚动；提供收起搜索、收起键盘与清除输入入口 |
| iOS | 地点详情 | 290 点 | 关闭与主要操作固定，详细内容滚动 |
| iOS | 酒店详情 | 290 点 | 关闭、导航与收藏固定，详细内容滚动 |
| iOS | 附近酒店 | 220 点 | 返回、关闭、范围与筛选保持可达，酒店列表滚动 |
| iOS | 收藏酒店 | 290 点 | 标题与关闭固定，收藏列表滚动 |
| iOS | 关于寻朵 | 仅 `.large` | 说明列表滚动，导航栏固定“完成”按钮 |
| iOS / macOS | 定位错误提示 | 原生 alert，无高度档位 | 应用提供说明文字、关闭和系统设置入口 |
| macOS | 地点／酒店 inspector | 右侧栏，无高度档位 | 详情滚动，可关闭；栏宽可在 285–400 点间调整 |
| macOS | 设置 | 独立窗口，无高度档位 | 原生分组表单，最小内容尺寸 460×420 点 |

iOS 搜索、地点、酒店、附近和收藏共用一个路由 sheet；“关于寻朵”是其上的独立 sheet。macOS 使用 inspector 与设置窗口，不套用手机底部面板的最低高度。

## 统一布局规则

- 搜索输入区以缩放后的正文行高加留白计算，最小 50 点；紧凑面板高度为输入区高度加 42 点，最小 92 点。
- 辅助功能字号、纵向 compact size class，或可用视口高度小于 400 点时，所有路由仅提供 `.large`。系统中位高度估算不足以容纳当前路线最低内容时，不提供 `.medium`。
- 当前选中高度始终映射到有效档位；旋转、字号变化和路由切换不会向 sheet 提交集合以外的选择值。
- 关闭／返回控件与正文分开布局。长标题、地址、说明和列表可滚动；内容较拥挤时保留简洁的固定操作栏。
- 搜索在辅助功能字号下固定顶部筛选与键盘关闭控件，输入框和结果放在同一个滚动区域，避免横屏键盘挤出退出入口。打开关于页、选择结果及收起搜索时解除输入焦点。
- 从附近／收藏等列表进入酒店详情后，关闭详情恢复先前列表及其有效高度；从搜索进入酒店详情后返回紧凑搜索。关闭地点／列表回到紧凑搜索，受全高回退规则约束。

实现位置：[ExploreView.swift](../DuoSeek/Views/ExploreView.swift)、[MapSearchPanel.swift](../DuoSeek/Views/MapSearchPanel.swift)、[HotelSheets.swift](../DuoSeek/Views/HotelSheets.swift)。

## 地图几何与聚合

面板实际高度测量绑定当前路线、选中档位和视口高度。地图边距只复用匹配的测量值，状态切换时先采用目标高度估算，避免将上一面板的高度用于新详情定位。浮动地图按钮使用同一遮挡高度，全高状态隐藏。

本轮同时处理了 MapKit 聚合崩溃路径：普通酒店与选中酒店采用固定聚合角色和独立复用池，角色变化时替换注释，避免在相机动画中修改已挂载 marker 的 `clusteringIdentifier`。实现见 [HotelMapView.swift](../DuoSeek/Views/HotelMapView.swift)。

随后修复了此改动遗漏复用角色恢复导致的缩放聚合回归；已通过 5 项地图测试与 4 项相关 UI 回归，并重新安装到“穷奇”。原因、证据和截图见 [聚合回归复核](CLUSTERING_REVIEW.md)。

## 系统控制的展示

品牌筛选 `Menu`、`ShareLink` 分享界面、系统定位授权，以及电话、Apple 地图和网页跳转由系统或外部应用决定布局。应用检查入口、传递内容及返回后的状态，不设置这些界面的最低高度。macOS 对应入口同样使用原生菜单、分享与授权界面。

Mac 实现：[MacExploreView.swift](../DuoSeekMac/MacExploreView.swift)、[MacInspectorView.swift](../DuoSeekMac/MacInspectorView.swift)、[DuoSeekMacApp.swift](../DuoSeekMac/DuoSeekMacApp.swift)。

## 验证结果

2026-11-11，Xcode 27.2 / iOS 27.2 / iPhone 17 Pro 模拟器：

- 最终 13 个默认 UI 用例全部通过，0 失败、0 跳过。分两组在独立模拟器执行：4 项酒店与键盘关键路径、9 项其余面板路径。
- 横屏酒店与最大字号横屏搜索额外复核 2 项，通过，并使用整屏截图检查实际显示。
- 本轮发现的 MapKit 聚合崩溃，在酒店详情收起、收藏重启与有收藏列表返回三条路径重跑后均未复现。
- iOS 真机 Debug 安装包构建与签名校验通过。
- 本轮未重跑 macOS 界面自动化或逐项操纵系统分享／定位授权弹窗；这些入口完成了代码与原生布局审查。
- 2026-11-11 已将本轮新版更新安装至“穷奇”（iPhone 15 Plus），并成功启动。
- 后续补查 Mac：14 项既有测试与 3 项真实地图聚合专项测试通过；人工检查约 980 点窄窗口下的酒店详情、长地址与关闭入口，以及关闭详情后连续缩小的数字聚合。见 [Mac 补充检查](CLUSTERING_REVIEW.md#mac-补充检查)。

结果包（本机）：`/tmp/DuoSeekModalCriticalRegression.xcresult`、`/tmp/DuoSeekModalAdditionalRegression.xcresult`、`/tmp/DuoSeekModalLandscapeCapture.xcresult`。

| 截图 | 预览 |
| --- | --- |
| 搜索最低位 | [查看](ModalReview/search-low.png) |
| 地点详情最低位 | [查看](ModalReview/place-low.png) |
| 酒店详情最低位 | [查看](ModalReview/hotel-low.png) |
| 附近列表最低位 | [查看](ModalReview/nearby-low.png) |
| 空收藏最低位 | [查看](ModalReview/favorites-empty.png) |
| 返回有收藏列表 | [查看](ModalReview/favorites-list.png) |
| 关于寻朵全高 | [查看](ModalReview/about.png) |
| 最大辅助功能字号附近页 | [查看](ModalReview/accessibility-nearby.png) |
| 横屏酒店详情 | [查看](ModalReview/hotel-landscape.png) |
| 最大字号横屏搜索 | [查看](ModalReview/search-accessibility-landscape.png) |

验收入口：[DuoSeekUITests.swift](../DuoSeekUITests/DuoSeekUITests.swift)。
