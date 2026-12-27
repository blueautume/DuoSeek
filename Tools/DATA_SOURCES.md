# 亚朵与全季酒店目录

iOS 和 Mac 共享 `DuoSeek/Resources/hotels.json`。本次共打包 6,346 家门店，包含 2,291 家亚朵旗下门店和 4,055 家全季酒店。

| 来源 | 快照日期 | 门店数 | 查询目的地数 |
| --- | --- | ---: | ---: |
| [亚朵官方移动预订目录](https://mobile.yaduo.com/atour/hotel) | 2026-11-09 | 2,291 | 269 |
| [华住会全季酒店目录](https://hrewards.huazhu.com/hotel) | 2026-12-27 | 4,055 | 398 |

`schemaVersion=2` 将每个来源的名称、入口、抓取时间、入住日期和数量存放在 `sources` 数组里。根级 `fetchedAt` 取最近一次抓取时间，`sourceURL` 保留老版本的亚朵入口。两份来源合计查询 667 个目的地，含重复地区及县级抽查。应用按门店的城市名称分组，共 373 组。全季的城市名若与同省亚朵目录仅相差末尾的“市”，统一沿用已有市名。县级和地级目的地仍按各自来源区分。

## 亚朵

- 官方入口：<https://mobile.yaduo.com/atour/hotel>
- 城市目录：`POST https://api2.yaduo.com/atourlife/city/listOfChain`
- 酒店目录：`POST https://api2.yaduo.com/atourlife/chain/cityChainList`
- 本次目录完成时间：2026-11-09 16:28:17（Asia/Shanghai）。
- 查询日期：2026-11-09 入住，2026-11-10 离店。
- 全部 269 个官方城市查询成功，3,107 行按官方 `chainId` 去重，得到 2,291 家酒店。
- 数量涵盖官方移动预订目录当次列出的中国大陆酒店，包含部分满房门店；不能保证涵盖尚未上架或暂停展示的门店。
- 公开前端当前按城市请求完整列表，不发送 page/pageSize，接口返回列表而不返回分页元数据。未来若接口结构变化，更新脚本会拒绝非列表响应。

### 亚朵坐标

官网接口没有显式声明坐标系。以下证据支持将原坐标认定为 GCJ-02，这是基于前端行为的推断：

1. [官方 hotel/map 前端脚本](https://oss-front-code-prod-c.yaduo.com/fe-wechat/prod/20261015164103/static/js/28.9bebbba5e7629d5dd16e.js) 直接使用 `detail.longitude/detail.latitude` 创建 `AMap.Marker` 和设置 `AMap.Map.panTo`，没有调用坐标转换。
2. [高德官方文档](https://lbs.amap.com/api/javascript-api/guide/abc/basetype) 声明高德采用 GCJ-02 坐标系。
3. 项目已有 1,699 个官方目录与历史高德地点的一对一匹配，其原坐标距离中位数为 17.4 米，1,471 个匹配小于 50 米。此项仅为辅助校验。

应用打包时使用常见 GCJ 近似算法的迭代逆变换，将 `latitude/longitude` 转成 WGS-84，同时将官网原值保留为 `sourceLatitude/sourceLongitude`。每条坐标都进行往返检查，允许误差不超过 `1e-7` 度。往返检查验证转换实现自洽，不代表酒店位置已经逐店实地核验，导航仍应核对具体地址。应用应读取根级 `coordinateSystem` 与 `sourceCoordinateSystem`，避免重复转换。

### 亚朵品牌与电话

品牌按官方名称关键词识别，JSON 中存储 `atour`、`atourS`、`atourX`、`light`、`nature`（见野）、`savhe`（萨和）或 `other`（嘉邸的历史编码）。上海徐家汇 A.T.HOUSE 嘉邸酒店沿用编号 `3100075`。应用内品牌显示为 A.T.HOUSE，地图标注“嘉邸”，两种名称以及 Athouse 均可搜索。遇到无法识别的新品牌时，更新工具会报告门店名称以便核对。

本次官方目录未提供电话号码。1,670 个号码来自项目原有的历史高德数据，只有已确认与官方门店一对一匹配、且当前官方 ID 与名称一致时才回填；它们标记为 `phoneSource=confirmed_local_match`，未由本次官网重新验证。其余 621 家酒店电话为 `null`。应用展示/拨号时可依此标注来源。

## 全季

详见[采集说明](../data/ji/processed/2026-12-27/README.md)、[逐城复核记录](../data/ji/processed/2026-12-27/report.json)及[坐标依据](JI_PILOT.md)。

- 选择 2026-12-28 入住，次日离店，按华住品牌代码 2 筛选。查询全部 369 个中国大陆主要目的地并抽查 29 个下属目的地。4,046 家来自列表，另有 9 家仅出现在本次查询的官方详情页且标为营业，分别保留 `listingSource=list` 和 `detail_only`。未向华住核对全国在营清单，未展示或暂停预订的门店可能缺失。
- `brand=ji`。10 个原始 ID 与亚朵重复，29 个有前导零。全季使用 `ji:` 加华住 ID 字符串，亚朵保持原 ID，既有收藏可继续使用。
- 直接沿用已转换为 WGS-84 的坐标及官方原值，打包时逐条检查往返误差。22 家有本次华住详情电话（`huazhu_official_detail`、`huazhu_same_day_pilot`），363 家从 ID、名称、坐标完全相符的历史资料回填（`historical_partial_match`），未重新验证。其余电话为空。

## 更新与校验

在项目根目录运行：

```sh
# 使用已有完整复核快照重新打包，不发出网络请求
python3 Tools/refresh_hotels.py

# 校验现有 app bundle 的完整性、品牌、坐标转换，不写文件
python3 Tools/refresh_hotels.py --check

# 仅重新查询亚朵城市，继续打包已核验的全季快照
python3 Tools/refresh_hotels.py --fetch
```

全季使用固定的已复核快照。下一批采集后用 `python3 Tools/export_ji.py --run data/ji/official/YYYY-MM-DD` 导出并复核报告。确认日期、完整性、冲突、坐标及电话来源后，再更新 `Tools/refresh_hotels.py` 的 `JI_SNAPSHOT` 和 `JI_SHA256`（运行 `shasum -a 256 data/ji/processed/YYYY-MM-DD/hotels.json` 获取），重新打包、校验。不要直接打包采集中途的结果。

打包和校验无需登录、令牌、地图密钥或第三方 Python 库。联网更新亚朵会在 `data/app-refresh/时间戳/` 保存查询证据。亚朵城市请求失败、同一官方 ID 存在非空字段冲突、全季快照校验失败、坐标无效或任一来源酒店数量减少超过 10% 时，均保留原应用数据并停止替换。成功替换使用临时文件原子重命名，旧版本归档在 `data/app-refresh/archive/`。

亚朵原始依据如下。

- `data/verification/2026-11-09_162455/verification-report.json`
- `data/verification/2026-11-09_162455/official-hotels.json`
- `data/verification/2026-11-09_162455/cities.json`
- `data/processed/hotels.json`
- `data/processed/cleaning-report.json`
- `data/comparison/official-comparison-2026-11-09.json`

原始复核报告与酒店来源均保留，打包脚本在读取已复核 processed 数据时验证其 SHA-256，避免来源悄悄变化后继续输出。
