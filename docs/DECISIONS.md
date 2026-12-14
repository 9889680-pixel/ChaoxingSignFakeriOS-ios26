# 架构决策记录（ADR）

每一条决策都记录「背景 → 决策 → 后果」，便于后续维护者理解为什么与 Android 不同。

---

## ADR-001 使用 iOS 17+ / SwiftUI / Observation

**背景**：Android 使用 Compose + Kotlin 协程；iOS 需要原生、可维护、少依赖的 UI 与状态方案。

**决策**：

- SwiftUI 声明式 UI。
- iOS 17 的 `@Observable` + `@MainActor` 作为状态容器（`AppModel`、`SignFlowModel`、`SignSession`）。
- 不引入 TCA、RxSwift、Combine 视图模型层。
- `SWIFT_VERSION=5.0`、`SWIFT_STRICT_CONCURRENCY=minimal`，先保证工程可控，再逐步收紧。

**后果**：

- 代码量小、可读性高；`@Observable` 细粒度刷新。
- 最低支持 iOS 17；iOS 16 及以下无法安装。
- 未来若要 Swift 6 严格并发，需要给 `ChaoxingClient` 等 `@unchecked Sendable` 类型补审计。

---

## ADR-002 URLSession + 自研 CookieJar，不用 HTTPCookieStorage

**背景**：Android 的 Cookie 语义不是 RFC 6265：两层桶、按 name 合并、`/fanyalogin` 整体替换、`data-xxt` 规范化。系统 `HTTPCookieStorage` 会按 domain/path/expiry 匹配，行为不一致，且无法按账号隔离。

**决策**：

- `URLSessionConfiguration.ephemeral`，关闭自动 Cookie（`httpShouldSetCookies=false`、`httpCookieStorage=nil`、`httpCookieAcceptPolicy=.never`）。
- 自研 `CookieJar`，逐字复刻 Android 的两层语义。
- 手动跟随重定向（delegate 返回 `nil`），每一跳都捕获 `Set-Cookie` 并转发 Cookie；302 POST 转 GET。

**后果**：

- Cookie 行为与 Android 一致；多账号天然隔离。
- 需要自己处理 301/302/303/307/308、相对 Location、Cookie 合并。
- 已用本地 mock server 验证：302 Set-Cookie、Cookie 回传、POST→GET。

---

## ADR-003 不做 Host 头覆盖，直接回源

**背景**：Android `ChaoxingSignRoute` 把 `mobilelearn` 改写到 `data-xxt` 并覆盖 `Host`，失败回源。URLSession 对 `Host` 等保留头的控制不可靠；强行设置可能被忽略或产生重复头。

**决策**：

- iOS 直接请求 `https://mobilelearn.chaoxing.com/...`（Android 的回源路径）。
- 保留 `preSign` 回源 URL 作为 `Referer`。
- 把「CDN 路由」记为风险 R2；若目标网络回源失败，在 `HTTPClient` 之下增加 Network.framework 原始 HTTP/1.1 传输层，而不是在 URLSession 上硬改 Host。

**后果**：

- 行为可预测、无隐藏失败；大多数网络下可用。
- 失去 Android 的 CDN 加速/抗封锁能力；极端网络下可能不可用。
- 不需要引入第三方网络库。

---

## ADR-004 持久化合成 Android 设备身份

**背景**：学习通 Android 客户端会采集 `android_id`、MediaDrm、APK 签名、OAID 等；iOS 无法产生真实值。直接用 iOS 标识会暴露平台差异，可能导致「签到环境异常」。

**决策**：

- 生成并持久化一组**稳定的合成 Android 身份**（`InstallationIdentity`）：android_id、mediaDrmId、fingerprint、brand/board/hardware、osVersion、buildID、cpuABI。
- 设备信息 JSON、UA、`deviceUniqueId` 全部基于该身份推导。
- 每个代签账号拥有自己的 `uniqueId` / `deviceModel` / `deviceCode`，与 Android 的「统一设备码」语义保持一致。
- 该身份不随安装重启变化，避免触发「更换设备」风控。

**后果**：

- 最大程度保持协议一致性；同一账号的设备码稳定。
- 这是**合规与风控上的高风险决策**：它本质上是伪装客户端。产品上线前需明确授权与用户告知。
- 若服务端升级校验（例如要求真实 APK 签名/Play Integrity），该方案会失效，需要重新评估。

---

## ADR-005 不移植 ONNX 验证码模型，先手动滑块

