# 随地大小签 · SwiftUI 重写版

基于 Android 上游 [aquamarine5/ChaoxingSignFaker](https://github.com/aquamarine5/ChaoxingSignFaker) 的接口逻辑，使用 SwiftUI 从零重写的 iOS 客户端（iOS 17+）。不沿用任何旧 iOS 项目的界面与业务层。

## 功能

- 账号：手机号 + 密码登录（AES 加密传输），多账号保存与切换，添加代签账号
- 签到：聚合拉取全部课程当前签到活动；课程页可进入单门课程的签到列表
- 签到类型：位置、拍照、二维码（相机扫码 / 手动输入）、手势、签到码，签到后可继续签退
- 人脸校验：自动拉取资料人脸照、本地人脸照管理（最多 15 张，自动切换失败照片）
- 滑动验证码：原生 SwiftUI 拖拽拼图，校验后带 `validate` 重放
- 代签：签到时勾选其它已登录账号，以相同参数同时提交
- 外观：简洁风 / 玻璃感双主题，玻璃感使用 iOS 26 原生 Liquid Glass 底栏与毛玻璃卡片
- 请求策略：只做单次拉取 + 手动刷新（下拉或右上角按钮），没有后台轮询与自动签到

## 目录结构

```
ChaoxingSignFaker/
  App/       入口、AppState、RootView
  Core/      HTTP、Crypto、Models、ChaoxingAPI、Signer、CloudDrive、FaceHelper、Captcha、Accounts
  Features/  Login、Pending、Courses、Sign、二维码扫描、位置选择、手势、验证码、账号、设置、主题
```

## 构建

- Xcode 26.x，iOS 26 SDK，部署目标 iOS 17.0
- 云端构建见 `codemagic.yaml`（未签名 IPA，需要自行签名安装）

> 仅供学习交流使用，请遵守所在学校的考勤规定。