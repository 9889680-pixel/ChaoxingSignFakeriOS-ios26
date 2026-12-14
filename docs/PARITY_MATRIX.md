# 功能与代码对照矩阵

状态图例：

- ✅ 已实现，可在 iOS 工程中找到对应实现。
- 🟡 部分实现 / 行为有差异（下方注明）。
- ⏳ 计划中（路线图里程碑）。
- ❌ 有意不移植。
- — Android 有、iOS 不需要。

基线：Android `1.20.0-stable-261120`，commit `689e94c`。

---

## 1. 页面

| Android 页面 | iOS 对应 | 状态 | 备注 |
| --- | --- | --- | --- |
| `WelcomeScreen` | `WelcomeView` | ✅ | 协议、功能亮点、同意开关 |
| `LoginScreen` | `LoginView` | ✅ | 手机号/密码、错误卡片、重试自动登录 |
| `CourseListScreen` | `CourseListView` | ✅ | 课程卡片、学校切换、扫码入口、本地统计页脚 |
| `CourseDetailScreen` | `CourseDetailView` | ✅ | 活动列表、状态药丸、扫码卡片 |
| `LocationSignScreen` | `LocationSignView` | 🟡 | MapKit 选点、范围圈、距离、收藏点；无百度 POI 搜索 |
| `PhotoSignScreen` | `PhotoSignView` | 🟡 | 点击/拍照、风格化、云盘上传；无多选照片队列 |
| `QRCodeSignScreen` | `QRCodeSignView` | ✅ | 扫码、解析、过期轮询、多账号、过期自动重扫、保持取景连续签到 |
| `GestureSignScreen` | `GestureSignView` | ✅ | 自绘手势、校验、自动获取、旧版绕过 |
| `PasswordSignScreen` | `PasswordSignView` | ✅ | 数字键盘、自动校验、旧版 |
| `OtherUserScreen` | `OtherUsersView` + `ShareQRSheet` + `AddOtherUserSheet` | 🟡 | 列表/分享/导入/删除/设备码；无标签、分组、批量管理、克隆入口 |
| `GroupListScreen` | `IMGroupsView` | ✅ | Easemob REST 群列表 |
| `GroupDetailScreen` | `IMGroupDetailView` | ✅ | 群消息 protobuf 解码 + 签到入口 |
| `SettingScreen` | `SettingsView` | 🟡 | 账号/学校/客户端/偏好/统计/关于；无排行榜、标签、课程表、外部查询权限、隐藏命令 |
| `IntroduceScreen` | — | ❌ | Android 中为空文件、未使用 |
| `ImportOtherUserActivity` | `OtherUsersView` + `.onOpenURL` | ✅ | `cxsignfaker://import` |

---

## 2. 组件

| Android 组件 | iOS 对应 | 状态 | 说明 |
| --- | --- | --- | --- |
| `OtherUserSelectorComponent`（1268 行） | `SignAccountList` + `AccountSelectorSheet` + `SignSession` | 🟡 | 账号勾选、逐账号状态、失败/过期标记；无标签筛选、拖动排序 |
| `CaptchaHandlerDialog` | `CaptchaSheet` | 🟡 | 手动滑块、刷新、取消、`validate` 回填；无 ONNX 自动识别 |
| `CameraComponent` | `PhotoSignView` 内的 PhotosPicker | 🟡 | 相册选图；未做实时相机拍照（可后续加） |
| `QRCodeScanComponent` | `QRScannerView` + `QRScannerScreen` | ✅ | AVFoundation；模拟器手动输入 |
| `GetLocationComponent`（862 行） | `LocationSignView` 内 MapKit | 🟡 | 选点、定位、收藏点、范围、地址；无 Baidu 搜索/拖拽标记/卫星图切换 |
| `FaceRecognitionComponent` | `FaceSelectionSheet` | 🟡 | 每账号选图/复用；无摄像头活体采集 |
| `FacePhotoControlComponent` | `FaceGalleryView` | ✅ | 保存/上传/删除/从学习通获取 |
| `FavoriteLocationSettingComponent/Dialog` | `FavoriteLocationPicker` + `FavoriteLocationsView` | ✅ | 列表选择、删除 |
| `SignOutRedirectTips` | `SignOutBanner` | ✅ | 三种签退状态 + 跳转 |
| `SignPotentialWarningTips` | 顶部「疑似迟到」药丸 | ✅ | 简化为状态展示 |
| `NotReadyToSignNoticeComponent` | `SignNotReadyView` | ✅ | 已截止/已签到 |
| `NetworkExceptionComponent` | 各页错误卡片 | ✅ | 重试 |
| `NewFeatureTipsCard` / `FaceRecognitionNewFeatureTips` | 无 | ❌ | 一次性提示，非核心 |
| `CloneSessionTips` | 无 | ⏳ M6 | 克隆登录未实现 |
| `CustomizeClientCard` | `SettingsView` 客户端卡片 | ✅ | 预设/自定义 UA + 包名 |
| `CurrentDataStoreDialog` | 无 | ❌ | 调试用途，不移植 |
| `SaveFaceImagesDialog` | `FaceSelectionSheet` 确认流 | ✅ | 选图即保存/复用 |
| `SaveFavoriteLocationDialog` | 位置页书签按钮 | ✅ | 一键收藏 |
| `AnalyserCard` / `SponsorCard` / `SponsorPopupDialog` / `SponsorAlertDialog` | 无 | ❌ | 排行榜/赞助，不移植 |
| `SnackbarAlertDialog` | 系统 `alert` / `toast` | ✅ | 统一 toast |
| `RequireLoginAlertDialog` | `LoginRequiredSheet` | ✅ | 会话失效 |
| `BlockedContent` / `HttpClientGuard` | 无 | ❌ | 依赖 Android 全局状态/风控占位 |
| `CenterCircularProgressIndicator` | `LoadingStateView` / `ProgressView` | ✅ | |
| `CommonCardTip` | `.card()` + 自定义提示卡 | ✅ | |
| `CourseInfoColumnCard` / `CourseSignActivityColumnCard` | `CourseDetailView` 内布局 | ✅ | |
| `Sponsor` 相关 | 无 | ❌ | |

