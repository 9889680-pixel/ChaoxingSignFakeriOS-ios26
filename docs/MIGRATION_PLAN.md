# ChaoxingSignFaker iOS 原生重构方案

> 版本：1.0 · 2026-12-14
> 源项目：`aquamarine5/ChaoxingSignFaker`，commit `689e94c`，Android `1.20.0-stable-261120`（versionCode `1_2000_1120`）
> 目标：用 iOS 17+ / SwiftUI / Swift Concurrency 原生重写，保留签到协议与数据语义，替换全部 Android 专属实现。

---

## 0. 结论先行

本次交付不是一个「界面稿」，而是一个**可编译、可运行、已打通登录 → 课程 → 活动 → 五类签到 → 多账号 → 代签导入**的原生 iOS 工程，位于本仓库根目录：

- 56 个 Swift 源文件、约 10,000 行 Swift；`xcodebuild` Debug 与 Release（模拟器）均构建通过，模拟器构建为 ad-hoc 签名。
- 已实现 5 类签到的真实请求构造、结果判定、验证码回填、设备码冲突重试、会话过期重登。
- 已实现代签用户分享/导入/删除/设备码重置、人脸照片本地库、深链导入。
- 未实现：验证码本地识别模型、排行榜上传、自更新。

**完整对齐 Android 仍需 6–9 人周**，路线图见 §9。下面把「为什么这样拆、每个 Android 文件去了哪、哪些行为必须逐字复刻、哪些必须刻意改变」讲清楚。

---

## 1. 审计基线

### 1.1 代码规模

| 指标 | 数值 |
| --- | --- |
| Kotlin 源文件 | 243 个（含 2 个测试样板） |
| Kotlin 代码 | 31,729 行 |
| Compose 页面 | 15 个（14 个导航目的地 + 导入页） |
| 组件 | 40+ 个 |
| 持久化 | 单个 protobuf（`datastore.proto`，34 个根字段） |
| 签到引擎 | 1 个抽象基类 + 5 个实现 |
| 网络接口 | 约 40 个 URL |
| 第三方 SDK | OkHttp、Compose、Coil、Baidu Map/LBS、CameraX、ML Kit、Hyphenate IM、ONNX Runtime、Stackbricks、UMeng、Sentry、PatternLocker、ZXing |

### 1.2 四个子系统的审计结论

**网络层**

- 没有全局 OkHttpClient；按「主账号 / 代签账号 / 临时登录」分别构建，Cookie Jar 与 UA 都不同（`ChaoxingHttpClient.kt:220-282`、`ChaoxingHttpRequester.kt:222-338`）。
- Cookie 不是 RFC 6265：两层桶、按 name 合并、`/fanyalogin` 整体替换会话、`data-xxt` 规范化到 `mobilelearn`（`ChaoxingHttpCookieJar.kt:22-55`）。
- 所有现代签到都是「先拼 query，再全部搬进 form body」，并加 `X-Requested-With` 与 `Referer`（`ChaoxingSigner.kt:115-127`）。
- 主机路由 `mobilelearn ↔ data-xxt` + 覆盖 `Host`，失败回源（`ChaoxingSignRoute.kt:19-49`）。
- 设备信息是 RSA 分块加密的 22 字段 JSON（`ChaoxingDeviceInfoHelper.kt:39-230`）。

**签到层**

- `preSign` 后必须做 `analysis` + `analysis2` 两步握手，否则可能被风控（`ChaoxingSigner.kt:312-336`）。
- 签到结果是一组纯文本魔法字符串，不是 HTTP 状态码（`ChaoxingSigner.kt:422-467`）。
- 多账号是**顺序**队列，不是并发；间隔 200ms / 50ms（`ChaoxingSignHandler.kt:134-336`）。
- 验证码通过 `suspendCancellableCoroutine` 把 UI 结果回填到 signer；`signEnc2` 是跨请求可变状态。
- 二维码是持续扫描 + 账号队列 + 过期重试的复杂状态机（`QRCodeSignScreen.kt`）。
- 位置全程使用 BD-09，不做 GCJ-02 转换；抖动每次读取都重新采样。

