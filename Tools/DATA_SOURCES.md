# 亚朵酒店目录

应用内的 `DuoSeek/Resources/hotels.json` 来自当前项目已有的官方目录及复核记录，未修改原始文件。

- 官方入口：<https://mobile.yaduo.com/atour/hotel>
- 城市目录：`POST https://api2.yaduo.com/atourlife/city/listOfChain`
- 酒店目录：`POST https://api2.yaduo.com/atourlife/chain/cityChainList`
- 本次目录完成时间：2026-11-09 16:28:17（Asia/Shanghai）。
- 查询日期：2026-11-09 入住，2026-11-10 离店。
- 全部 269 个官方城市查询成功，3,107 行按官方 `chainId` 去重，得到 2,291 家酒店。
- 数量涵盖官方移动预订目录当次列出的中国大陆酒店，包含部分满房门店；不能保证涵盖尚未上架或暂停展示的门店。
- 公开前端当前按城市请求完整列表，不发送 page/pageSize，接口返回列表而不返回分页元数据。未来若接口结构变化，更新脚本会拒绝非列表响应。

## 坐标

官网接口没有显式声明坐标系。以下证据支持将原坐标认定为 GCJ-02，这是基于前端行为的推断：

1. [官方 hotel/map 前端脚本](https://oss-front-code-prod-c.yaduo.com/fe-wechat/prod/20261015164103/static/js/28.9bebbba5e7629d5dd16e.js) 直接使用 `detail.longitude/detail.latitude` 创建 `AMap.Marker` 和设置 `AMap.Map.panTo`，没有调用坐标转换。
2. [高德官方文档](https://lbs.amap.com/api/javascript-api/guide/abc/basetype) 声明高德采用 GCJ-02 坐标系。
3. 项目已有 1,699 个官方目录与历史高德地点的一对一匹配，其原坐标距离中位数为 17.4 米，1,471 个匹配小于 50 米。此项仅为辅助校验。

应用打包时使用常见 GCJ 近似算法的迭代逆变换，将 `latitude/longitude` 转成 WGS-84，同时将官网原值保留为 `sourceLatitude/sourceLongitude`。每条坐标都进行往返检查，允许误差不超过 `1e-7` 度。往返检查验证转换实现自洽，不代表酒店位置已经逐店实地核验，导航仍应核对具体地址。应用应读取根级 `coordinateSystem` 与 `sourceCoordinateSystem`，避免重复转换。

## 品牌与电话

品牌按官方名称关键词识别，JSON 中存储 `atour`、`atourS`、`atourX`、`light`、`nature`（见野）、`savhe`（萨和）或 `other`。唯一的 `other` 是上海徐家汇 A.T.HOUSE 嘉邸酒店，保留为其他品牌，不将它错误归类为亚朵主品牌。

本次官方目录未提供电话号码。1,670 个号码来自项目原有的历史高德数据，只有已确认与官方门店一对一匹配、且当前官方 ID 与名称一致时才回填；它们标记为 `phoneSource=confirmed_local_match`，未由本次官网重新验证。其余 621 家酒店电话为 `null`。应用展示/拨号时可依此标注来源。

## 更新与校验

在项目根目录运行：

```sh
# 使用已有完整复核快照重新打包，不发出网络请求
python3 Tools/refresh_hotels.py

# 校验现有 app bundle 的完整性、品牌、坐标转换，不写文件
python3 Tools/refresh_hotels.py --check

# 重新查询全部当前官方城市（通常需要数分钟）
python3 Tools/refresh_hotels.py --fetch
```

不需要登录、令牌、地图密钥或第三方 Python 库。联网更新会在 `data/app-refresh/时间戳/` 保存查询证据。任何城市请求失败、同一官方 ID 存在非空字段冲突、数据结构变化、坐标无效或酒店数量减少超过 10%，均保留原应用数据并停止替换。成功替换使用临时文件原子重命名，旧版本归档在 `data/app-refresh/archive/`。

原始依据：

- `data/verification/2026-11-09_162455/verification-report.json`
- `data/verification/2026-11-09_162455/official-hotels.json`
- `data/verification/2026-11-09_162455/cities.json`
- `data/processed/hotels.json`
- `data/processed/cleaning-report.json`
- `data/comparison/official-comparison-2026-11-09.json`

原始复核报告与酒店来源均保留，打包脚本在读取已复核 processed 数据时验证其 SHA-256，避免来源悄悄变化后继续输出。
