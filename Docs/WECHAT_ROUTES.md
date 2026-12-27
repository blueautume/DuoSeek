# 寻朵的微信小程序接入核对

2026-12-28 核对，适用于寻朵 iOS 1.2（12）。本次安装没有修改预订逻辑。亚朵、华住、锦江已有微信链接，希尔顿有逐店引导页。其他六个集团仍可复制店名进入微信搜索，也可以打开对应门店网页。详见[当前预订方式](HOTEL_BOOKING.md)。

## 建议先验证首旅如家

1. 确认微信开放平台里是否已有与 `com.lihao.AtourMap` 对应、通过审核的寻朵移动应用。当前工程没有接入微信 OpenSDK，也没配置寻朵的微信 AppID 和 Universal Links。微信对[应用拉起小程序](https://developers.weixin.qq.com/doc/oplatform/Mobile_App/Launching_a_Mini_Program/Launching_a_Mini_Program.html)的说明允许已认证账号的已审核应用跳转合法小程序，未上架应用有每天 100 次的调试限制。
2. 按[微信 iOS 接入指南](https://developers.weixin.qq.com/doc/oplatform/Mobile_App/Access_Guide/iOS.html)配置寻朵自己的 AppID、URL Types 和 Universal Links。域名需要能托管 Apple 的站点关联文件，工程需启用 Associated Domains。先用微信 SDK 自检验证双向唤起。
3. 按[微信 iOS 示例](https://developers.weixin.qq.com/doc/oplatform/Mobile_App/Launching_a_Mini_Program/iOS_Development_example.html)，用 `WXLaunchMiniProgramReq` 的 `userName` 传首旅小程序原始 ID `gh_64fc88490988`，先不填 `path`，在已安装微信的 iPhone 上核对打开的主体和首页。首页入口要明确标为“复制店名并打开小程序”，保留单店网页。
4. 获取两个不同门店的实际小程序详情路径，比较页面、编号和必需参数。再用第三家独立门店验证，确认店名和地址都一致后，才按该集团的渠道编号生成单店链接。不要把活动、会员登录或支付页面当作酒店详情。

## 六个集团的证据和样本

表内编号来自应用的网页预订渠道，供比对使用。微信可能使用不同的编号体系。编号必须按字符串处理，尤其注意前导零与字母。

| 集团 | 本次核对结果 | 可在寻朵与官方小程序中对照的两家酒店 |
| --- | --- | --- |
| 首旅如家 | [首旅微信站](https://wx.bthhotels.com/)的开放标签给出 `gh_64fc88490988` 和首页 `pages/index/index.html`。缺单店页面。 | 如家·neo 上海火车站店 `021016`、上海松江站店 `0210Y4` |
| 雅高 | [雅高心悦界活动一](https://www.flyert.com.cn/forum.php?extra=page%3D1&mod=viewthread&tid=4887327)和[活动二](https://www.flyert.com.cn/forum.php?mod=viewthread&tid=4872018)的跳转记录指向 `gh_a78ef12d1960`。此为第三方线索，需先核对主体。链接中的 `scene` 属于活动。 | 上海建滔诺富特酒店 `9229`、上海中星雅高铂尔曼酒店 `7564`，后者选择雅高渠道 |
| 东呈 | [移动门店页](https://mhotel.dossen.com/detail?hotelId=0021027)使用网页参数 `hotelId`。尚未确认微信路径。[官网](https://www.dossen.com/)列有合作联系邮箱。 | 宜尚酒店上海徐汇柳州路店 `2021012`、上海虹桥火车站店 `0021027` |
| 洲际 | [洲际会员条款](https://www.ihg.com.cn/content/cn/zh/customer-care/member-tc/2nd-page)提到预订小程序。[单店页面](https://www.ihg.com.cn/holidayinnexpress/hotels/cn/zh/shanghai/shgpj/hoteldetail)未找到可复用微信参数。 | 上海共康智选假日酒店 `SHASG`、上海古北智选假日酒店 `SHAGU` |
| 万豪 | [会员日页面](https://www.marriott.com.cn/campaigns/membersday.mi)有活动入口。[2021 年已过期活动](https://www.flyert.com.cn/portal.php?aid=457350&mod=view)出现过 `gh_c0b387f29949`，路径为活动页。尚未确认与当前预订小程序相同，暂不采用。 | 上海明天广场 JW 万豪酒店 `SHAJW`、Shanghai Marriott Hotel Parkview `SHAMP` |
| 温德姆 | [温德姆活动条款](https://www.wyndhamhotels.com/zh-cn/legal/year-end-savings-with-wyndham-terms)确认预订小程序名称。酒店商城与客房预订的用途不同，尚缺单店路径。 | 上海浦东 Wyndham 酒店 `55247`、上海南 Wyndham `57967` |

## 获取单店路径的两种办法

- 如有公众号编辑权限，可在后台插入小程序时查找目标小程序，使用“获取更多页面路径”按提示临时授权，在手机打开目标酒店详情，复制页面路径。具体入口以当前后台为准，参考[图文操作说明](https://help.fxiaoke.com/ba7e/5d0f/46e1/4726)。只记录不含个人信息的页面名、酒店编号字段和公开参数，排除登录凭证、会员标识和一次性票据。
- 也可以请酒店方提供已发布详情页的示例路径，或直接提供[微信 URL Link](https://developers.weixin.qq.com/miniprogram/dev/framework/open-ability/url-link.html)。如采用[明文 URL Scheme](https://developers.weixin.qq.com/miniprogram/dev/framework/open-ability/url-scheme.html)，目标小程序需开启外部唤起，并使用其小程序 AppID、已发布的路径和单独编码的查询参数。不能把 `gh_` 原始 ID 填到 `appid` 字段。

## 真机验收

分别测试微信已登录、需登录、未安装和取消跳转。登录后要重新核对落点。系统接收了跳转请求只能证明链接已交给应用处理。最终以小程序中显示的门店名称、地址和渠道为准。未命中时允许返回寻朵打开该店网页，不自动下单。