**背景**：Android 使用 `captcha.ort`（ONNX Runtime Android AAR，640×640 YOLO 头）预测缺口 x。iOS 没有现成可用的同一 AAR；ONNX Runtime iOS 需要额外二进制与签名，Core ML 需要模型转换。

**决策**：

- 第一阶段完整实现「取图 → 手动拖动 → `textClickArr` 校验 → `validate` → 重放签到」。
- UI 明确提示「当前版本未内置自动识别」。
- M6 再把模型转 Core ML，复刻预处理（方形 padding、640 缩放、RGB planar、score 0.25、NMS 0.45、`x = best.x * len / 640 - 4 + 0.5`）。

**后果**：

- 功能完整、无额外依赖；批量签到效率低于 Android。
- 自动识别是纯增量能力，不影响协议正确性。

---

## ADR-006 多账号顺序签到，不做并发

**背景**：Android `ChaoxingSignHandler` 明确是顺序队列，账号间隔 200ms（验证码路径 50ms）。并发会改变服务端可见行为，可能触发风控/设备码冲突。

**决策**：

- `SignSession` 用 `for` 循环顺序执行，逐账号更新状态。
- 单个账号失败：可跳过错误（已签到/不在班级/会话过期）继续下一个；二维码过期/位置超限/取消则终止队列。
- 失败账号保留状态，可重试。

**后果**：

- 与 Android 行为一致；服务端压力可控。
- 总耗时随账号数线性增长；UI 必须逐行展示进度。

---

## ADR-007 文件存储 + 容错解码，不用 UserDefaults

**背景**：项目规范禁止 `SharedPreferences`；Android 使用 DataStore + protobuf。iOS 若用 `UserDefaults` 存业务数据，既违背规范，也不适合大对象与敏感数据。Android 的 protobuf 解析失败会清空全部数据，是必须修复的缺陷。

**决策**：

- `Application Support/ChaoxingSignFaker/store.json`，`Codable`，atomic 写，使用 Keychain 中的随机 256-bit 密钥做 AES-GCM 整包加密。
- 不使用 `UserDefaults` 保存业务数据。
- 自定义容错解码：缺失字段取默认值，未知字段忽略。
- 解码失败时备份为 `store.corrupt-<ts>.json`，再返回空数据，绝不静默覆盖。
- 文件保护 `.complete`；目录与文件排除 iCloud 备份。

**后果**：

- 数据结构可读、易迁移；升级不丢账号。
- 大文件全量重写（当前数据量 < 100KB，可接受）；未来可切 SQLite/SwiftData。
- 文件只存元数据与会话标识；加密密码、Cookie 和 store 加密密钥见 ADR-016；人脸 JPEG 也逐张使用同一密钥加密。

---

## ADR-008 不接入第三方统计 / Sentry / 排行榜上传

**背景**：Android 接入 UMeng、Sentry（含截图、View 层级、PII）、Supabase 排行榜；默认上传每日签到统计与学校名，且排行榜 opt-out 没有 UI。

**决策**：

- iOS 不接入任何第三方统计/崩溃 SDK。
- 本地签到计数只存本机，不上传。
- 不实现排行榜；未来若做，必须默认关闭、显式 opt-in、可删除、最小化字段。

**后果**：

- 隐私风险显著降低；符合「仅交流学习」的定位。
- 失去远端崩溃可见性；发布阶段如需，可自建脱敏上报。

---

## ADR-009 移除隐藏命令与渠道校验杀进程

**背景**：Android 设置页存在：

- 秘钥 `ggg1215love` 解锁 `bypassBlockedChecking`；
- `setRankCount<N>`、`alwaysForceSign <bool>` 命令；
- 启动时校验应用名/包名 MD5，不合规则杀进程；
- 更新检查不可关闭。

**决策**：

- 不移植隐藏命令、后门开关、杀进程逻辑、强制更新。
- 不保留没有实际功能的「开发者模式」开关；设置页只保留有真实作用的选项。
- 保留「跳过签到前检查」作为显式设置，并在 UI 说明风险。

**后果**：

- 行为透明、可审计；减少被滥用的风险。
- 与 Android 的「隐藏功能」不兼容；文档明确说明。

---

## ADR-010 克隆登录暂不实现

**背景**：Android 的 clone session 只存在内存中（`cloneInstance`），用于给代签用户看「他自己没有的课程」；重启即失效。

**决策**：

- v1 不实现；不暴露入口。
- M6 若要实现，必须设计为「临时会话 + 明确标识 + 退出即清理」，不能持久化。

