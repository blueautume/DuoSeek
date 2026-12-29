# 酒店详情与官方预订

六个集团的单店入口调查、OpenSDK 接入条件及测试门店见[微信小程序接入核对](WECHAT_ROUTES.md)。

2026-12-28 更新。iPhone 和 iPad 的酒店卡片按照内容高度展开。普通竖屏下保留上方地图，横屏或辅助功能大字下使用全高可滚动面板。

## 使用方式

- 点“亚朵预订”可以选择“打开亚朵 App”“微信小程序”或“打开门店网页”。选择 App 时，寻朵会先把完整店名复制到本机剪贴板。进入亚朵后，在搜索框粘贴即可查找这家店。选其他方式或直接关闭菜单都不会复制店名。
- 点“华住会预订”可选华住会 App、微信小程序或门店网页。Mac 可直接点详情栏的官网按钮，也可点旁边的箭头查看本机支持的品牌 App、微信或复制店名选项。
- iOS 无法打开所选应用时，寻朵会打开同一家酒店的官网。也可以长按预订选择“打开门店网页”。[iOS 回调](https://developer.apple.com/documentation/uikit/uiapplication/open(_:options:completionhandler:))只能确认系统是否打开链接，无法读取第三方应用中显示的内容。
- 华住会按点击时的上海日期传入当晚入住、次日离店。亚朵微信和网页链接只传门店编号。请在官方渠道确认日期和房型，寻朵不会提交订单。

## 亚朵

亚朵 App 只使用启动链接。微信和网页使用同一门店编号，参数参照[亚朵官方门店跳转脚本](https://ack-frontend-oss.yaduo.com/static-all/client-hybrid-h5/prod/20261225023429/static/js/common.ce1cedab66.js)。

| 方式 | 路径与参数 |
| --- | --- |
| 微信小程序 | `weixin://dl/business/`，`appid=wx42c1491feb6d12a1`，`path=subpacks/NormalModule/HotelDetails/HotelDetails`，将 `chainId=5401012` 作为 `query` 的值编码一次。 |
| 亚朵 App | 先复制选中酒店的完整店名，再打开 `atourlife://`。不指定页面，不传店名、编号或日期参数。 |
| 官网 | [拉萨门店示例](https://mobile.yaduo.com/atour/hotel/detail?id=5401012)，按 `id` 访问。 |

[亚朵移动官网](https://ack-frontend-oss.yaduo.com/static-all/fe-wechat/prod/20261224173550/static/js/3.1eaed6a9de6a534683f2.js) 使用上述小程序 AppID，[亚朵活动页](https://ack-frontend-oss.yaduo.com/static-all/client-marketing-react/prod/20261224173609/static/js/6923.361b978a.chunk.js) 也使用相同的详情路径及门店编号。根据[微信明文 URL Scheme 说明](https://developers.weixin.qq.com/miniprogram/dev/framework/open-ability/url-scheme.html)，小程序运营方需要开启明文唤起，省略版本号时打开正式版。

此前应用内门店直达链接曾出现“网络连接失败”。新版仅唤起亚朵，启动后显示的页面由亚朵决定。若系统无法唤起亚朵，店名仍可粘贴使用。

## 华住会（含全季）

[华住会移动官网脚本](https://pro.huazhu.com/NewH5Resource/static/js/main.min.js?v=1786464077229) 使用 `hanting://Hotel/Detail`，传入 `hotelid`、`citysource`、`checkindate` 和 `checkoutdate`。[官方门店网页](https://hrewards.huazhu.com/hotel/detail?checkInDate=2026-12-27&checkOutDate=2026-12-28&hotelId=3130093) 按 `hotelId` 访问。两者均去掉应用内部的 `ji:` 前缀，保留前导零。

[华住会对接说明](https://docs.huazhu.com/b2b/api/h5/wechat/)给出小程序 AppID。门店脚本中的微信内路径为 `packages/booking/pages/hotel/detail/index`，传入 `hotelId`、`checkInDate`、`checkOutDate`、`dayCount`。整段查询串一次编码。商旅登录页不参与此流程。

## 其他集团

- 锦江荟按门店渠道编号构造 `project/hotel/views/detail/detail` 的 `innId`。希尔顿使用官方逐店链接，保留井号后的识别码，按引导页提示打开微信。
- 合作门店按渠道分别生成链接。例如“上海九亭虹桥国展希尔顿欢朋酒店”同时提供希尔顿与锦江入口，两边使用各自的编号。
- 首旅如家、东呈、洲际、万豪、雅高、温德姆以及缺少逐店微信入口的其他酒店，提供“复制店名并打开微信”和门店网页。用户需在对应小程序粘贴搜索。
- 小程序运营方的外部唤起设置与实际落点仍需逐一真机验证。即使系统成功打开微信，页面也可能没有跳到所选门店。此时可返回寻朵，改用对应门店网页。

## 核对记录

本地核对了 2,291 家亚朵旗下酒店和 4,055 家全季的各渠道链接编号。无登录状态下用 WebKit 打开了亚朵 5401012、200003 和全季 3130093 的门店网页。亚朵 5401012 在目录中名为“拉萨布达拉宫宗角禄康公园亚朵酒店”，官网显示“拉萨布达拉宫雪新村路亚朵酒店”，地址均为巴尔库南路 4 号。

在独立的 iPhone 15 Plus 模拟器中，用测试应用接收微信链接，核对拉萨门店编号。未安装微信时，从上海门店点击“微信小程序”，Safari 打开了文定路 199 号门店的房型页。

选择“嘉兴南湖世贸中心亚朵酒店”后，先复制地址，再点“打开亚朵 App”。模拟器中的测试应用收到 `atourlife://`，点粘贴后得到完整店名。尚未在真机亚朵 App 中验证启动后的页面和搜索结果。