**UI 层**

- 无 TopAppBar；底部三 Tab：签到 / 代签 / 设置；Welcome/Login 隐藏。
- 没有 ModalBottomSheet；扫码、相机、地图、人脸、手势都是页面内全屏覆盖层。
- Material You 动态色；大量硬编码强调色（`#FCC307`、`#10AEC2`、`#22A2C3` 等）。
- 773 处中文字符串散落在 Kotlin 中，没有本地化资源。

**存储层**

- 单个 protobuf 全量重写；解析失败直接清空为默认值（`DataStoreSerializer.kt:38-45`）——**这是必须避免的可靠性缺陷**。
- 密码只做学习通传输加密（可逆），与 Cookie 一起明文落盘；`allowBackup=true`。
- 人脸图片按手机号为 key 存 map，文件在 `files_dir/face_images`。
- 分享链接是完整凭据；无签名、无过期、无版本。

### 1.3 本次重构的「不移植」清单（有意为之）

| 不移植 | 原因 | 处理 |
| --- | --- | --- |
| 友盟统计、Sentry PII、频道校验杀进程 | 隐私与合规；iOS 不需要 | 完全移除 |
| Stackbricks 自更新 | iOS 分发模型不同 | App Store / TestFlight |
| 设置页秘钥命令 `ggg1215love` | 隐藏后门，可靠性/安全缺陷 | 不实现 |
| 导出 ContentProvider、`ACTION_OPEN_SIGN` | Android 组件模型 | 深链 + 未来的 App Intents |
| ONNX Runtime + captcha.ort | 无现成 iOS 二进制；需转换 | 手动滑块，M6 转 Core ML |
| Hyphenate IM SDK | Android-only 商业 SDK | M6 用 REST + 自写 protobuf |
| 百度地图/LBS | 闭源 Android SDK | MapKit + CoreLocation + 坐标系转换 |
| ZXing / ML Kit | 平台绑定 | AVFoundation |

---

## 2. 设计原则

1. **协议优先于 UI 复刻**：字段顺序、空字符串、`ext` 原样编码、`mockData` 嵌套、错误词表必须逐字保留；视觉可以重新设计。
2. **原生优先**：不引入跨平台框架、不桥接 Android 风格组件；用 SwiftUI、Observation、async/await、MapKit、AVFoundation、PhotosUI。
3. **默认无遥测**：不接第三方统计；本地计数只存本机；排行榜能力默认关闭。
4. **失败可恢复**：账号/会话损坏不能导致全部数据丢失；签到失败要能逐账号重试；不复制 Android 的「解析失败即清空」。
5. **状态显式化**：把 Android 的全局 `instance/cloneInstance/isAlwaysForceSign` 改成显式依赖；签到会话有明确状态机。
6. **安全边界**：凭据、Cookie、人脸照片属于高敏感数据；凭据在 Keychain，文件只存元数据，人脸照片文件保护 + 排除备份。
7. **可验证**：每个协议步骤都能在 mock server / 抓包对照下验证；不以「能跑」代替「协议正确」。

---

## 3. 目标架构

