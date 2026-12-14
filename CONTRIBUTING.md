# 贡献指南

## 环境

- macOS + Xcode 16.4+
- iOS 17.0+ 模拟器
- 不需要 CocoaPods / SPM 依赖

## 构建

```bash
xcodebuild \
  -project ChaoxingSignFaker.xcodeproj \
  -scheme ChaoxingSignFaker \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  -configuration Debug \
  build
```

> 模拟器构建会做 ad-hoc 签名，Keychain 可用。若在 CI 里显式设置 `CODE_SIGNING_ALLOWED=NO`，Keychain 会返回 `errSecMissingEntitlement`，凭据回退到受保护文件。

## 本地验证

没有真实账号时，用本地 mock server 跑服务层协议：

```bash
./Tools/ProtocolHarness/run.sh
MOCK_CAPTCHA=1 ./Tools/ProtocolHarness/run.sh
```

界面只能在真实登录后验收；模拟器扫码页可手动输入二维码内容，位置页可直接点地图选点。

## 提交前检查

- [ ] `xcodebuild` Debug 构建通过，无编译错误
- [ ] 未提交 `DerivedData/`、`build/`、`xcuserdata/`、`.DS_Store`
- [ ] 未提交真实账号、Cookie、分享链接、二维码或人脸照片
- [ ] 协议相关改动同步更新 `docs/API_CONTRACT.md`
- [ ] 功能状态变化同步更新 `docs/PARITY_MATRIX.md`
- [ ] 新增文件已确认没有被 `.gitignore` 误伤（`git status`）

## 代码约定

- 使用 SwiftUI + Swift Concurrency，不引入跨平台 UI 框架
- 网络请求统一走 `HTTPClient` / `CookieJar`，不要绕开 Cookie 语义
- 签到字段顺序与错误词表视为协议的一部分，不做“顺手修正”
- 不在日志中输出密码、Cookie、`enc`、`validate`、`faceEnc`
- 新增用户可见文案使用中文，并保持与现有页面一致的语气

## Pull Request

请说明：

1. 改动解决的问题；
2. 涉及的协议/接口；
3. 验证方式（模拟器、真机、mock server）；
4. 是否影响已有的签到类型或代签数据。
