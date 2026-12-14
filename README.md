# ChaoxingSignFaker for iOS

[![GitHub stars](https://img.shields.io/github/stars/whohhnb/ChaoxingSignFakeriOS?style=flat-square)](https://github.com/whohhnb/ChaoxingSignFakeriOS)
[![GitHub license](https://img.shields.io/github/license/whohhnb/ChaoxingSignFakeriOS?style=flat-square)](https://github.com/whohhnb/ChaoxingSignFakeriOS/blob/main/LICENSE)
![Platform](https://img.shields.io/badge/platform-iOS%2017%2B-lightgrey?style=flat-square)
![Swift](https://img.shields.io/badge/Swift-5.9%2B-orange?style=flat-square)

学习通签到工具「随地大小签」的 iOS 版，SwiftUI 写的。上游是 [aquamarine5/ChaoxingSignFaker](https://github.com/aquamarine5/ChaoxingSignFaker)，Android 那套 Kotlin + Compose。

这不是上游官方支持的平台，是我单独开的 iOS 仓库。登录、课程、五类签到、多账号、群聊、人脸、克隆会话都按 Android 版重写了，没引 CocoaPods 和跨平台 UI 框架。

> [!CAUTION]
> 项目是 AGPL-3.0。代码开放是让人看、让人提 PR 的，不是给换皮、改名、二次分发、拿去卖钱的。

> [!IMPORTANT]
> 只用于交流学习。拿它干违规的事，跟作者没关系。

## 使用

> [!NOTE]
> iOS 17 起，Xcode 16.4 以上。现在没上 App Store，也没发 TestFlight，得自己编译。

- 用 Xcode 打开 `ChaoxingSignFaker.xcodeproj`，真机记得选自己的 Team。
- 登录用自己的学习通账号。
- 模拟器没摄像头，扫码页可以手动输码；定位页直接点地图选点。

## 功能

- 一台设备登多个号，扫码、链接或手机号密码加人；每个账号独立设备码
- 随便定个位置完成位置签到
- 从相册选照片完成拍照签到，也支持点击签到
- 二维码签到，相机可以一直开着连续扫
- 手势签到、签到码签到（不破解手势码和签到码）
- 滑动验证码手动拖，拿到 `validate` 后重放
- 签到后的签退
- 从学习通群聊里找签到
- 人脸照片：从资料抓、本地上传、签到时随机复用；重复照片触发环境异常时自动换图重试
- 临时切到代签账号的克隆会话看课程
- 校园定制版
- iPad 双列课程、大字号、VoiceOver，手势可以输数字代替画
- 图片按显示尺寸解码，内存/磁盘两级缓存，设置页能清

## 开发

```bash
xcodebuild \
  -project ChaoxingSignFaker.xcodeproj \
  -scheme ChaoxingSignFaker \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  -configuration Debug \
  build
```

Keychain 要签名后的 App。Xcode 直接跑没问题；CI 里如果关了 `CODE_SIGNING_ALLOWED`，凭据会退回受保护文件。

协议回归不用真实账号：

```bash
./Tools/ProtocolHarness/run.sh
MOCK_CAPTCHA=1 ./Tools/ProtocolHarness/run.sh
```

本地 mock server 会把登录、课程、活动、五类签到、验证码、IM 群聊都跑一遍，细节在 [Tools/README.md](Tools/README.md)。其余接口和设计看 [docs](docs/)。

## 现在做到哪了

已经能用的：

- 登录、自动登录、会话过期重登、多学校切换
- 课程、活动、五类签到
- 多账号代签、二维码导入/分享、设备码重置
- 群聊签到、克隆会话
- 人脸照片和 `signToken`
- 二维码连续取景、过期自动重扫
- iPad 布局、手势数字输入

还没弄完的：

- Core ML 自动识别滑块验证码，现在只能手动拖
- App Intents / Universal Link、外部课程 Provider
- iPad 专属分栏，手势盘直接 VoiceOver 操作
- 真实账号的完整签到、真机定位/相册、真实群消息
- 旧版签到协议回归

真机扫码已经过了，真实账号的签到正在测。协议回归这边五类签到的普通/验证码模式都是 5/5，IM 群聊也跑通了。

## 踩过的坑

设备身份是编的。iOS 拿不到 `android_id`、MediaDrm 和 APK 签名，只能造一套持久化的假 Android 身份。学习通风控认不认，得真机试。

Cookie 没走 `HTTPCookieStorage`，按 Android 那套两层 CookieJar 重写的。登录、拉课程、preSign 都吃这个，别随手改。

课程封面、头像走统一的 `RemoteImage`：按显示尺寸乘屏幕倍率用 ImageIO 降采样，内存 `NSCache` 加磁盘 `Caches/RemoteImages`，同一个 URL 的请求会合并。图片默认直连，不默认走公共代理；ECH 在 App 层不可控，`wsrv` 这种公共镜像也不适合鉴权图片。

签到参数是先拼 URL query 再整体塞进 form body，`ext` 原样拼，`locationResult` 里还套一层 JSON 字符串。看着像 bug，其实是协议。

没接友盟、Sentry、排行榜，本地统计只存自己手机上。

分享二维码里带的是学习通加密后的密码，而且可逆。当面扫，别往群里扔。

代签链接现在仍是 `http://cdn.aquamarine5.fun/?...`：上游建议的 HTTPS 落地页 `cdn2.aquamarine5.fun` 根路径实测 404，`cdn.aquamarine5.fun` 的证书是自签，直接切会打断所有分享。导入解析已经支持 `#fragment` 优先、旧 Query 回退；等 HTTPS 落地页可用后链接会自动改用 `#`，密码不会再进 CDN 的 Query 日志。

人脸照片别老用同一张。学习通会按内容相似度判“环境异常”，现在触发后会自动裁剪、旋转、重新上传再试一次；自己多存几张更稳。

多账号一般不会触发“同一设备不允许重复签到”。服务端看的是签到表单里的 `deviceCode`，每个账号有自己的随机码，不是看手机本身。导入的分享链接如果 `dc` 相同，或者某个账号被服务端提示重复，签到时会重置当前账号的设备码再试一次；本地看到两个账号码一样也会自动换掉其中一个。

## 文档

- [迁移方案](docs/MIGRATION_PLAN.md)
- [接口契约](docs/API_CONTRACT.md)
- [功能对照](docs/PARITY_MATRIX.md)
- [架构决策](docs/DECISIONS.md)
- [测试计划](docs/QA_PLAN.md)

提 PR 前看 [CONTRIBUTING.md](CONTRIBUTING.md)。安全问题看 [SECURITY.md](SECURITY.md)，别在公开 Issue 里贴手机号、Cookie、二维码或人脸照片。

## 许可证

本项目是 [ChaoxingSignFaker](https://github.com/aquamarine5/ChaoxingSignFaker) 的衍生重写，AGPL-3.0。原项目版权归 @aquamarine5 / Brainspark 所有。

仅供交流学习，别拿去商用或干违规的事。