```text
┌───────────────────────────────────────────────────────────────┐
│ SwiftUI Views                                                  │
│ Welcome / Login / Courses / CourseDetail / 5 Sign Views /      │
│ OtherUsers / Settings / CaptchaSheet / QRScanner / FacePicker  │
└──────────────────────────────┬────────────────────────────────┘
                               │ @Environment(AppModel.self)
┌──────────────────────────────▼────────────────────────────────┐
│ @MainActor @Observable AppModel                                │
│ phase, session, courses, otherUsers, preferences, route, toast │
│ SignFlowModel（单次签到页）  SignSession（多账号顺序队列）       │
└──────────────────────────────┬────────────────────────────────┘
                               │ async/await
┌──────────────────────────────▼────────────────────────────────┐
│ Domain Services                                                │
│ AuthService / CourseService / ActivityService                  │
│ ChaoxingSigner（5 类）/ CaptchaService / FaceService           │
│ CloudService / OtherUserService / CoordinateConverter          │
└──────────────────────────────┬────────────────────────────────┘
                               │
┌──────────────────────────────▼────────────────────────────────┐
│ ChaoxingClient（账号身份 + 会话 + fid/deviceCode/UA）           │
│ actor HTTPClient（URLSession / 重定向 / Cookie / 超时）         │
│ CookieJar（复刻 Android 两层语义）                              │
└──────────────────────────────┬────────────────────────────────┘
                               │
┌──────────────────────────────▼────────────────────────────────┐
│ Persistence（Codable 文件）/ Keychain（凭据）/ 文件保护         │
└───────────────────────────────────────────────────────────────┘
```

### 3.1 并发模型

| 层 | 隔离 | 说明 |
| --- | --- | --- |
| UI / AppModel / SignSession | `@MainActor` | 所有可观察状态只在主线程变更 |
| HTTPClient | `actor` | 串行化 URLSession 调用与 Cookie 读写 |
| ChaoxingClient | `@unchecked Sendable` + `NSLock` | 只保护 `profile/fid/deviceCode/cloudToken` 四个标量 |
| 课程/活动拉取 | `TaskGroup` | 多课程并发；单课程失败不影响整体 |
| 多账号签到 | 顺序 `for` 循环 | 复刻 Android 行为，避免服务端风控与状态串扰 |
| 签到取消 | `Task` 取消 + continuation | 验证码/页面退出时 resume `nil`，避免挂起 |

### 3.2 导航

```text
TabView
├── 签到 (NavigationStack path: [Route])
│   ├── CourseList
│   ├── CourseDetail
│   ├── Location / Photo / QR / Gesture / Password
│   └── FavoriteLocations / FaceGallery
├── 代签 (NavigationStack)
└── 设置 (NavigationStack)
```

- `Route` 是 `Hashable` 枚举，目标页由 `navigationDestination` 统一分发。
- 扫码、相机、地图、人脸选择用 `fullScreenCover` / `sheet`，对应 Android 的页面内覆盖层。
- 深链 `cxsignfaker://import?...` 由 `.onOpenURL` 进入 `AppModel.handleImportURL`。

### 3.3 错误模型

`AppError` 统一承载：

- 登录/网络/HTTP/解析；
- 签到业务错误：`expired`、`alreadySigned`、`predictedAlreadySigned`、`noPermission`、`wrongPosition`、`deviceCodeDuplicated`、`qrExpired`、`signEnded`、`face`、`captcha`；
- UI 只消费 `LocalizedError.errorDescription`，不解析字符串。

与 Android 的差异：Android 用异常子类树（约 25 个），iOS 用单一枚举 + 关联值；行为映射见 `API_CONTRACT.md` §7。

---

## 4. Android → iOS 映射总表

### 4.1 平台能力