**后果**：

- 功能缺失，但避免复杂的内存/持久化状态与误导。
- 不影响核心签到。

---

## ADR-011 不引入 Easemob SDK，M6 用 REST + protobuf

**背景**：Android 使用 Hyphenate（环信）Android SDK 接收群消息；仓库同时存在基于 `a1-vip6.easemob.com` 的 REST + 自研 protobuf 路径（`easemob.proto` 为逆向所得）。

**决策**：

- iOS 不引入商业 IM SDK。
- M6 直接走 REST：token → joined_chatgroups → messageroaming；手写最小 protobuf 解码器读取 `Meta` 与 `MessageBody`。
- 仅做拉取，不做长连接/推送（与 Android 实际发布行为一致）。

**后果**：

- 依赖少、可控；需要维护逆向协议。
- 群聊签到延迟取决于手动刷新，不是实时。

---

## ADR-012 AVFoundation 扫码 + 手动兜底

**背景**：Android 使用 CameraX + ML Kit；iOS 使用 AVFoundation 原生。

**决策**：

- `AVCaptureMetadataOutput` 识别 QR。
- 相机权限拒绝/模拟器无相机时，显示明确提示，并提供「手动输入二维码内容」。
- 扫码成功后停止 session，避免重复回调。

**后果**：

- 无第三方依赖；真机体验原生。
- 模拟器无法端到端验证扫码，需真机回归。

---

## ADR-013 MapKit + BD-09 存储 + 坐标系转换

**背景**：Android 全程使用百度 BD-09；Chaoxing 服务端按 BD-09 理解坐标。Apple MapKit 在中国使用 GCJ-02 投影。

**决策**：

- 内部与签到请求一律存 BD-09（与 Android 一致）。
- MapKit 展示/点击时：BD-09 → GCJ-02；地图点选后 GCJ-02 → BD-09。
- 定位：CoreLocation WGS-84 → BD-09。
- 逆地理编码：BD-09 → WGS-84 后交给 `CLGeocoder`；地址仅作为文本。
- 距离校验在 BD-09 上计算，允许范围留余量。

**后果**：

- 协议坐标与 Android 一致；地图视觉不偏移。
- 转换是近似算法（国内常用），极端边界可能有几米误差。

---

## ADR-014 移植拍照签到的「去重风格化」

**背景**：Android 对同一张相册照片做随机裁剪 90–99%、±5° 旋转、内接矩形、JPEG 90，避免教师端识别重复图片。

**决策**：

- `ImageProcessing.stylize` 用 CoreGraphics 复刻：随机裁剪、旋转、最大内接矩形、JPEG 90。
- 上传时再压到 JPEG 50（与 Android 一致）。
- 解码上限 3072px。

**后果**：

- 行为一致，降低被识别为重复图片的概率。
- 处理在主线程执行，超大图可能有短暂卡顿；M5 移到后台队列。

---

## ADR-015 人脸 `signToken`：自实现 RSA 公钥运算

**背景**：`faceResult` 在账号有 `clientId` 时，需要用 Chaoxing RSA 公钥对 `clientId` 做公钥运算（PKCS#1 type 1 解析）得到 `{cid, sc}`，再生成 `signToken`。Security 框架只支持私钥解密，公钥不能直接 decrypt。

**决策**：

- 新增 `BigUInt`（32 位 limb、加减乘、按位取模、平方-乘 modPow），放在 `Core/Crypto/BigUInt.swift`。
- `Crypto.decryptClientID` 解析 SPKI/PKCS#1 公钥，对 `clientId` 做 `m = c^e mod n`，再按 PKCS#1 v1.5 type 1 去填充，解析 JSON。
- `FaceService.buildFaceResult` 按 Android 的 key 排序拼接 `LiveDetectionStatus/collectStatus/currentFaceId/cxtime/cxcid`，追加 `sc`，MD5 得到 `signToken`。
- 用 openssl 生成 1024 位 RSA 密钥、私钥签名构造 `clientId`，验证解密和 token 拼接；真实账号尚未回归。

**后果**：

- 带 `clientId` 的账号可以提交完整的 `faceResult`。
- 公钥运算只在人脸签到时执行一次，1024 位、e=65537 的性能可接受。
- 若学习通更换密钥或填充方式，`decryptClientID` 会返回 nil，此时回退为不带 `signToken` 的 `faceResult`，不影响其他签到类型。

---

## ADR-016 凭据迁移 Keychain