---

## 3. 核心功能（README 逐条）

| Android 功能 | iOS 状态 | 说明 |
| --- | --- | --- |
| 一台设备登录多账号（扫码/链接添加） | ✅ | 分享 QR、链接导入、扫码导入 |
| 任意指定位置完成位置签到 | 🟡 | 地图选点/定位/收藏；无百度 POI 搜索 |
| 图库照片完成拍照签到 | ✅ | 风格化 + 云盘上传 |
| 为多人完成二维码签到 | ✅ | 多账号顺序签到 + 保持取景连续扫码 |
| 点击签到 | ✅ | PhotoSigner 无 objectId 分支 |
| 自动滑动验证码 | 🟡 | 手动滑块完整可用；无本地模型自动识别 |
| 签到后的签退 | ✅ | 签退状态识别 + 跳转 |
| 手势签到、签到码签到 | ✅ | 图案校验/自动获取/数字键盘 |
| 从群聊获取签到 | ✅ | Easemob REST + protobuf，未用真实群消息验证 |
| 自动获取人脸照片 | 🟡 | 支持从学习通资料抓取到人脸库；签到时需选择/复用 |
| 校园定制版（学在西电） | ✅ | 客户端预设 |
| 克隆登录 | ⏳ M6 | 仅内存会话，Android 重启即失效 |
| 排行榜 | ❌ | 不接入远端统计 |
| 应用自更新 | ❌ | App Store / TestFlight |
| 外部课程 Provider | ⏳ M6 | 考虑 App Intents / Universal Link |
| 深链导入 | ✅ | `cxsignfaker://import` |

---

## 4. API / 服务

| Android | iOS | 状态 | 备注 |
| --- | --- | --- | --- |
| 登录 / 用户信息 / 设备信息 | `AuthService` + `DeviceInfoBuilder` | ✅ | 合成设备身份 |
| Cookie Jar | `CookieJar` | ✅ | 精确复刻两层语义 |
| 主机路由 | 无 | 🟡 | 直接回源；见风险 R2 |
| 课程列表/班级/反查 | `CourseService` | ✅ | |
| 活动列表/详情 | `ActivityService` | ✅ | 多课程并发去重 |
| preSign / analysis | `ChaoxingSigner` | ✅ | 回源域名 |
| 位置签到 | `signLocation` | ✅ | 含旧版 |
| 拍照/点击签到 | `signPhoto` | ✅ | 含旧版 |
| 二维码签到 | `signQRCode` | ✅ | 含过期探测、旧版 |
| 手势签到 | `signGesture` | ✅ | 含旧版 |
| 签到码签到 | `signPassword` | ✅ | 含旧版 |
| 验证码 | `CaptchaService` | ✅ | 手动；无模型 |
| 人脸 enc | `FaceService` + `BigUInt` | ✅ | 含 `signToken`；合成密钥验证 |
| 人脸图片 | `FaceService` + `FaceGalleryView` | ✅ | 下载/上传/资料图 |
| 云盘 | `CloudService` | ✅ | multipart、token 缓存 |
| 代签分享/导入 | `OtherUserService` | ✅ | 设备身份绑定、人脸下载 |
| 设备码重置 | `OtherUserService.resetDeviceCode` | ✅ | 冲突后自动重试 |
| IM | ✅ | REST + 手写 protobuf，无商业 SDK |
| 排行榜 | — | ❌ | |
| 课程表推荐 | — | ⏳ M7 | 未移植 `ChaoxingLessonHelper` |
| 天气/推荐 | — | ❌ | 非核心 |