| Android | iOS | 说明 |
| --- | --- | --- |
| OkHttp + 自定义 CookieJar | `URLSession` + `CookieJar` + 手动重定向 | 不用 `HTTPCookieStorage`，保留 Android 两层语义 |
| OkHttp 拦截器 Host 路由 | 直接回源 | 风险 R2；M6 可加 Network.framework |
| Kotlin 协程 | Swift Concurrency | `async/await`、`TaskGroup`、`Task.sleep` |
| Compose | SwiftUI | 全部重写，不追求像素级 |
| Navigation Compose | `NavigationStack` + `Route` | 类型安全 |
| ViewModel/Compose State | `@Observable` + `@MainActor` | iOS 17 Observation |
| DataStore + protobuf | Codable JSON 文件 | 见 §6；有版本号与损坏备份 |
| Coil | `AsyncImage` | 课程封面/头像 |
| Baidu Map / LBS | MapKit + CoreLocation | BD-09 ↔ GCJ-02 ↔ WGS-84 |
| CameraX + ML Kit | AVFoundation `AVCaptureMetadataOutput` | 原生扫码 |
| ZXing 生成二维码 | CoreImage `CIQRCodeGenerator` | 分享二维码 |
| Photo Picker / MediaStore | PhotosUI `PhotosPicker` | 单选/多选 |
| PatternLockerView | SwiftUI `Canvas` + `DragGesture` | 自绘九宫格 |
| ONNX Runtime | 未移植（手动滑块） | M6 Core ML |
| Hyphenate IM | REST + 手写 protobuf 已实现 | 不引 SDK |
| Stackbricks | App Store / TestFlight | 无自更新 |
| UMeng / Sentry | 无 | 隐私优先 |
| SharedPreferences（项目禁用） | 文件存储，不用 UserDefaults | 遵守项目规范 |

### 4.2 代码文件对照

| Android | iOS | 状态 |
| --- | --- | --- |
| `MainActivity.kt`（导航/全局状态） | `App/ChaoxingSignFakerApp.swift`、`RootView.swift`、`MainTabView.swift`、`AppModel.swift` | ✅ |
| `api/ChaoxingHttpClient.kt` | `Core/Networking/AuthService.swift`、`ChaoxingClient.swift` | ✅ |
| `api/ChaoxingHttpRequester.kt` | `Core/Networking/ChaoxingClient.swift` | ✅ |
| `api/ChaoxingHttpRequesterPool.kt` | `AppModel.otherUserClients` 缓存 | ✅（简化） |
| `api/ChaoxingHttpCookieJar.kt` | `Core/Networking/CookieJar.swift` | ✅ |
| `api/ChaoxingDeviceInfoHelper.kt` | `Core/Device/*` | ✅（合成身份） |
| `api/ChaoxingCourseHelper.kt` | `Domain/Services/CourseService.swift` | ✅ |
| `api/ChaoxingActivityHelper.kt` | `Domain/Services/ActivityService.swift` | ✅ |
| `api/ChaoxingSignHelper.kt` | `Domain/Services/ChaoxingSigner.swift`（`SignHelper`） | ✅ |
| `api/ChaoxingSignRoute.kt` | 无（直接回源） | ⚠️ 有意简化 |
| `api/ChaoxingFaceHelper.kt` | `Domain/Services/FaceService.swift` | ✅（含 signToken） |
| `api/ChaoxingCloudDriveHelper.kt` | `Domain/Services/CloudService.swift` | ✅ |
| `api/ChaoxingOtherUserHelper.kt` | `Domain/Services/OtherUserService.swift` | ✅（核心路径） |
| `api/ChaoxingIMHelper.kt` | `IMService.swift` / `EasemobProto.swift` | ✅ REST + 手写 protobuf |
| `api/ChaoxingCaptchaPredictor.kt` | 无 | ⏳ M6（Core ML） |
| `signer/ChaoxingSigner.kt` | `ChaoxingSigner.swift`（基类 + 子类方法） | ✅ |
| `signer/ChaoxingSignHandler.kt` | `App/SignSession.swift` | ✅ |
| 5 个 Signer 子类 | `ChaoxingSigner` 扩展 | ✅ |
| `entity/*` | `Core/Models/Models.swift` | ✅ |
| `utilities/StoredData`、proto | `Core/Models/StoredModels.swift`、`Persistence.swift` | ✅（结构重设计） |
| `utilities/ChaoxingAnalyser.kt` | 仅本地计数 | ⏳ 远端上传 M7 |
| `screen/*` | `Features/*` | ✅ 核心页 + IM 群列表/详情 |
| `components/*` | `Features/Sign/*`、`DesignSystem/*` | ✅ 核心组件；部分复杂弹窗合并 |
| `ui/theme/*` | `DesignSystem/Theme.swift` | ✅ 重新设计 |
| `ImportOtherUserActivity` | `OtherUsersView` + `.onOpenURL` | ✅ |
| `ChaoxingExternalCourseProvider` | 无 | ⏳ App Intents M6 |

