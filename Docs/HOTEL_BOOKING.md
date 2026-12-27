# 酒店详情与官方预订

2026-12-27 核对。iPhone 和 iPad 的酒店卡片按照内容高度展开。普通竖屏下保留上方地图，横屏或辅助功能大字下使用全高可滚动面板。点击预订优先尝试品牌 App，长按预订选择“打开门店网页”可直接访问同一家店的官网。Mac 使用官方门店网页。

## 跳转与回退

| 品牌 | iOS 优先尝试 | 系统打不开时 |
| --- | --- | --- |
| 亚朵旗下酒店 | `atourlife://hoteldetails`，`param` 为包含数字 `chainId`、`checkInDate` 和 `checkOutDate` 的 JSON 经 Base64 编码后的值 | [亚朵官方门店页示例](https://mobile.yaduo.com/atour/hotel/detail?id=5401012)，按 `id` 访问 |
| 全季 | `hanting://Hotel/Detail`，传入 `hotelid`、`citysource`、`checkindate` 和 `checkoutdate` | [华住会官方门店页示例](https://hrewards.huazhu.com/hotel/detail?checkInDate=2026-12-27&checkOutDate=2026-12-28&hotelId=3130093)，按 `hotelId` 访问 |

- 使用点击时的上海当地日期，预填当晚入住、次日离店。用户在官方渠道确认日期和房型。寻朵不会提交订单。华住会编号去掉应用内部的 `ji:` 前缀，保留前导零。
- [亚朵移动官网应用跳转逻辑](https://ack-frontend-oss.yaduo.com/static-all/fe-wechat/prod/20261224173550/static/js/3.1eaed6a9de6a534683f2.js) 和 [华住会移动官网脚本](https://pro.huazhu.com/NewH5Resource/static/js/main.min.js?v=1786464077229) 提供了路由依据。品牌方可能在新版 App 改变路由或限制外部调用。iOS [打开链接的回调](https://developer.apple.com/documentation/uikit/uiapplication/open(_:options:completionhandler:)) 只能确认系统是否接收请求，无法确认第三方 App 最终显示哪一页。若 App 只打开了首页，可回到寻朵长按预订使用网页。
- [亚朵列表](https://ack-frontend-oss.yaduo.com/static-all/fe-wechat/prod/20261224173550/static/js/26.f157a9d3f073ff32f2d7.js) 和[华住会列表](https://hrewards.huazhu.com/static/js/6.65759092.chunk.js) 按门店编号构造网页地址。已用无登录状态的 WebKit 打开亚朵 5401012、200003 和全季 3130093，核对酒店名称及地址。亚朵 5401012 在本地快照名为“拉萨布达拉宫宗角禄康公园亚朵酒店”，官网显示“拉萨布达拉宫雪新村路亚朵酒店”，地址均为巴尔库南路 4 号。没有在用户手机上测试第三方 App 的落地页。

## 微信小程序

[亚朵官方页面](https://ack-frontend-oss.yaduo.com/static-all/client-marketing-react/prod/20261224173609/static/js/6923.361b978a.chunk.js)使用按门店生成的短链。华住会官网的部分跳转在小程序内通过 `wx.miniProgram.navigateTo` 执行。目前没有可验证的外部微信门店直达链接，因此应用不展示微信选项。

如需进一步接入，可核实品牌小程序是否已按[微信明文 URL Scheme 说明](https://developers.weixin.qq.com/miniprogram/dev/framework/open-ability/url-scheme.html)开启外部跳转并提供可用路径，或按[微信开放平台的移动应用接入说明](https://developers.weixin.qq.com/doc/oplatform/Mobile_App/Launching_a_Mini_Program/Launching_a_Mini_Program.html)配置寻朵的移动应用身份及 OpenSDK，再逐品牌验证门店落地页。
