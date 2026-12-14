# ChaoxingSignFaker for iOS

学习通签到工具「随地大小签」的 iOS 版，使用 SwiftUI 和 Swift Concurrency 编写。上游是 [aquamarine5/ChaoxingSignFaker](https://github.com/aquamarine5/ChaoxingSignFaker)，Android / Kotlin / Compose 项目，AGPL-3.0。

核心签到链路已经按 Android 版重写：登录、课程与活动、位置/拍照/二维码/手势/签到码五类签到、多账号代签、代签导入都能走通。Debug 和 Release 在模拟器上可以构建，工程不依赖 CocoaPods、SPM 运行时库或跨平台 UI 框架。

需要说明的是，目前还没有用真实学习通账号跑过端到端。协议是从 Android 源码和接口行为整理的，真机上的相机、定位、多账号连续签到以及服务端风控都还需要验证。

## 已经实现

- 登录、自动登录、会话过期重登，支持多学校单位切换
- 课程列表、课程详情、签到活动列表
- 位置签到：地图选点、当前定位、范围圈、距离提示、收藏位置
- 拍照和点击签到：相册选图、随机裁剪和轻微旋转、云盘上传
- 二维码签到：相机扫码、`SIGNIN:` / URL 解析、过期轮询，过期后可自动重扫；支持保持取景连续签到
- 手势签到：九宫格绘制、服务端校验、自动获取图案、旧版绕过
- 签到码签到：数字键盘、自动校验、旧版兼容
- 多账号顺序签到，每个账号单独显示成功、失败或过期，失败可单独重试
- 滑动验证码：手动拖动、刷新、拿到 `validate` 后重放签到
- 代签用户：生成二维码、扫码或链接导入、删除、重置设备码
- 人脸照片：保存、上传、从学习通资料获取、签到时复用，最多五张
- 人脸 `signToken`：解析 `clientId` 的 RSA 公钥运算并生成 `signToken`，合成密钥验证通过
- 设置：自定义 UA 和包名、跳过签到前检查、收藏位置、本地统计
- iPad 内容限宽 / 课程双列、基础 Dynamic Type、VoiceOver 标签与手势数字输入替代
- 深链 `cxsignfaker://import`

## 还没做

- 群聊 / IM 签到。Android 版通过 Easemob 的 REST 接口和 protobuf 解析群消息，iOS 还没接。
- 验证码自动识别。Android 用 ONNX 模型预测滑块位置，iOS 目前只有手动滑块。
- 克隆登录。Android 版把代签用户的会话放在内存里，退出即失效；iOS 没有做。
- 排行榜上传和应用自更新。iOS 版不连接远端统计，更新走 App Store 或 TestFlight。
- Android 的 CDN + Host 覆盖路由。iOS 直接访问 `mobilelearn.chaoxing.com`，极端网络下可能不如 Android 稳。
- iPad 专属分栏/多任务布局，以及完整 VoiceOver（手势盘仍需可见操作）。

## 界面

| 欢迎 | 登录 | 签到 |
| --- | --- | --- |
| ![欢迎](docs/screenshots/welcome.jpg) | ![登录](docs/screenshots/login.jpg) | ![主界面](docs/screenshots/main.jpg) |

| 位置签到 | 代签 | 设置 |
| --- | --- | --- |
| ![位置签到](docs/screenshots/location.jpg) | ![代签](docs/screenshots/other-users.jpg) | ![设置](docs/screenshots/settings.jpg) |

| iPad |
| --- |
| ![iPad](docs/screenshots/ipad.jpg) |

截图来自 DEBUG 演示数据。

## 构建

需要 macOS、Xcode 16.4 或更新版本，最低 iOS 17。真机运行要在 Xcode 里设置 Development Team，模拟器不需要。

```bash
xcodebuild \
  -project ChaoxingSignFaker.xcodeproj \
  -scheme ChaoxingSignFaker \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  -configuration Debug \
  build
```

也可以直接打开工程：

```bash
open ChaoxingSignFaker.xcodeproj
```

模拟器没有摄像头和真实定位。扫码页右上角可以用键盘手动输入二维码内容，位置页可以直接点地图选点。

Keychain 需要签名后的 App。Xcode 直接 Run 或上面的模拟器构建会做 ad-hoc 签名；如果显式设置 `CODE_SIGNING_ALLOWED=NO` 跑 CI，Keychain 不可用，凭据会回退到受保护文件。

## 演示模式

不登录学习通也能看界面。DEBUG 构建支持启动参数：

```bash
xcrun simctl launch booted org.aquamarine5.brainspark.chaoxingsignfaker.ios --ui-demo
```

可以叠加 `--tab-other`、`--tab-settings`，或者用 `--screen-course`、`--screen-location`、`--screen-password`、`--screen-photo`、`--screen-gesture`、`--screen-qr` 直接打开某个页面。

演示数据只在 `#if DEBUG` 分支里，Release 不会带上；演示模式不会写入正式存储或 Keychain。登录页也有「浏览演示界面」按钮，效果相同。演示模式下扫描测试二维码会直接进入演示的二维码签到页，方便真机验收相机与 UI。

## 代码结构

```text
.
├── ChaoxingSignFaker.xcodeproj
├── Config/Info.plist
├── ChaoxingSignFaker/
│   ├── App/                 入口、AppModel、路由、SignSession
│   ├── Core/
│   │   ├── Crypto/          AES / RSA / MD5 / SHA256 / DES
│   │   ├── Device/          客户端身份、设备信息、UA、机型库
│   │   ├── Location/        BD-09 / GCJ-02 / WGS-84、定位
│   │   ├── Models/          领域模型、持久化模型
│   │   ├── Networking/      URLSession、CookieJar、登录、用户信息
│   │   ├── Persistence/     文件存储
│   │   └── Support/         JSON、表单编码、错误模型
│   ├── Domain/Services/     课程、活动、五类签到、验证码、人脸、云盘、代签
│   ├── Features/            SwiftUI 页面
│   ├── DesignSystem/        主题、组件、格式化
│   └── Resources/           Assets、AppIcon、PrivacyInfo
└── docs/
```

## 几个实现细节

Cookie 没有用 `HTTPCookieStorage`。Android 的 CookieJar 是两层：登录会话一份，按 host 一份，按 name 合并；`/fanyalogin` 会整体替换会话，`data-xxt` 会被当成 `mobilelearn`。iOS 照这个语义重写，否则登录后拉课程、preSign 都可能 403。

现代签到的参数是先拼成 URL query，再整体搬进 form body，URL 上不留参数，`Referer` 用回源的 preSign 地址。`ext` 是原样拼接的，`locationResult` 里的 `mockData` 是一段嵌套 JSON 字符串。这些看起来像 bug 的地方都是协议的一部分。

多账号是顺序执行的，账号之间留 200ms 左右。Android 这么写是为了避免服务端风控和设备码冲突，iOS 没有改成并发。

设备身份是合成的。iOS 拿不到 `android_id`、MediaDrm 和 APK 签名，只能用一组持久化的假 Android 身份。这是这个项目最大的兼容性风险，真机验证时要重点看会不会提示“签到环境异常”。

没有接友盟、Sentry 或排行榜。本地签到次数只存在本机。

## 协议回归

仓库里带了本地 mock server 和一个协议 harness，不依赖学习通账号：

```bash
./Tools/ProtocolHarness/run.sh
MOCK_CAPTCHA=1 ./Tools/ProtocolHarness/run.sh
```

它会走真实的 `AuthService`、`CourseService`、`ActivityService`、`ChaoxingSigner`、`CaptchaService`，覆盖登录、课程、活动、五类签到和验证码回填。mock server 会校验签到请求的关键字段。说明见 [Tools/README.md](Tools/README.md)。

## 数据

会话、Cookie 和加密后的密码在 `Application Support/ChaoxingSignFaker/store.json`，人脸照片在同目录的 `face_images`。文件设置了 `.complete` 保护，并且排除 iCloud 备份。业务数据没有写 `UserDefaults`。

密码是学习通自己的传输加密，不是不可逆哈希；分享二维码里带的就是这段密码。请当面分享，不要发到群里。

加密密码和 Cookie 存在 Keychain，`store.json` 只保留账号元数据和配置。第一次启动会把旧文件里的凭据迁移到 Keychain，然后清空文件字段。

## 风险

设备身份可能被学习通风控识别。这是产品层面的问题，不是改几行代码能解决的。

CDN 路由没有复刻，部分网络下可能连不上，必要时得用 Network.framework 写原始 HTTP 传输。

App Store 审核和 AGPL 许可证都有不确定性。真要分发，建议先走 TestFlight，并找法务确认。

## 验证情况

已经验证的：Debug / Release 构建；AES-CBC、RSA、UA、设备信息 JSON；Store 编解码和损坏备份；Keychain 迁移和签名构建；用合成 RSA 密钥验证 `clientId` 解密与 `signToken`；二维码解析、`location` JSON；本地 mock server 的 302 Set-Cookie 和重定向；模拟器逐页看过，iPhone 与 iPad 均跑过演示数据；iPhone 12 Pro 真机相机扫码测试通过；本地 mock server 协议 harness 五类签到与验证码模式均 5/5 通过。

没有验证的：真实账号的完整签到、真机定位 / 相册、多账号连续签到、连续扫码的长时间取景与二维码刷新、真实账号带 `clientId` 的人脸签到、IM。

## 后面

先补连续扫码、iPad / 无障碍和真机适配，再做 IM 群聊、Core ML 验证码和克隆登录，最后处理 TestFlight 和合规。具体拆分在 [docs/MIGRATION_PLAN.md](docs/MIGRATION_PLAN.md)。

## 文档

- [迁移方案](docs/MIGRATION_PLAN.md)
- [接口契约](docs/API_CONTRACT.md)
- [功能对照](docs/PARITY_MATRIX.md)
- [架构决策](docs/DECISIONS.md)
- [测试计划](docs/QA_PLAN.md)

贡献前看 [CONTRIBUTING.md](CONTRIBUTING.md)。安全问题看 [SECURITY.md](SECURITY.md)，不要在公开 Issue 里贴手机号、Cookie、二维码或人脸照片。

## 许可证

本项目是 [ChaoxingSignFaker](https://github.com/aquamarine5/ChaoxingSignFaker) 的衍生重写，遵循 AGPL-3.0。原项目版权归 @aquamarine5 / Brainspark 所有。

仅供交流学习，不要用于商业用途或违规行为。
