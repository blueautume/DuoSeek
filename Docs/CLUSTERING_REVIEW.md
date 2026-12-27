# 酒店地图聚合回归复核

## 现象与原因

地图初始可显示数字聚合；反复缩放或平移后，普通酒店标点逐渐失去数字聚合，出现大量独立标点。这是回归，不是刻意改变交互。

此前为修复选中酒店时的 MapKit 聚合崩溃，将选中／普通标点拆为固定复用池，并仅在初始化时设置聚合标识与显示优先级；遗漏了复用后的角色恢复。原有 13 项 UI 测试没有覆盖反复缩放触发的标点复用生命周期。

## 修复与验证

- 修复前：4 项生命周期测试中 2 项失败，共 6 条断言失败。普通标点在连续 3 次复用后，`clusteringIdentifier` 均变为 `nil`；选中标点的优先级均为 250，预期为 1000。结果：`/tmp/DuoSeekClusterBeforeFix.xcresult`。
- 修复：在 `prepareForReuse()` 中先调用 `super.prepareForReuse()`，再调用 `configureRole()`。视图脱离地图、准备复用时，按固定复用池恢复聚合标识、碰撞模式及优先级；保留选中酒店独立显示，不在已附着视图上切换聚合角色。
- 生命周期回归：4 项全部通过。结果：`/tmp/DuoSeekClusterReuseFix.xcresult`。
- UI 回归：3 条原崩溃路径及 1 条酒店选择后反复缩放用例全部通过，4 项、0 失败。缩放用例执行 9 次缩小、3 次放大、3 次缩小，共 15 次点击。结果：`/tmp/DuoSeekClusterSelectionUI.xcresult`。
- 截图人工复核：华东区域仍显示 680、120、176 等数字聚合，零散单店保持独立显示。[查看反复缩放后的截图](ClusteringReview/repeated-zoom.png)。
- 真机：已在“穷奇”安装并启动。回执：`/tmp/duoseek-cluster-qiongqi-install.json`、`/tmp/duoseek-cluster-qiongqi-launch.json`。
- 地图集成回归：5 项生命周期／选择／渲染测试全部通过，0 失败。新增测试将目录中上海附近的 24 家真实酒店放到实际 `MKMapView`，连续 3 轮放大、移至北京空区域、再缩至全国，要求每轮至少 80% 门店重新聚合，并核对成员来源、数字标签及聚合图像。结果：`/tmp/DuoSeekClusterMapIntegration.xcresult`。

## Mac 补充检查

Mac 每次 dequeue 后重新配置标记，未采用 iOS 回归版本的“仅初始化时配置”方式。本次未复现复用后丢失聚合的现象，Mac 聚合行为未作调整；标记类改为模块内可见，以便测试实际生产视图。

- 新增 3 项测试：重复复用、真实窗口中的 3 轮放大／平移／缩小，以及 8 轮酒店选择／关闭／缩放。使用目录中真实的 24 家酒店，核对至少 80% 门店重新聚合、成员来源、数字标签和图像。结果：`/tmp/DuoSeekMacClusteringFinal.xcresult`。
- 既有 14 项共享模型、会话和相机测试通过，0 失败、0 跳过。结果：`/tmp/DuoSeekMacExistingRegression.xcresult`。
- 人工操作 Mac 应用：搜索并打开本地酒店，窗口收窄到约 980 点，确认长地址换行、导航／收藏／分享以及固定关闭入口可用；关闭详情后连续点击 9 次缩小，实际显示 266、106、52 等数字聚合。
- 本次没有逐项操作系统分享、电话、地图导航与定位授权，也没有完整 Mac 界面自动化。