---

## 5. 协议复刻要点（最容易做错的 12 件事）

1. **`ext` 不编码**：`preSign` 的 form body 是 `ext=<原始 JSON>`，不是 `ext=<百分号编码>`（`ChaoxingSigner.kt:277-292`）。
2. **签到参数变 form**：所有 query 参数必须搬进 body，URL 上不留 query。
3. **`Referer` 是回源 preSign 全 URL**，不是固定字符串。
4. **`locationResult.mockData` 是嵌套字符串**，不是对象。
5. **`location` 与 `locationResult` 的差别**：前者无 mockData，后者有；二维码/密码/手势才带 `location`。
6. **位置抖动**：`latitude` 与 `locationResult` 里的经纬度不是同一组值；抖动在每次访问时重新采样。
7. **`enc2` 是跨请求状态**：`validate_xxx` 与 `checkFace_xxx` 都会写它，下一次请求必须带回。
8. **`validate` 是验证码 token**，不是布尔值；拿到后重放整个签到。
9. **`analysis` 两步不能省**，且第一步必须 2xx，第二步忽略响应。
10. **设备码冲突重试**：重新生成设备码后，用同一个 signer 再签一次。
11. **Cookie 按 name 合并**，`/fanyalogin` 整体替换会话；不要换成 RFC 6265 的 domain/path 匹配。
12. **旧版签到不发 `Referer` / `X-Requested-With`**，且位置签到是 POST 而不是 GET。

---

## 6. 数据与迁移

### 6.1 iOS 存储模型

`StoredData`（Codable，写入 `Application Support/ChaoxingSignFaker/store.json`）：

```text
version, agreeTerms
loginSession: StoredSession?
otherUsers: [StoredSession]
preferences: Preferences
installation: InstallationIdentity
favoriteLocations: [StoredLocation]
lastSignedLocation: StoredLocation?
faceConfigures: [phone: [FaceImage]]
analysis: AnalysisCounters
classSelectedLocations: [classId: StoredLocation]
analysisUUID
```

`StoredSession` 对应 proto 的 `ChaoxingLoginSession` / `ChaoxingOtherUserSession`：

- cookies（host/name/value）
- 加密密码
- name / uid / puid / configuredFid
- deviceCode / isNotRandomized / isDuplicatedBefore
- uniqueId / deviceModel
- isObsoleteSession / isEnhancedDeviceInformation

### 6.2 与 proto 的差异

| proto 字段 | iOS | 说明 |
| --- | --- | --- |
| `locations` | `favoriteLocations` | 只保留收藏点；不再保存临时点 |
| `preferClassId` | `classSelectedLocations` 的 key | 语义合并 |
| `classRememberedLocation` / `classSelectedLocation` | `classSelectedLocations` / `lastSignedLocation` | 去重 |
| `learntTooltips` | 未实现 | 首次提示用系统状态替代 |
| `tagsLibrary` / `tags` | 未实现 | 标签功能未移植 |
| 排行榜字段 | 仅本地计数 | 未上传 |
| `preferGroupId` / `imGroupClassIds` | 未实现 | M6 |
| `classSchedule` | 未实现 | 课程表推荐未移植 |
| `bypassBlockedChecking` | 未实现 | Android 后门相关，刻意移除 |

### 6.3 可靠性

- 解码使用容错策略：缺失字段取默认值；未知字段忽略。
- 解码失败时，把原文件重命名为 `store.corrupt-<timestamp>.json`，再返回空数据；**不静默覆盖**。
- 写入使用 `.atomic`，文件保护 `.complete`，目录与文件排除 iCloud 备份。
- 版本号 `version=1`；未来迁移按版本分支。
- 暂不支持直接导入 Android 的 `datastore.pb`。如需迁移，建议后续加一个「Android 数据导入」工具：手写 protobuf 解码 → 映射到 `StoredData`。

