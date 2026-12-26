# 自签安装教程

## 适用范围

| 项目 | 要求 |
| --- | --- |
| 系统 | iOS 17.0+ |
| 架构 | arm64 |
| Bundle ID | `cn.whohh.chaoxingsignfaker` |
| 安装包 | Releases 中的 `ChaoxingSignFaker-<版本>-unsigned.ipa` |
| 其他文件 | `SHA256SUMS`、dSYM |

项目只发布未签名 IPA，没有 App Store 或 TestFlight 版本。未签名 IPA 不能直接安装。

只使用本仓库 Releases 的安装包或自行从源码构建，不要使用来源不明的预签名 IPA。

## 签名限制

| 签名身份 | 有效期 | 限制 |
| --- | --- | --- |
| 免费 Apple ID（Personal Team） | 约 7 天 | 每台设备最多同时保留 3 个免费签名 App |
| 付费 Apple Developer Program | 约 1 年 | 需要会员资格；Ad Hoc 需要注册设备 UDID |
| TrollStore | 不依赖 Apple ID | 仅支持特定系统版本 |

免费账号到期后需要重新签名。签名工具可以使用单独的小号 Apple ID，不建议把主力账号交给第三方工具。

具体规则见 [Apple Developer Account Overview](https://developer.apple.com/help/account/basics/about-your-developer-account/) 和 [Apple Developer Program 对比](https://developer.apple.com/support/compare-memberships/)。

## 选择方式

| 方式 | 使用场景 | 是否需要电脑 |
| --- | --- | --- |
| Xcode | 有 Mac，自己编译源码 | 需要 |
| Sideloadly | Windows 或 Mac，给现成 IPA 签名 | 需要 |
| AltStore | 通过 AltServer 刷新签名 | 需要 |
| SideStore | 首次安装后尽量脱离电脑刷新 | 首次需要 |
| TrollStore | 受支持的旧版 iOS 永久安装 | 按 TrollStore 流程 |
| 付费开发者账号 | 长期使用、多设备 | 按 Ad Hoc 流程 |

## 下载与校验

- 前往 [Releases](https://github.com/whohhnb/ChaoxingSignFakeriOS/releases)
- 下载 `ChaoxingSignFaker-<版本>-unsigned.ipa`
- 下载 `SHA256SUMS`
- 按需核对哈希

macOS 或 Linux：

```bash
shasum -a 256 ChaoxingSignFaker-<版本>-unsigned.ipa
```

Windows：

```powershell
certutil -hashfile ChaoxingSignFaker-<版本>-unsigned.ipa SHA256
```

## 方式一：Xcode 源码构建

### 准备

- macOS
- Xcode 16.4+
- 已登录 Apple ID 的 Xcode
- iOS 17.0+ 真机
- 首次构建需要联网解析 Swift Package

### 构建

```bash
git clone https://github.com/whohhnb/ChaoxingSignFakeriOS.git
cd ChaoxingSignFakeriOS
open ChaoxingSignFaker.xcodeproj
```

1. 选择 TARGET `ChaoxingSignFaker`
2. 进入 Signing & Capabilities
3. 勾选 Automatically manage signing
4. Team 选择自己的 Personal Team 或付费团队
5. Bundle Identifier 有冲突时改成自己的唯一 ID
6. 连接 iPhone，信任电脑，选择设备
7. 点击 Run

首次运行需要根据系统提示信任开发者；iOS 16+ 可能还需要开启开发者模式并重启。

改 Bundle ID 后，系统会把它当成另一个 App，旧版本数据不会继承。

## 方式二：Sideloadly

下载：[sideloadly.io](https://sideloadly.io/)

Windows 需要 Apple 官网的 iTunes 和 iCloud，不能使用 Microsoft Store 版本。

1. 打开 Sideloadly
2. 拖入 `ChaoxingSignFaker-<版本>-unsigned.ipa`
3. 选择设备
4. 输入 Apple ID
5. 完成双重验证；如要求应用专用密码，到 Apple ID 页面生成
6. 点击 Start
7. 安装后信任开发者，必要时开启开发者模式

保持原 Bundle ID 才能沿用旧版本数据。Sideloadly 支持自动续签，但免费 Apple ID 仍受 7 天有效期限制。

## 方式三：AltStore

- 官网：<https://altstore.io/>
- 文档：<https://faq.altstore.io/>

1. 在电脑上安装 AltServer
2. 连接手机，按 AltStore 官方流程安装 AltStore
3. 手机上信任开发者
4. 把未签名 IPA 导入 AltStore
5. 按提示用 Apple ID 签名并安装
6. 按 AltStore 官方说明配置刷新

自动刷新通常需要 AltServer、电脑、网络和同一局域网。

## 方式四：SideStore

SideStore 需要本地 VPN 和配对文件，首次安装需要电脑。

官方文档：

- 前置条件：<https://docs.sidestore.io/docs/installation/prerequisites>
- 安装步骤：<https://docs.sidestore.io/docs/installation/install>

流程概览：

1. 按官方前置条件安装并连接 LocalDevVPN
2. 在电脑上安装 iloader
3. 用 iloader 登录 Apple Account，安装 SideStore Stable
4. 手机上信任开发者，开启开发者模式并重启
5. 连接 LocalDevVPN，打开 SideStore 并登录
6. 在 My Apps 中导入未签名 IPA
7. 按提示刷新 SideStore 自身签名

SideStore 的配对文件和安装流程会更新，以官方文档为准。

## 方式五：TrollStore

TrollStore 不是 Apple ID 签名，而是利用系统漏洞永久安装 IPA。

支持范围：

- iOS 14.0 beta 2 到 iOS 16.6.1
- iOS 16.7 RC（20H18）
- iOS 17.0

本 App 最低要求 iOS 17.0，因此只有 iOS 17.0 设备可能使用 TrollStore。iOS 17.0.1 及以上不在支持范围。

官方仓库：<https://github.com/opa334/TrollStore>

## 方式六：付费开发者账号

- 年费约 99 美元，以 Apple 官方价格为准
- 签名描述文件通常有效约 1 年
- Ad Hoc 安装需要把设备 UDID 注册到开发者后台
- 仍需使用自己的证书签名

个人自用不必一开始就购买付费账号。

## 安装后

首次打开提示“不受信任的开发者”时：

1. 设置 → 通用 → VPN 与设备管理
2. 在“开发者 App”中选择对应 Apple ID 或证书
3. 点击信任并输入锁屏密码

iOS 16+ 如提示开发者模式：

1. 设置 → 隐私与安全性 → 开发者模式
2. 打开并按提示重启

SideStore 需要同时保持 LocalDevVPN 连接。

## 更新与数据

覆盖更新时保持以下条件不变：

- Bundle ID 相同
- 签名 Apple ID 或团队相同
- 不卸载旧版本

更新后直接用同一签名方式覆盖安装。

以下操作会丢失本机数据：

- 卸载 App
- 修改 Bundle ID
- 更换签名身份后无法覆盖旧版本

当前版本没有账号迁移功能。卸载或更换 Bundle ID 后，本机账号、收藏地点、人脸照片等数据需要重新配置。

免费签名到期后，重新签名并覆盖安装即可。

## 常见问题

**无法安装，提示系统不兼容**

确认设备是 iOS 17.0 或更高版本。

**无法验证 App 或一打开就退出**

检查开发者证书是否信任、开发者模式是否开启、免费签名是否过期。

**没有电脑怎么办**

官方免费流程首次基本都需要电脑。Sideloadly、AltStore、SideStore、Xcode 均不能完全脱离电脑完成首次签名安装。

**为什么 7 天就过期**

免费 Personal Team 的签名有效期约 7 天。SideStore、AltStore、Sideloadly 的自动刷新可以降低手动重签次数。

**可以分享给别人吗**

不要分享已签名的 IPA。签名绑定 Apple ID、证书和设备，其他人应自行签名。

**安装后图标名称和登录页名称不同**

正常。桌面名称受系统长度限制，应用内名称可能不同。

## 安全

- 只从本仓库 Releases 下载 IPA 或自行编译
- 不使用来源不明的预签名 IPA
- 不把 Apple ID 密码交给第三方签名网站
- 不把付费开发者证书私钥交给第三方
- 建议使用单独的小号 Apple ID 做签名
- 安装、签名和数据丢失风险由使用者自行承担

## 官方链接

- 本项目 Releases：<https://github.com/whohhnb/ChaoxingSignFakeriOS/releases>
- 本项目源码：<https://github.com/whohhnb/ChaoxingSignFakeriOS>
- Apple Developer 账号说明：<https://developer.apple.com/help/account/basics/about-your-developer-account/>
- Apple Developer Program 对比：<https://developer.apple.com/support/compare-memberships/>
- SideStore 前置条件：<https://docs.sidestore.io/docs/installation/prerequisites>
- SideStore 安装步骤：<https://docs.sidestore.io/docs/installation/install>
- AltStore：<https://altstore.io/>
- AltStore 文档：<https://faq.altstore.io/>
- Sideloadly：<https://sideloadly.io/>
- TrollStore：<https://github.com/opa334/TrollStore>