---

## 5. 设置项

| proto 字段 / Android 设置 | iOS | 状态 |
| --- | --- | --- |
| `preferences.isDevelopedMode` | 开发者模式开关 | ✅ |
| `preferences.alwaysForceSign` | 跳过签到前检查 | ✅ |
| `preferences.customizedUserAgent` | 自定义 UA | ✅ |
| `preferences.customizedPackageName` | 自定义包名 | ✅ |
| `preferences.isAllowExternalProviderFetchInformation` | 无 | ❌（无 Provider） |
| `preferences.neverAskSaveFavoriteLocation` | 无 | ❌（改用书签按钮） |
| `preferences.displayRankCount` | 无 | ❌ |
| `preferences.isIgnoreAllConsistentDeviceCodeComponents` | 无 | ⏳ |
| `lastSignedLocation` | `lastSignedLocation` | ✅ |
| `favoriteLocations` | `favoriteLocations` | ✅ |
| `faceRecognitionConfigures` | `faceConfigures` | ✅ |
| `analysis` | `analysis` | ✅（仅本地） |
| `disableAnalysisRank` | 无 | ❌（默认不上传） |
| `learntTooltips` | 无 | ❌ |
| `tagsLibrary` / `otherUsers.tags` | 无 | ⏳ |
| `preferGroupId` / `imGroupClassIds` | 无 | ⏳ M6 |
| `classSchedule` | 无 | ⏳ |
| 隐藏命令 `ggg1215love` | 无 | ❌ 故意移除 |

---

## 6. 平台与权限

| Android | iOS | 状态 |
| --- | --- | --- |
| `INTERNET` | 默认允许 | — |
| `ACCESS_FINE_LOCATION` / `COARSE` | `NSLocationWhenInUseUsageDescription` | ✅ |
| `CAMERA` | `NSCameraUsageDescription` | ✅ |
| `READ_MEDIA_VISUAL_USER_SELECTED` | PhotosPicker（无需权限） | ✅ |
| 百度定位 Service | CoreLocation | ✅ |
| 通知/后台 | 无 | — |
| `usesCleartextTraffic` | ATS 默认；仅生成 HTTP 分享链接，不请求 | ✅ |
| URL Scheme | `cxsignfaker` | ✅ |
| ContentProvider | 无 | ⏳ |
| 应用双开/多进程 | 无 | — |

---

## 7. 视觉与交互差异（有意）

| Android | iOS | 原因 |
| --- | --- | --- |
| Material You 动态取色 | 固定品牌橙 + 青 + 系统语义色 | iOS 无动态取色；保持品牌一致性 |
| Material 3 组件 | 原生 TabView / NavigationStack / List / sheet | 平台一致性 |
| 底部 BottomNavigation（Material2） | 原生 TabView | 系统手势与安全区 |
| 无 TopAppBar | 原生导航栏（大标题/内联） | iOS 导航习惯 |
| 页面内覆盖层（相机/地图/人脸/手势） | `fullScreenCover` / `sheet` | 更符合 iOS 模态语义 |
| 22 个 OtherUser 弹窗 | 菜单 + sheet + alert | 降复杂度 |
| 10–11sp 辅助文字 | `.caption` / `.caption2` 动态字体 | 可读性 |
| 自定义图标（120 个 drawable） | SF Symbols | 原生、可缩放 |
| 赞助弹窗 | 无 | 不移植 |

---

## 8. 未覆盖项与补齐顺序

1. **M5**：二维码连续扫描、iPad 专属布局、完整无障碍、真机矩阵（`signToken`、Keychain、基础限宽/重试已完成）。
2. **M6**：Core ML 验证码、克隆登录、App Intents、课程表推荐、标签。
3. **M7**：真机矩阵、TestFlight、隐私清单、法务、AGPL 合规、崩溃监控（脱敏）。

详见 `MIGRATION_PLAN.md` §8。