### 6.4 安全

现状：

- 加密密码与 Cookie 已迁移到 Keychain，使用 `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`，不同步；`store.json` 只保留账号元数据与配置，并用 Keychain 中的 256-bit 密钥 AES-GCM 加密。
- 启动时会把旧版文件里的凭据迁移到 Keychain，然后清空文件字段。
- 人脸照片在 `face_images`，使用同一 Keychain 密钥逐张 AES-GCM 加密；旧 JPEG 启动时迁移；文件保护 `.complete`，目录排除备份。
- 不写系统日志；错误信息不回显敏感参数。
- 分享 URL 仍是完整凭据（与 Android 相同），UI 明确警告。

后续：

- 可选 Face ID / Touch ID 解锁。
- 分享链接加版本号与 HMAC 签名，支持过期；服务端兼容期双读。
- 未签名构建（如 `CODE_SIGNING_ALLOWED=NO`）无法访问 Keychain；旧明文文件仍可读取，但不能写入新的加密 store，正式分发必须使用签名构建。

---

## 7. 平台差异与风险登记

| ID | 风险 | 等级 | 说明 | 缓解 | 退出条件 |
| --- | --- | --- | --- | --- | --- |
| R1 | 设备指纹合成被服务端识别 | **严重** | iOS 无法提供 Android ID / MediaDrm / 学习通 APK 签名；合成身份可能触发风控 | 稳定合成身份；保持 UA/字段完整；小范围真机验证；准备降级到官方 App | 10 个真实账号连续 7 天签到无「环境异常」 |
| R2 | 回源域名被网络封锁 | 高 | Android 通过 data-xxt + Host 绕过部分网络问题 | 先回源；失败可加 Network.framework 原始 HTTP；可配置 CDN 开关 | 目标网络下 preSign 成功率达 99% |
| R3 | 人脸 `signToken` | 中 | 已实现 RSA 公钥运算与 signToken；真实账号尚未回归 | 合成 RSA 密钥验证；真机带 `clientId` 账号回归 | 带 `clientId` 的账号人脸签到成功 |
| R4 | 验证码无本地识别 | 中 | 手动滑块可用但体验差、批量慢 | M6 Core ML 转换 + 阈值/NMS 复刻 | 自动通过率 ≥ Android 版 |
| R5 | 分享链接泄露 | 高 | URL 含可逆密码与设备身份 | 明示警告；分享页遮挡；M5 签名/过期 | 安全评审通过 |
| R6 | 凭据落盘 | 中 | 已迁移 Keychain；store 整包加密；未签名 CI 无法写入新 store | 正式构建使用签名；文件保护兜底；后续加生物识别 | 签名构建下无明文凭据 |
| R7 | App Store 审核 | 高 | 自动签到/保管第三方账号可能违反 5.2.1、2.5.2 或学习通 ToS | 优先 TestFlight/Ad Hoc；准备合规说明；必要时仅开源不分发 | 法务/审核结论 |
| R8 | AGPL 与 App Store 条款冲突 | 高 | AGPL §10 与 Apple DRM/使用限制存在已知张力 | 发布源码；法律意见；考虑非 App Store 分发 | 法务意见书 |
| R9 | IM protobuf 逆向失效 | 中 | Easemob 消息格式可能变 | 纯 REST；协议版本探测；失败降级为手动签到 | 群聊签到在真机可用 |
| R10 | 坐标系偏移 | 中 | BD-09 / GCJ-02 / WGS-84 转换误差 | 统一以 BD-09 存储；MapKit 显示用 GCJ-02；距离校验留余量 | 地图选点与教师端误差 < 20m |
| R11 | 会话过期/异地登录 | 中 | 学习通会踢下线 | 403 自动重登；代签账号标记过期；逐账号失败 | 重登成功率 ≥ 99% |
| R12 | 数据损坏 | 中 | JSON schema 演进 | 容错解码 + 损坏备份 + 原子写 | 升级不丢账号 |
| R13 | iOS 17 门槛 | 低 | Observation/MapReader 需要 17 | 文档注明；可降级改造 | 目标用户覆盖率可接受 |
| R14 | 模拟器无相机 | 低 | 无法端到端测扫码 | 手动输入兜底；真机测试 | 扫码真机通过 |

