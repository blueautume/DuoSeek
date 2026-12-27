# 全季酒店目录初测 · 2026-12-27

**华住会的城市预订列表可用于制作地图样本。全国在营门店的完整性还需要和华住核对。** 本轮按寻朵现有的中国大陆范围测试普通全季，未纳入全季大观，未启动全国采集，也未改动应用目录或 11 月的采集记录。

[95 家样本](../data/ji/validation/2026-12-27/sample-hotels.json) · [逐页 ID 和统计](../data/ji/validation/2026-12-27/validation-report.json) · [手机目录对照](../data/ji/validation/2026-12-27/mobile-check.json)

## 实测结果

用[华住会预订页](https://hrewards.huazhu.com/hotel)的公开查询，选择 2026-12-28 入住、次日离店。按 `hotelStyle=2` 筛选，每页 20 条，翻页沿用首次返回的 `uuid`。未登录。虽然[城市目录](https://hweb-hotel.huazhu.com/hotels/city/getCityList)另列了“全国”，直接传 `cityName=全国` 得到 0 条，不能据此统计全国门店。

| 查询目的地 | 官网报告 | 实取 | 核对结果 |
| --- | ---: | ---: | --- |
| 湖州 | 22 | 22 | 两页分别 20、2 家，ID 无重复 |
| 安吉县、德清县、长兴县 | 3、4、2 | 9 | 9 个 ID 都在湖州结果中 |
| 喀什地区 | 15 | 15 | 取完一页，区县字段全部重复地区名 |
| 上海 | 278 | 58 | 仅取第 1、2、14 页，分别 20、20、18 家，三页无重复 |

- 主样本 104 条，按华住 `hotelId` 去重后 **95 家**。全部有名称、地址和有效范围内的坐标，均返回 `isOpening=true`。这只代表查询时的官网标记。
- 湖州换成 2027-01-04 入住再查两页，22 个 ID 完全一致。两个入住日的结果只用于比较，未重复计入。
- [手机官网湖州](https://m.huazhu.com/huazhu-HUZHOU)和[安吉](https://m.huazhu.com/huazhu-ANJIHUZHOU)页面里名称以“全季”开头的 22、3 家与各自预订列表的 ID 完全相同。[上海页面](https://m.huazhu.com/huazhu-SHANGHAI)只有 100 条各品牌酒店链接，其中全季 24 家，明显少于预订列表的 278 家。静态目录仅用于辅助核对。
- 5 家详情都返回了电话，名称、ID、品牌和原坐标与列表一致。其余 90 家未查详情，电话留空。区县有 9 家为空、15 家重复城市名，保留 `sourceArea`，这 24 家的 `district` 留空。

## 如何扩大覆盖

1. **先确定范围和核对依据。** 若要声称收录全部在营酒店，优先向华住申请指定日期的全季门店清单及应用展示授权。华住的[合作接口](https://docs.huazhu.com/dic/api/overview/flow/)需要商务签约，[酒店列表](https://docs.huazhu.com/dic/api/v1/hod/hotellist/)只覆盖合作渠道已上线且开业的酒店，[酒店详情](https://docs.huazhu.com/dic/api/v1/hod/static/)支持品牌、区县、电话和经纬度。需确认渠道覆盖范围。此路径只查阅了文档。
2. **用分城市查询验证覆盖。** 2,418 个城市条目按项目 31 个省级地区筛选，得到 2,205 个大陆目的地，其中 369 个无上级、1,836 个有上级。可先试完一个省，先查无上级目的地，再逐个核对下属目的地，统计只在子级出现的 ID。湖州样本不能证明其他城市也可省略县级查询。对同名城市、空结果、跨城推荐、缺页和总数变化单列复核。
3. **分开处理地图、营业状态和电话。** 首轮直接用列表的名称、地址和坐标建候选目录，按 `cityId` 关联省份。保留营业、开放预订和满房标志，单独核对筹备或状态冲突记录。电话按需从详情补齐。11 月的[暂停记录](../data/ji/processed/paused-summary.json)含 1,247 个 ID 和 418 条“即将开放预订”，[新版列表断点](../data/ji/official/2026-11-09/cities/)有 66 个 HTTP 418 错误。遇到访问限制就停止，不把失败记成无店。
4. **核对全国数量。** [华住 2026 年第三季度财报](https://ir.hworld.com/news-releases/news-release-details/h-world-group-limited-reports-third-quarter-2026-unaudited)列出截至 9 月 30 日集团全季在营 4,003 家、筹建 727 家，全季大观单列。财报没有在该表中拆出中国大陆全季数，仅作规模参考。

## 接入与复测

- 华住和亚朵的原 ID 有重叠。历史数据中的 `6505001` 同时指向昆明的全季和哈密的亚朵。样本使用 `ji:<hotelId>` 并保留原始字符串，避免收藏串店。正式接入时还需在 Swift 品牌枚举和打包校验中加入 `ji`。
- [华住详情页脚本](https://hrewards.huazhu.com/static/js/6.65759092.chunk.js)在中国门店地图上把 `lon/lat` 直接传给高德标记，结合[高德坐标说明](https://lbs.amap.com/api/javascript-api/guide/abc/basetype)，推断原值为 GCJ-02。样本保留 `sourceLongitude/sourceLatitude`，通过现有工具转为 WGS-84 并通过往返校验。尚未逐店实地确认位置。

在项目根目录运行以下命令可复测预订接口，默认明天入住。脚本每次新建 `data/ji/validation/时间戳/`，输出样本和逐页统计。手机网页对照为本次单独检查。脚本不写入 App 资源。

```sh
python3 Tools/probe_ji.py
```
