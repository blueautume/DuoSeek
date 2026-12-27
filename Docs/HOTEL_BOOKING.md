# 酒店详情与官方预订

2026-12-27 核对。iPhone 和 iPad 的酒店卡片按照内容高度展开。普通竖屏下保留上方地图，横屏或辅助功能大字下使用全高可滚动面板。

## 使用方式

- 点“亚朵预订”，核对弹窗里的店名，选择“微信小程序”“亚朵 App”或“打开门店网页”。取消会留在当前酒店。
- 点“华住会预订”优先打开华住会 App。Mac 两个品牌均使用官方门店网页。
- iOS 无法打开所选应用时，寻朵会打开同一家酒店的官网。若应用已打开却报错或只显示首页，返回寻朵，长按预订并选择“打开门店网页”。[iOS 回调](https://developer.apple.com/documentation/uikit/uiapplication/open(_:options:completionhandler:))只能确认系统是否打开了链接，无法读取第三方应用中显示的内容。
- App 链接按点击时的上海日期传入当晚入住、次日离店。亚朵微信和网页链接只传门店编号。请在官方渠道确认日期和房型，寻朵不会提交订单。

## 亚朵

[亚朵官方门店跳转脚本](https://ack-frontend-oss.yaduo.com/static-all/client-hybrid-h5/prod/20261225023429/static/js/common.ce1cedab66.js) 的 `jumpToHotelDetail` 分别给出了微信、iOS 和网页所用的门店参数。三种方式共用目录中的 `chainId`。

| 方式 | 路径与参数 |
| --- | --- |
| 微信小程序 | `weixin://dl/business/`，`appid=wx42c1491feb6d12a1`，`path=subpacks/NormalModule/HotelDetails/HotelDetails`，将 `chainId=5401012` 作为 `query` 的值编码一次。 |
| 亚朵 App | `atourlife://page/jumpToWhere`，`param` 为 `{"page":"hotelDetail","data":{"chainId":5401012,"beginDate":"2026-12-27","endDate":"2026-12-28"}}` 的标准 Base64，保留末尾的 `=` 填充。 |
| 官网 | [拉萨门店示例](https://mobile.yaduo.com/atour/hotel/detail?id=5401012)，按 `id` 访问。 |

[亚朵移动官网](https://ack-frontend-oss.yaduo.com/static-all/fe-wechat/prod/20261224173550/static/js/3.1eaed6a9de6a534683f2.js) 使用上述小程序 AppID，[亚朵活动页](https://ack-frontend-oss.yaduo.com/static-all/client-marketing-react/prod/20261224173609/static/js/6923.361b978a.chunk.js) 也使用相同的详情路径及门店编号。根据[微信明文 URL Scheme 说明](https://developers.weixin.qq.com/miniprogram/dev/framework/open-ability/url-scheme.html)，小程序运营方需要开启明文唤起，省略版本号时打开正式版。

旧版 `atourlife://hoteldetails` 曾在 iPhone 上唤起亚朵后显示“网络连接失败”。新版参照[亚朵酒店列表](https://ack-frontend-oss.yaduo.com/static-all/client-hybrid-react/prod/20261224192342/static/js/36.2792eac4.chunk.js) 的 `hotelDetail` 页面和[亚朵 iPhone 外部唤起逻辑](https://ack-frontend-oss.yaduo.com/static-all/client-hybrid-react/prod/20261224192342/static/js/main.71e1ef78.js) 的 `awakeApp` 组装参数，省去内部网页桥接使用的 `callId` 外层。尚未在真机确认微信或亚朵 App 最终显示的页面。

## 全季

[华住会移动官网脚本](https://pro.huazhu.com/NewH5Resource/static/js/main.min.js?v=1786464077229) 使用 `hanting://Hotel/Detail`，传入 `hotelid`、`citysource`、`checkindate` 和 `checkoutdate`。[官方门店网页](https://hrewards.huazhu.com/hotel/detail?checkInDate=2026-12-27&checkOutDate=2026-12-28&hotelId=3130093) 按 `hotelId` 访问。两者均去掉应用内部的 `ji:` 前缀，保留前导零。

## 核对记录

本地核对了 2,291 家亚朵旗下酒店和 4,055 家全季的各渠道链接编号。无登录状态下用 WebKit 打开了亚朵 5401012、200003 和全季 3130093 的门店网页。亚朵 5401012 在目录中名为“拉萨布达拉宫宗角禄康公园亚朵酒店”，官网显示“拉萨布达拉宫雪新村路亚朵酒店”，地址均为巴尔库南路 4 号。

在独立的 iPhone 15 Plus 模拟器中，用测试应用接收微信和亚朵链接，核对拉萨门店编号。未安装微信时，从上海门店点击“微信小程序”，Safari 打开了文定路 199 号门店的房型页。模拟器验证仅覆盖系统传递的链接和网页回退。
