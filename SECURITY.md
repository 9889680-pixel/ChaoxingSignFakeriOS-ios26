# 安全政策

## 报告安全问题

请不要在公开 Issue 中披露以下内容：

- 学习通手机号、密码、Cookie、`enc`、`validate`、`faceEnc`
- 代签分享链接、二维码、`objectId`
- 可复现的签到接口绕过方式

优先通过 GitHub 的 **Security → Report a vulnerability** 私密报告；也可发送邮件至 `aquamarine5forever@gmail.com`。

## 支持范围

仅维护 `main` 分支的最新提交。旧版本或自行修改的构建不在支持范围内。

## 不在范围内

- 学习通服务端自身的安全问题
- 需要真实账号/真实课程才能复现、且涉及他人隐私的数据
- 设备指纹合成导致的账号风控（属于已知设计取舍，见 `docs/MIGRATION_PLAN.md` 风险 R1）