**背景**：密码是学习通传输加密格式（可逆），与 Cookie 一起存在受保护文件内。文件保护 + 排除备份已降低风险，但不如 Keychain。

**决策**：

- `KeychainStore` 以手机号为 account 保存 `{encryptedPassword, cookies}`，service 固定，`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`，不同步。
- `store.json` 只保留账号元数据、配置、收藏、统计；`AppModel.save` 先写 Keychain，成功后再写去掉秘密字段的副本；文件整体再用 Keychain 中的 256-bit 密钥 AES-GCM 加密。
- 启动时 `hydrate` 从 Keychain 回填；旧版本文件里的凭据会迁移到 Keychain，然后清空文件字段。
- 未签名构建（`CODE_SIGNING_ALLOWED=NO`）无法访问 Keychain；旧明文文件仍可读取，但不能写入新的加密 store，正式验证必须使用签名构建。

**后果**：

- 签名构建下，明文文件里不再出现密码和 Cookie。
- Keychain 写入失败不会回退到明文；已写入的加密文件保持，旧明文文件不会被新数据覆盖。
- 可选 Face ID / Touch ID 解锁尚未实现；分享链接签名/过期也待后续。

---

## ADR-017 Xcode 16 同步文件夹工程

**背景**：手写/维护 `project.pbxproj` 容易冲突；Xcode 16 支持 `PBXFileSystemSynchronizedRootGroup`。

**决策**：

- 工程使用 objectVersion 77 + 同步文件夹；新增 Swift 文件不需要改 pbxproj。
- Info.plist 放在 `Config/` 外部，避免被当作资源重复打包。
- Assets 放在同步目录内。

**后果**：

- 工程文件小、维护成本低；Xcode 15 及以下无法打开。
- 需要 Xcode 16.4+。

---

## ADR-018 错误模型用枚举而非异常子类树

**背景**：Android 有约 25 个 `ChaoxingParseDataException` 子类，UI 依赖 `is` 判断；iOS 不需要异常类型树。

**决策**：

- 单一 `AppError` 枚举 + 关联值；`LocalizedError` 提供中文文案。
- 签到结果词表映射到枚举 case；UI 只读 `errorDescription`。
- 特定逻辑（跳过、取消、会话过期）用计算属性。

**后果**：

- 类型安全、switch 可穷举；新增错误必须改枚举（编译器会提醒）。
- 与 Android 的异常类型不是一一对应，但语义映射见 `API_CONTRACT.md` §7。

---

## ADR-019 人脸照片：本地文件 + 元数据

**背景**：Android 将 objectId/useCount/isFailureBefore 存在 proto，JPEG 存在 `files_dir/face_images/<objectId>.jpg`。

**决策**：

- iOS 同样：`faceConfigures[phone]` 存元数据，文件在 `face_images/<objectId>.jpg`。
- 上传时 JPEG 50；本地保存 JPEG 90（与 Android 一致）。
- 最多 15 张；删除元数据时删除文件。

**后果**：

- 与分享/导入协议兼容（`face` 参数是 objectId 列表）。
- 备份排除，换机需重新获取。

---

## ADR-021 图片直连与两级缓存

**背景**：列表和详情用 `AsyncImage`，同一张课程封面会重复下载、整图解码，滚动时内存和带宽都浪费。

**决策**：

- 用 `RemoteImage` + ImageIO 按显示尺寸和屏幕倍率降采样。
- 内存用 `NSCache`，磁盘用 `Caches/RemoteImages`，同 URL 请求合并。
- 默认直连图片 CDN；不在客户端统一套公共图片代理。
- 不实现 ECH：URLSession/Network.framework 没有开放配置，取决于系统解析器和 CDN。
- 不使用 wsrv.nl 作为默认镜像：公共服务的限流、可用性和隐私都不适合作为主路径。

**后果**：

- 图片加载和缓存可控，设置页能清内存/磁盘。
- 代理能力以后只能在明确 host 白名单和回源策略下另做，不能一把梭。

---

## ADR-022 人脸照片重复的风控处理

**背景**：上游 issue #269 / #255 / #265 确认，重复使用内容相似的人脸照片会返回「签到环境异常，请重新进入签到页」。

**决策**：

- 人脸签到默认随机选一张已保存照片。
- 返回环境异常时，对当前照片重新裁剪、旋转、压缩，上传得到新 objectId，重新计算 `faceEnc` / `faceCode` 后重试一次。
- 上传或重试失败就明确提示换照片，不循环重试。
- 人脸照片上限从 5 张提高到 15 张，和上游 1.20.2 对齐。