> R1、R7、R8 是「产品/法律」风险，不是工程能单独解决的。启动真机灰度前应先做决策。

---

## 8. 交付拆解与当前完成度

### 8.1 已完成（M0–M4）

| 里程碑 | 内容 | 证据 |
| --- | --- | --- |
| M0 工程底座 | Xcode 16 同步文件夹工程、Info.plist、Assets、AppIcon、设计系统、构建脚本 | `xcodebuild` 成功 |
| M1 认证 | 登录、AES、RSA 设备信息、用户信息、fid、自动登录、恢复、重新登录 | `AuthService.swift` |
| M2 课程/活动 | 课程列表、班级、活动列表、活动详情、多课程并发 | `CourseService/ActivityService` |
| M3 签到核心 | preSign、analysis、5 类 signer、结果词表、验证码、设备码重试、旧版分支 | `ChaoxingSigner.swift` |
| M4 多账号与代签 | 账号选择、顺序签到、逐账号状态、分享 QR、链接/扫码导入、删除、设备码重置 | `SignSession/OtherUserService` |
| M4.5 界面 | 欢迎/登录/课程/详情/5 个签到页/代签/设置/收藏/人脸库 | `Features/*` |

### 8.2 待完成（M5–M7）

| 里程碑 | 内容 | 预估 |
| --- | --- | --- |
| M5 生产加固 | iPad 专属布局、完整无障碍、真机矩阵（`signToken`、Keychain、基础限宽/重试、过期自动重扫、保持取景连续签到已完成） | 2–3 周 |
| M6 能力补齐 | Core ML 验证码、App Intents/Universal Link、课程表推荐（IM 群聊、克隆登录已完成） | 2–3 周 |
| M7 发布 | 真机矩阵、TestFlight、隐私清单、法务、AGPL 合规、监控（无 PII） | 2–3 周 |

> 估算基于单人全职；不含学习通接口再次变更导致的返工。

---

## 9. 质量保障

### 9.1 测试金字塔

| 层 | 内容 | 现状 |
| --- | --- | --- |
| 协议契约测试 | 用固定输入断言 URL / form 字段顺序 / 加密结果 / 错误映射 | 已用本地 harness 验证 AES、RSA、UA、Cookie、重定向；工具不入仓 |
| Mock Server | 登录/课程/活动/preSign/sign/验证码 全链路假响应 | 本地维护，不入仓 |
| 真机集成 | 位置、相机、相册、人脸、多账号 | 需要真实学习通测试账号 |
| 回归清单 | 见 `QA_PLAN.md` | 已列 |

> 本项目 AGENTS.md 要求「单元测试为空，请勿进行测试」指的是 Android 工程现状；iOS 若进入生产，应补协议级测试，不能只靠手测。

### 9.2 关键验收

- 同一账号连续 7 天位置签到成功，服务端无「环境异常」。
- 5 类签到各 10 次成功；验证码取消/失败可恢复。
- 3 个代签账号 + 自己顺序签到，失败账号可单独重试。
- 断网/超时/403/会话过期都有可读提示，不崩溃。
- 杀进程后账号、Token、收藏、人脸仍在。
- 分享链接在新设备导入成功，设备码一致。
- 扫码页在无相机/无权限时给出可操作提示。

---

## 10. 发布与合规

### 10.1 分发建议

1. **TestFlight / Ad Hoc 优先**：便于快速迭代，规避 App Store 对「自动签到」类工具的审核不确定性。
2. 若要上 App Store：
   - 明确「用户自己的账号、用户主动操作」；
   - 不宣传「代签」「破解」「刷签到」；
   - 提供隐私政策与账号删除；
   - 准备审核说明，解释不使用私有 API、不绕过付费。
3. AGPL：发布二进制时同时提供完整对应源码；不得附加与 AGPL 冲突的限制。App Store 的 DRM/使用限制与 AGPL 的兼容性需法务确认。
4. 隐私清单（PrivacyInfo.xcprivacy）：本版本不访问 Required Reason API 中的 UserDefaults/定位无关项；提交前用 Xcode 的隐私报告复核。

### 10.2 安全运营

- 不收集手机号、姓名、Cookie、签到内容。
- 崩溃日志若接入，必须脱敏（无 URL 参数、无 Cookie、无密码）。
- 分享链接泄露时，指导用户修改学习通密码（会话失效）。

---

## 11. 验收清单（Definition of Done）

- [x] `xcodebuild` Debug 成功，无编译错误。
- [x] 主流程页面可在模拟器打开（欢迎 → 登录页 → 课程 → 签到页 → 代签 → 设置）。
- [x] 核心协议请求构造与 Android 对齐（字段、顺序、编码、Cookie）。
- [x] 五类签到均有 UI 与 signer 实现。
- [x] 验证码可手动完成并回填 `validate`。
- [x] 代签导入/分享/删除/重置设备码可用。
- [x] 数据文件保护、排除备份、损坏备份。
- [x] 深链导入。
- [ ] 真实账号端到端验证（需测试账号）。
- [x] 人脸 `signToken`（合成 RSA 密钥验证）。
- [x] IM 群聊（REST + protobuf）。
- [x] 克隆登录（内存会话，退出恢复）。
- [x] Keychain 迁移（签名构建验证）。
- [ ] 真实账号带 `clientId` 的人脸签到。
- [ ] 真机相机/定位矩阵（M7）。
- [ ] 法务/分发结论（M7）。

---

## 12. 附录

### 12.1 文档索引

- `API_CONTRACT.md`：接口、字段、错误词表、常量。
- `PARITY_MATRIX.md`：Android 页面/组件/功能逐项状态。
- `DECISIONS.md`：15 条架构决策与取舍。
- `QA_PLAN.md`：手工用例、mock server、发布检查。

### 12.2 关键源文件

```text
ChaoxingSignFaker/
├── App/AppModel.swift          全局状态与业务入口
├── App/SignSession.swift       多账号顺序签到状态机
├── Features/Sign/SignFlowModel.swift  单页签到预检/账号/人脸
├── Domain/Services/ChaoxingSigner.swift  协议核心
├── Core/Crypto/BigUInt.swift             RSA 公钥运算
├── Core/Persistence/KeychainStore.swift  Keychain 凭据
├── Core/Networking/CookieJar.swift       Android 语义复刻
├── Core/Networking/HTTPClient.swift      重定向/Cookie/超时
├── Core/Device/DeviceInfoBuilder.swift   合成设备身份
└── Core/Persistence/Persistence.swift    可靠存储
```

### 12.3 Android 审计引用

- 网络/登录/设备：`api/ChaoxingHttpClient.kt`、`ChaoxingHttpRequester.kt`、`ChaoxingHttpCookieJar.kt`、`ChaoxingDeviceInfoHelper.kt`
- 签到：`signer/ChaoxingSigner.kt`、5 个子类、`signer/ChaoxingSignHandler.kt`
- 页面：`screen/*.kt`、`components/*.kt`
- 存储：`utilities/DataStoreSerializer.kt`、`app/src/main/proto/datastore.proto`
- 代签：`api/ChaoxingOtherUserHelper.kt`、`ImportOtherUserActivity.kt`
- IM：`api/ChaoxingIMHelper.kt`
- 统计：`utilities/ChaoxingAnalyser.kt`