**后果**：

- 单张照片反复签到不再直接卡死，但换图重试不是无限绕过风控。
- 分享二维码可能变长，仍受 URL 长度和导入端上限约束。

---

## ADR-023 多账号设备码隔离

**背景**：学习通提示「同一设备不允许重复签到」时，需要区分是账号自己的设备码重了，还是同一台手机登多个号导致的。

**决策**：

- 每个账号独立生成并持久化 `deviceCode`，签到只带当前账号的码。
- 服务端返回重复时只重置当前账号，重试一次，不动其他账号。
- 客户端在 `client(for:)` / 登录后做一次本地唯一性检查；发现两个账号码相同，自动给当前账号换码。
- 分享链接里的 `dc` 仍会导入，但不把它当成“同设备”的全局身份。

**后果**：

- 多账号顺序签到不会因为共用手机而互相判重。
- 如果同一个账号被多人用同一个 `dc` 同时签到，仍可能被服务端判重，这是分享行为本身的限制。

---

## ADR-024 分享链接暂不切 cdn2

**背景**：上游 issue #288 指出代签分享链接通过明文 HTTP Query 传递可逆密码，建议改用 `https://cdn2.aquamarine5.fun/#...`。

**决策**：

- iOS 解析器先支持 `#fragment` 优先、旧 Query 回退，保证新链接格式可用。
- 不立即把生成的链接切到 `cdn2`：根路径实测 404，`cdn` 的 HTTPS 证书为自签，直接切会让收件人打不开。
- 等可用的 HTTPS 落地页部署后，改 `Endpoints.shareURL` 的 base；`shareURL` 会根据 `https://` 自动用 `#`。

**后果**：

- 当前生成链接仍有 Query 泄露风险，只能靠“当面扫码、不要公开分享”降低。
- 不会为了安全改造把分享功能直接弄坏。

---

## ADR-025 签到状态以服务端 status/preSign 为准

**背景**：课程列表的 `userStatus` 被误当成“已签到”，二维码活动无论状态都先开相机，`endTime` 又被用来算迟到，导致未签显示已签、所有活动显示疑似迟到。

**决策**：

- 课程列表 `status == 1` 才是进行中；`isLate = status != 1`，对齐上游 `CourseSignActivityColumnCard.kt`。
- `userStatus` 不参与“已签到”展示，已签状态只在 `preSign` 后由 `SignNotReadyView` 展示。
- 从课程列表打开二维码活动时先 `preSign` 预检；`alreadySigned`/`expired` 不再打开相机。
- 二维码扫码得到的 destination 仍按活动时间判断迟到。

**后果**：

- 列表不再猜已签到，也不会因 `endTime` 单位异常全部标迟到。
- 已签到二维码活动不会先弹取景框。
- 真实已签状态需要一次 preSign 网络请求，离线时只能显示“进行中”。

---

## ADR-026 位置签到的随机偏移

**背景**：位置签到提交 `latitude`、`longitude`、`location`、`locationResult` 四组坐标，之前每次调用 `randomizedCoordinates()` 都重新随机，导致同一请求里的点不一致；固定 ±0.00005° 的偏移还可能把边缘点推出范围。

**决策**：

- 一次签到只生成一组随机坐标，四个字段复用。
- 有服务端 `locationRange` 时，按范围限制偏移半径，并在候选点超出目标范围时回退到用户选择的点。
- 收紧模式把偏移半径降到 1 米以内。
- `locationRange <= 0` 视为未限制，不画范围圈，不显示“允许范围 0 米”。
- 目标坐标为 0/0 时视为服务端未下发，不画范围、不算目标距离，改用当前定位或地图选点。

**后果**：

- 距离卡、地图圈和实际提交坐标一致。
- 边缘位置不再因为随机偏移被服务端判定超范围。

---

## 待决策

| 议题 | 选项 | 需要的输入 |
| --- | --- | --- |
| 是否上架 App Store | TestFlight/Ad Hoc vs App Store | 法务、审核风险 |
| 设备身份合成是否可接受 | 合成 Android vs 官方 iOS 客户端 | 产品/合规 |
| 排行榜是否恢复 | 无 vs 显式 opt-in | 隐私评审 |
| 分享链接是否升级签名 | 兼容旧链接 vs 强制新格式 | 服务端/生态 |
| 是否支持 iPad 专属布局 | 自适应 vs 专属 | 用户数据 |
