# 学习通接口与签到协议契约（iOS 重写基线）

本文是 Android 源项目（commit `689e94c`，应用版本 `1.20.0-stable-261120`）网络行为的逐项整理，也是 iOS 实现的验收基线。

- 「Android 参考」= 源项目实际行为，附文件与行号。
- 「iOS 实现」= 本仓库当前行为；未特别说明时与 Android 一致。
- 所有 URL 均为 HTTPS；除特别说明外，请求都带会话 Cookie 与客户端 User-Agent。

> 协议细节来自对 `app/src/main/java/...` 的静态审计。学习通接口可能随时变更；任何字段调整都应先更新本文，再改代码。

---

## 1. 传输层

### 1.1 客户端身份（User-Agent）

默认身份（`ClientInfo.default`）：

| 字段 | 值 |
| --- | --- |
| 包名 | `com.chaoxing.mobile` |
| 产品 ID | `3` |
| 版本名 | `6.7.5` |
| 版本号 | `10941` |
| API 版本 | `314` |
| 渠道 | `@Kalimdor` |

UA 结构（`ChaoxingDeviceInfoHelper.kt:729-749`）：

```text
Dalvik/2.1.0 (Linux; U; Android <osVer>; <model> Build/<buildID>) (schild:<md5>) (device:<model>) Language/zh_CN <pkg>/ChaoXingStudy_<productId>_<versionName>_android_phone_<versionCode>_<apiVersion> (@Kalimdor)_<uniqueId>
```

其中：

```text
schild = lowercase_hex(md5("(schild:ipL$TkeiEmfy1gTXb2XHrdLN0a@7c^vu) " + core))
core   = "(device:<model>) Language/zh_CN ... (@Kalimdor)_<uniqueId>"
```

- `uniqueId`：32 位十六进制，按账号持久化（`ChaoxingDeviceInfoHelper.kt:625-655`）。
- `model`：主账号取本机机型；代签账号从约 330 个真实 Android 机型中随机并持久化（`:277-676`）。
- 自定义 UA：`ChaoxingClientInfo.kt:23-37`。若为预设标识（`@@xuezaixidian`）则套用预设；否则视为完整 UA 模板，只替换机型段（`ChaoxingDeviceInfoHelper.kt:722-727`）。

iOS：`Core/Device/ClientInfo.swift`、`DeviceInfoBuilder.swift`、`DeviceModelCatalog.swift`。

### 1.2 设备信息 JSON（RSA）

登录后第二步需要提交设备信息（`ChaoxingDeviceInfoHelper.kt:39-53, 151-230`）：

- 1024 位 RSA 公钥，PKCS#1 v1.5 填充，按 **117 字节**分块加密，Base64 后作为 `data` 字段。
- JSON 字段：

| 字段 | 说明 |
| --- | --- |
| `deviceUniqueId` / `cdid` / `device_id` | `sha256("<包名>:<android_id>:<fingerprint>")` |
| `android_id` | Android ID |
| `mediaDrmId` | Widevine 设备 ID，Base64 |
| `oaid` | 通常为空 |
| `platform` / `os_name` | `android` |
| `os_ver` / `os_lang` | 系统版本 / 语言 |
| `brand` / `board` / `hardware` / `model` | 机型信息 |
| `cpu_ar` | ABI 列表 |
| `app_name` / `app_ver` / `versionCode` | 目标客户端包名与版本 |
| `signatures` | 学习通 APK 签名 SHA-256；取不到时用固定值 |
| `resolution` / `dpi` | 屏幕参数 |
| `time_stamp` | 毫秒时间戳 |

iOS：`DeviceInfoBuilder.deviceInfo/encryptedDeviceInfo`。设备身份由 `InstallationIdentity` 持久化合成，保证同一安装稳定。

### 1.3 Cookie 语义（**不是** RFC 6265）

`ChaoxingHttpCookieJar.kt:15-55` 实现两层 Cookie：

1. `chaoxingCookieSession`：登录会话桶。
   - 保存自 `/fanyalogin` 的响应：**整体替换**。
   - 保存自 `/apis/login/userLogin4Uname.do` 的响应：按 name 合并。
2. `cookieStore[host]`：按 host 保存，按 name 合并。

读取规则：

- 目标 host 以 `chaoxing.com` 结尾，或为 `mobilelearn.chaoxing.com`：返回「会话桶 ∪ host 桶」，host 桶覆盖同名项。
- 其他 host：只返回 host 桶。
- `data-xxt.aichaoxing.com` 在存储/读取时被视为 `mobilelearn.chaoxing.com`。

iOS：`Core/Networking/CookieJar.swift` 完全复刻上述规则，且不依赖 `HTTPCookieStorage`。

### 1.4 主机路由

Android 的 `ChaoxingSignRoute`（`ChaoxingSignRoute.kt:19-49`）：

- `mobilelearn.chaoxing.com` → 实际请求 `data-xxt.aichaoxing.com`，并覆盖 `Host: mobilelearn.chaoxing.com`。
- `data-xxt.aichaoxing.com` → 保持 URL，覆盖 `Host`。
- 网络异常或 404 → 回退到原始 host。
- `postSignForm` 的 `Referer` 始终使用回源地址。

iOS：**直接访问 `mobilelearn.chaoxing.com`**，不做 Host 覆盖。理由与风险见 `DECISIONS.md` ADR-003、`MIGRATION_PLAN.md` 风险 R2。

### 1.5 超时、重试、重定向

- Android：OkHttp 默认超时（连接/读/写各 10s），`retryOnConnectionFailure(true)`，自动跟随重定向；无全局重试。
- iOS：`URLSession` 请求 30s、资源 60s；手动跟随 301/302/303/307/308（最多 10 跳）；302 POST 转 GET；连接失败不自动重试，由业务层决定。
- 登录 403 的处理：`preSign` 遇 403 时用持久化密码重新登录并重试一次（`ChaoxingSigner.kt:262-275`）。

---

## 2. 登录与账号

### 2.1 凭据交换

```http
POST https://passport2.chaoxing.com/fanyalogin
Content-Type: application/x-www-form-urlencoded; charset=UTF-8
```

| 字段 | 值 |
| --- | --- |
| `fid` | `-1` |
| `uname` | AES-CBC 加密后的手机号 |
| `password` | AES-CBC 加密后的密码 |
| `refer` | `https%3A%2F%2Fi.chaoxing.com` |
| `t` | `true` |
| `forbidotherlogin` | `0` |
| `validate` | 空 |
| `doubleFactorLogin` | `0` |
| `independentId` | `0` |
| `independentNameId` | `0` |

AES 参数（`ChaoxingHttpClient.kt:156, 661-668`）：

- 算法：`AES/CBC/PKCS5Padding`
- key = IV = `u2oh6Vu^HWe4_AES`（16 字节）
- 输出：标准 Base64
- 表单编码时 `+` 必须编码为 `%2B`

响应：

```json
{ "status": true, "msg2": "" }
```

`status != true` 时，`msg2` 为用户可读错误（如密码错误、账号冻结）。

iOS：`AuthService.login`。

### 2.2 用户信息与学校单位

```http
POST https://sso.chaoxing.com/apis/login/userLogin4Uname.do
Content-Type: application/x-www-form-urlencoded; charset=UTF-8

data=<RSA(Base64)>
```

响应 `msg` 关键字段：

| 字段 | 说明 |
| --- | --- |
| `uid` | 用户 ID |
| `fid` | 默认学校单位 ID |
| `name` | 姓名 |
| `uname` | 学号/用户名 |
| `pic` | 头像 URL（`http://` 替换为 `https://`） |
| `puid` | 签到用 uid |
| `schoolname` | 学校名 |
| `unitConfigInfos[]` | 多学校单位：`{fid, schoolname}` |
| `accountInfo.imAccount.password` | IM 加密密码（DES） |
| `clientId` | 设备/签名令牌，可能不存在 |

iOS：`AuthService.fetchProfile` 构造 `UserProfile`，合并 `fid` 与 `unitConfigInfos` 为 `[SchoolUnit]`。

### 2.3 登录态持久化

Android 保存：

- `phoneNumber`
- AES 加密后的 `password`（可逆，用于自动登录与分享）
- cookies（host/name/value）
- `configuredFid`、`puid`
- `deviceCode`、`isNotRandomizedDeviceCode`、`isDeviceCodeDuplicatedSignBefore`
- `uniqueId`
- `name`

iOS：`StoredSession`（`Core/Models/StoredModels.swift`）。密码字段同样是学习通传输加密格式，不是明文。

### 2.4 重新登录

- 主账号：用持久化的加密密码再次调用 `fanyalogin`。
- 代签账号：同法；成功后把新 Cookie 写回该账号（`ChaoxingHttpClient.kt:476-514`）。

---

## 3. 课程与活动

### 3.1 课程列表

```http
GET https://mooc1-api.chaoxing.com/mycourse/backclazzdata?view=json&rss=1
```

解析：

- `channelList[].content.course.data[0]`
- `name`、`teacherfactor`、`id`（courseId）
- `content.id`（classId）、`imageurl`、`schools`
- 需要同时存在 `content.course` 与 `channelList[].cataName`
- 默认图片：`https://p.ananas.chaoxing.com/star3/270_160c/669ca80d6a0c5f74835bb936a41aabca.jpg`

`result == 0` 或 `channelList == null` 视为登录过期。

iOS：`CourseService.fetchCourses`。

### 3.2 班级名 / 有效性 / 反查

| 用途 | 请求 |
| --- | --- |
| 班级名 | `GET /gas/clazz?fields=name&view=json&id=<classId>` → `data[0].name` |
| 班级是否属于当前用户 | 课程列表中存在 `content.id == classId` |
| classId → courseId | 遍历课程列表匹配 `content.id`，取 `content.course.data[0].id` |
| courseId → classId | 遍历课程列表匹配 `course.data[0].id`，取 `content.id` |

iOS：`CourseService.className/checkClassValid/courseID/classID`。

### 3.3 活动列表

```http
GET https://mobilelearn.chaoxing.com/v2/apis/active/student/activelist?fid=0&showNotStartedActive=0&courseId=<>&classId=<>
```

- 只保留 `type == 2 || type == 74` 的活动。
- 字段：`startTime`、`endTime`、`userStatus`、`otherId`、`isLook`、`type`、`activeType`、`nameOne`、`id`、`status`、`nameFour`。
- `ext` 取 `data.ext` 的 JSON 字符串，**原样**作为 `preSign` 的 `ext`。
- 状态判断以 `status` 为准：`status == 1` 为进行中，`status != 1` 为已结束；`userStatus` 不用于“已签到”判断，是否已签以 `preSign` 返回为准。

iOS：`ActivityService.fetchActivities`。多课程并发拉取，结果去重后按开始时间倒序。

### 3.4 活动详情

```http
GET https://mobilelearn.chaoxing.com/v2/apis/active/getPPTActiveInfo?activeId=<>
```

返回 `data`，常用字段：

| 字段 | 说明 |
| --- | --- |
| `otherId` | 签到类型：0 拍照/点击，2 二维码，3 手势，4 位置，5 签到码 |
| `ifNeedVCode` | 是否要求滑动验证码 |
| `openCheckFaceFlag` | 是否要求人脸 |
| `ifopenAddress` | 是否要求位置 |
| `ifphoto` | 拍照签到是否必须上传照片 |
| `ifrefreshewm` | 二维码是否动态刷新 |
| `numberCount` | 签到码位数 |
| `openCheckWeChatFlag` | 是否禁止「自动获取手势图案」 |
| `locationLatitude` / `locationLongitude` / `locationRange` | 位置签到目标与范围；`locationRange <= 0` 表示未设置范围；目标坐标缺失时可能返回 0/0，不能当作真实点 |
| `signInId` / `signOutId` / `signOutPublishTimeStamp` | 签退活动关联（`4999` 表示未发布） |

iOS：`ChaoxingSigner.getSignInfo`、`SignFlowModel.load`。

---

## 4. 签到预检

### 4.1 preSign

现代协议（Android 使用 data-xxt + Host 覆盖；iOS 使用回源域名）：

```http
POST https://mobilelearn.chaoxing.com/newsign/preSign?courseId=<>&classId=<>&activePrimaryId=<>&general=1&sys=1&ls=1&appType=15&uid=<puid>&isTeacherViewOpen=0
Content-Type: application/x-www-form-urlencoded; charset=UTF-8

ext=<活动列表返回的 ext 原样>
```

注意：`ext` 是 `addEncoded`，即不再次百分号编码（`ChaoxingSigner.kt:277-292`）。

响应处理：

- HTTP 非 2xx → 抛网络错误；403 → 重新登录后重试一次。
- body 含 `校验失败，未查询到活动数据` → 用户不在班级。
- body 含 `下次早点哦` → 已截止。
- 已签到判定（`ChaoxingSigner.kt:85-89, 193-209`）：
  - 正则 `"primaryAttend"\s*:\s*\{[^{}]*?"status"\s*:\s*(\d+)`，或
  - 正则 `signstatus\s*=\s*(\d+)`
  - 值属于 `{1,2,3,9}` 即已签到。
- 未截止且未签到 → 就绪。

iOS：`ChaoxingSigner.preSign/handlePreSign/checkAlreadySigned`。

### 4.2 analysis 握手（现代协议必须）

```http
GET https://mobilelearn.chaoxing.com/pptSign/analysis?vs=1&DB_STRATEGY=RANDOM&aid=<activeId>
```

- 从 HTML 中提取：`code='\+'([a-f0-9]+)'`。
- 再请求：

```http
GET https://mobilelearn.chaoxing.com/pptSign/analysis2?DB_STRATEGY=RANDOM&code=<code>
```

- 第二个请求不校验响应；第一个请求必须 2xx。
- 若跳过，签到可能被风控判定失败（`ChaoxingSigner.kt:312-336`）。

iOS：`postAnalysis()`。

### 4.3 旧版签到（`isOldSignVersion`）

用于部分群聊/QQ 渠道活动：

```http
GET https://mobilelearn.chaoxing.com/sign/preStuSign?activeId=<>&code=&uid=<>&courseId=<>&classId=<>&general=0&chatId=<chatId|0>&appType=0&tid=null&atype=null&sys=0
```

旧版签到不再发 `X-Requested-With` / `Referer`。

iOS：`requestPreSign` 的旧版分支；各 signer 的旧版分支。

---

## 5. 现代签到通用信封

所有现代签到都是：

1. 先把参数组织成 URL query。
2. 再把**全部 query 参数搬进 form body**，URL 去掉 query。
3. 加上：

```http
Content-Type: application/x-www-form-urlencoded; charset=UTF-8
X-Requested-With: XMLHttpRequest
Referer: <回源 preSign URL，含与 preSign 相同的 query>
```

4. `POST https://mobilelearn.chaoxing.com/pptSign/stuSignajax`

参数按代码顺序排列；重复 key 允许存在。

公共注入器（`ChaoxingSigner.kt:339-420`）：

- `courseId`
- `enc2`：服务端返回 `validate_<x>` / `checkFace_<x>` 时设置，下次请求带回。
- `validate`：滑动验证码通过后的 token。
- 人脸：`currentFaceId`、`ifCFP=0`、`faceEnc`、`faceCode`、`faceFailConfirmed=0`。

### 5.1 `location` 与 `locationResult` 的 JSON

```json
{"result":1,"latitude":39.9087,"longitude":116.3975,"address":"北京市东城区东长安街"}
```

`locationResult` 额外包含：

```json
"mockData":"{\"strategy\":0,\"probability\":-1}"
```

- 经纬度格式化为 6 位小数后再作为数字输出（末尾 0 会被省略）。
- `location` 不带 `mockData`（密码/手势/二维码使用）。
- `locationResult` 始终带 `mockData`。
- 位置随机抖动：正常 ±0.00005°，收到 `errorLocation` 后收紧为 ±0.00001°（`ChaoxingLocationSignEntity.kt:20-34`）。

iOS：`ChaoxingSigner.locationJSON`、`SignLocation`。

---

## 6. 五类签到的精确字段

### 6.1 位置签到（`otherId = "4"`）

`ChaoxingLocationSigner.kt:55-116`。

| 顺序 | 字段 | 值 |
| --- | --- | --- |
| 1 | `name` | 用户姓名 |
| 2 | `address` | 反向地理编码地址 |
| 3 | `activeId` | 活动 ID |
| 4 | `courseId` | 课程 ID |
| 5 | `uid` | puid |
| 6 | `clientip` | 空 |
| 7 | `latitude` | 抖动后的原始 Double 字符串 |
| 8 | `longitude` | 抖动后的原始 Double 字符串 |
| 9 | `fid` | configuredFid |
| 10 | `appType` | `15` |
| 11 | `ifTiJiao` | `1` |
| 12 | `validate` | 验证码 token（可选） |
| 13 | `deviceCode` | 设备码 |
| 14 | `vpProbability` | `-1` |
| 15 | `vpStrategy` | 空 |
| 16 | `enc2` | 可选 |
| 17 | `locationResult` | 带 mockData |
| 18-22 | 人脸字段 | 可选 |

旧版：`POST /sign/stuSignajax`，form 字段 `address, activeId, uid, clientip="", useragent="", latitude, longitude, fid="", ifTiJiao=1`。

### 6.2 拍照 / 点击签到（`otherId = "0"`）

`ChaoxingPhotoSigner.kt:59-144`。

| 顺序 | 字段 | 值 |
| --- | --- | --- |
| 1 | `activeId` | 活动 ID |
| 2 | `courseId` | 课程 ID |
| 3 | `uid` | puid |
| 4 | `clientip` | 空 |
| 5 | `useragent` | **空字符串** |
| 6 | `latitude` | `-1` |
| 7 | `longitude` | `-1` |
| 8 | `appType` | `15` |
| 9 | `fid` | configuredFid |
| 10 | `objectId` | 云盘 objectId（仅拍照签到） |
| 11 | `name` | 姓名 |
| 12 | `validate` | 可选 |
| 13 | `deviceCode` | 设备码 |
| 14 | `enc2` | 可选 |

图片上传：

```http
POST https://pan-yz.chaoxing.com/upload?_from=mobilelearn&_token=<token>
Content-Type: multipart/form-data

puid=<puid>
file=<uuid>.jpg (image/jpeg, JPEG quality 50)
```

token 来源：

```http
GET https://pan-yz.chaoxing.com/api/token/uservalid
→ { "_token": "..." }
```

上传前处理（`utilities/Bitmap.kt:37-82`）：

- 随机裁剪为原图 90%–99%（随机起点）。
- 随机旋转 ±5°。
- 取旋转后最大的内接矩形。
- 重新编码 JPEG 90。
- 上传时再压到 JPEG 50。

iOS：`ChaoxingSigner.signPhoto`、`CloudService.upload`、`ImageProcessing.stylize`。

### 6.3 二维码签到（`otherId = "2"`）

`ChaoxingQRCodeSigner.kt:42-188`。

二维码解析：

- `SIGNIN:` 前缀：去掉前缀，截断第一个 `-` 之前的内容，按 `&` 拆分，key 转小写，丢弃空值。
  - `aid` 或 `id` → 活动 ID
  - `code` 或 `c` → 签到码
  - `enc` → 加密参数
- HTTP URL：必须包含 `enc`；可选 `id`/`aid`、`c`。
- `enc == nil` 视为静态二维码。

签到场次：

| 顺序 | 字段 | 值 |
| --- | --- | --- |
| 1 | `enc` | 有则加在第一位 |
| 2 | `name` | 姓名 |
| 3 | `activeId` | `payload.aid ?? destination.activeId` |
| 4 | `uid` | puid |
| 5 | `clientip` | 空 |
| 6 | `location` | 无 mockData（可选） |
| 7 | `latitude` | `-1`（即使有位置） |
| 8 | `longitude` | `-1` |
| 9 | `fid` | configuredFid |
| 10 | `appType` | `15` |
| 11 | `deviceCode` | 设备码 |
| 12 | `vpProbability` | `-1` |
| 13 | `vpStrategy` | 空 |
| 14 | `courseId` | 课程 ID |
| 15 | `enc2` | 可选 |
| 16 | `validate` | 可选 |
| 17 | `locationResult` | 带 mockData（可选） |
| 18-22 | 人脸字段 | 可选 |

过期探测：

```http
GET https://mobilelearn.chaoxing.com/newsign/signDetail?activePrimaryId=<>&type=1&msg=<code>
```

`isOver == 1` 或 `signCode != code` → 过期；请求异常 → 无法判断（不阻断）。

iOS：`SignHelper.parseQRCode`、`signQRCode`、`isQRCodeExpired`。当前为「扫码一次 + 手动重新扫描」，未实现 Android 的无限轮询账号队列。

### 6.4 手势签到（`otherId = "3"`）

`ChaoxingGestureSigner.kt:43-136`。

- 图案获取：

```http
GET https://mobilewx.chaoxing.com/widget/weixin/sign/stuSignController/preSign?activeId=<>&puid=<>
```

从 HTML 中提取 `id="signCode"\s+value="([^"]+)"`。

- 图案校验：

```http
GET https://mobilelearn.chaoxing.com/widget/sign/pcStuSignController/checkSignCode?activeId=<>&signCode=<1-based点序列>
```

`result == 1` 即正确。

- 签到字段与签到码一致：`activeId, courseId, uid, clientip, lat/lon(%.6f 或 -1), appType, fid, name, signCode, deviceCode, location, locationResult, enc2, validate`。
- `openCheckWeChatFlag == 1` 时隐藏「自动获取」。

iOS：`ChaoxingSigner.fetchGestureCode/checkGestureCode/signGesture`、`PatternLockView`。

### 6.5 签到码（`otherId = "5"`）

`ChaoxingPasswordSigner.kt:40-116`。

- 位数来自 `numberCount`。
- 校验：

```http
GET https://mobilelearn.chaoxing.com/widget/sign/pcStuSignController/checkSignCode?activeId=<>&signCode=<>
```

`result == 1`。

- 签到字段：`activeId, courseId, uid, clientip, latitude(%.6f 或 -1), longitude, appType=15, fid, name, signCode, deviceCode, location, locationResult, enc2, validate`。

iOS：`signPassword/checkPasswordCode`、`PasswordSignView`。

---

## 7. 签到响应词表与错误映射

响应体是纯文本（`ChaoxingSigner.kt:422-467`）。按顺序判断：

| 响应 | 含义 | iOS 错误 |
| --- | --- | --- |
| `success` | 成功 | 返回成功 |
| `success2` | 迟到/已结束 | `.signEnded` |
| `您已签到过了` | 重复签到 | `.alreadySigned` |
| 含 `同一设备不允许重复签到` | 设备码冲突 | `.deviceCodeDuplicated` |
| `validate` / `validate_<enc2>` | 需要滑动验证码 | 设置 `signEnc2`，返回「需要验证码」 |
| `checkFace_<enc2>` | 需要人脸复核 | 设置 `signEnc2`，抛出通用错误 |
| `[face]<msg>` | 人脸拒绝 | `.face(msg)` |
| `faceFail_<n>` | 活体/人脸失败 | 自动带 `faceFailCode=n&faceFailConfirmed=1` 重试一次 |
| `签到环境异常，请重新进入签到页` | 人脸照片重复（内容相似） | 重新裁剪/旋转/压缩并上传，再算 `faceEnc`/`faceCode` 重试一次；仍失败提示换照片 |
| `同一设备不允许重复签到` | 当前账号的 `deviceCode` 已被服务端判重 | 重置**当前账号**设备码，保留会话重试一次 |
| `errorLocation_<米>` | 位置超范围 | `.wrongPosition`，并收紧抖动 |
| `fail-need-qrcode` | 缺少 enc | 通用错误（提示重新扫码） |
| `签到失败，请重新扫描。` | 二维码过期 | `.qrExpired` |
| 其他 | 未知 | `.generic(body)` |

设备码冲突时：生成新的随机设备码，写回账号，再重试一次（`ChaoxingSignHandler.kt:68-89`）。

---

## 8. 滑动验证码

### 8.1 配置

```http
GET https://captcha.chaoxing.com/captcha/get/conf?callback=cx_captcha_function&captchaId=Qt9FIw9o4pwRjOyqM6yizZBh682qN2TU&_=<ms>
```

JSONP 去除 `cx_captcha_function(` / `)` 后取 `t`。

### 8.2 取图

- `captchaKey = md5("<t><uuid>")`
- `iv = md5("<captchaId>slide<nowMs><uuid>")`
- `token = md5("<t><captchaId>slide<captchaKey>") + ":" + (t + 300000)`
- 请求：

```http
GET https://captcha.chaoxing.com/captcha/get/verification/image?callback=cx_captcha_function&captchaId=...&type=slide&version=1.1.20&captchaKey=...&token=...&referer=<preSign URL>&iv=...&_=<ms>
```

- 响应 `imageVerificationVo.shadeImage` / `cutoutImage` 为图片 URL；`token` 用响应值。

### 8.3 校验

```http
GET https://captcha.chaoxing.com/captcha/check/verification/result?callback=cx_captcha_function&captchaId=...&type=slide&token=...&textClickArr=[{"x":<int>}]&coordinate=[]&runEnv=10&version=1.1.20&t=a&iv=...&_=<ms>
Referer: <preSign URL>
```

- `error == 1` → 验证码校验失败（附 `msg`）。
- `result == true` → `extraData` 是转义 JSON 字符串，解析后取 `validate`。
- 其他 → 位置不正确，返回 `nil`。
- UI 归一化：`x = (sliderPosition / maxValue) * 280 - 8`，`maxValue = 容器宽 - 56 * (容器宽/320)`。

### 8.4 本地识别（Android）

Android 使用 `captcha.ort`（ONNX，640×640，RGB planar，`score ≥ 0.25`，NMS IoU 0.45），将预测的像素 x 直接作为 `x` 传给校验接口（`ChaoxingCaptchaPredictor.kt:58-107`）。iOS 未移植；手动滑块仍可完成签到。

---

## 9. 人脸识别

### 9.1 获取 `faceEnc`

```http
GET https://mobilelearn.chaoxing.com/pptSign/check-face-result?DB_STRATEGY=PRIMARY_KEY&STRATEGY_PARA=activeId&activeId=<>&faceResult=<JSON>
Referer: <preSign URL>
```

`faceResult`：

```json
{"currentFaceId":"<objectId>","LiveDetectionStatus":1,"collectStatus":1,"cxtime":"<ms>"}
```

若用户有 `clientId`，Android 还会：

1. 用 Chaoxing RSA 公钥对 `clientId` 做公钥运算，解密出 `{cid, sc}`。
2. 对 `LiveDetectionStatus/collectStatus/currentFaceId/cxtime/cxcid` 按 key 排序拼接 `key+value`，末尾追加 `sc`。
3. `signToken = md5(raw)`，并把 `cxcid`、`signToken` 写入 `faceResult`。

请求带 `Referer` 为回源 preSign 地址。响应 `enc` 必填，`code` 可选。签到参数追加 `currentFaceId`、`ifCFP=0`、`faceEnc`，`faceCode` 非空才带，`faceFailConfirmed=0`。

若返回 `签到环境异常，请重新进入签到页`，说明人脸照片内容重复触发了风控。客户端把选中的照片重新裁剪/旋转/压缩、上传拿到新 objectId，重新请求 `check-face-result`，替换签到表单后重试一次。

### 9.2 人脸照片

- 云盘上传：同拍照签到。
- 共享图片：`https://p.cldisk.com/star4/<objectId>/origin.jpg`
- 用户资料图：

```http
GET https://mobilelearn.chaoxing.com/v2/apis/sign/collectionfilephotoEnc?DB_STRATEGY=DEFAULT
→ data.oldObjectId
```

- 每个账号最多 15 张，记录 `useCount` / `isFailureBefore`。

iOS：`FaceService`、`FaceGalleryView`、`SignFlowModel.faceObjectID`。`signToken` 已实现：`Crypto.decryptClientID` 用 `BigUInt` 做 RSA 公钥运算，`FaceService` 按同样的 key 排序拼接并写入 `cxcid`/`signToken`。已用合成 RSA 密钥验证，真实账号尚未回归。

---

## 10. 代签用户与分享

### 10.1 分享 URL

`ChaoxingOtherUserHelper.kt:99-127`：

```text
http://cdn.aquamarine5.fun/?phone=<phone>&pwd=<encryptedPassword>&name=<name>&face=<objectId,...>&dc=<deviceCode>&uid=<uniqueId>&dm=<deviceModel>
```

- `pwd` 是学习通传输加密后的密码（可逆）。
- `face` 最多 15 个 objectId。
- `dc`/`uid`/`dm` 用于绑定分享者的设备身份。
- 无版本号、无签名。
- 当前 iOS 生成 `http://cdn.aquamarine5.fun/?...`，是为了兼容现有落地页；`cdn2` 根路径 404，`cdn` 的 HTTPS 证书为自签，暂不能直接切换。
- iOS 解析器已支持 `#fragment` 优先、旧 Query 回退；落地页迁到 HTTPS 后，`shareURL` 会自动生成 `https://.../#...`，敏感参数不再进入 CDN Query 日志。

iOS：`OtherUserService.shareURL`（补全 `dc/uid/dm`），`ShareQRSheet`。

### 10.2 导入

`ImportOtherUserActivity.kt:91-102` 与 `ChaoxingOtherUserHelper.saveOtherUser`：

1. 校验不是自己。
2. 若已存在且密码相同、人脸齐全：
   - 设备信息有更新 → `EXISTED_BUT_UPDATE_DEVICE_INFORMATION`
   - 否则 → 已存在错误。
3. 若已存在、密码相同、人脸缺失 → 补下人脸 → `EXISTED_BUT_UPDATE_FACE_IMAGES`。
4. 否则用 `pwd` 登录，抓取用户信息和新 Cookie：
   - 已存在 → 更新密码 → `EXISTED_BUT_UPDATE_PASSWORD`
   - 不存在 → 新增 → `SUCCESS`
5. 人脸从 `p.cldisk.com` 下载，最多 15 张。

iOS：`OtherUserService.save`。深链支持 `cxsignfaker://import?...`。

---

## 11. 群聊 / IM（已实现）

Android 群列表与历史消息使用 Easemob REST（`ChaoxingIMHelper.kt`），实时消息监听使用 Hyphenate SDK（`ChaoxingIMListener.kt`）：

- 取 token：`POST https://a1-vip6.easemob.com/cx-dev/cxstudy/token`
  - `grant_type=password`
  - `username=<uid>`
  - `password=DES-ECB-decrypt(imEncryptedPassword, key="SL2(M/eD")`
  - Header：`Content-Type: application/x-www-form-urlencoded`、`User-Agent: Easemob-SDK(Android) 4.9.0.1`
- 群列表：`GET /cx-dev/cxstudy/users/<username>/joined_chatgroups?detail=true&version=v3&pagenum=1&pagesize=200`
- 历史消息：`POST /cx-dev/cxstudy/users/<username>/messageroaming`（`end=-1&start=-1&queue=<chatId>@conference.easemob.com`）
- 消息体：Base64 → `Meta` protobuf → `Meta.field6` 为 `MessageBody` protobuf。
- 只处理 `attachmentType == 15`、`att_chat_course`、`atype ∈ {2,74}`。
- 签到类型由 `atypeName` 中文映射；未知类型回退到 `getPPTActiveInfo`。

iOS：群列表与历史消息使用 REST + 手写 protobuf 解码；实时消息监听使用环信官方 `HyphenateChat` 5.2.0 SDK，通过 SPM 集成。群列表支持按课程分段、搜索和同一课程下同名群合并；历史活动支持搜索、状态解析以及进行中/全部历史筛选。实现位于 `Domain/Services/IMService.swift`、`Domain/Services/IMRealtimeService.swift`、`Core/IM/EasemobProto.swift`。

---

## 12. 常量与密钥

| 常量 | 值 | 用途 |
| --- | --- | --- |
| `u2oh6Vu^HWe4_AES` | 同上 | 登录 AES key/IV |
| `QrCbNY@MuK1X8HGw` | 同上 | 设备码 AES-ECB |
| `SL2(M/eD` | 同上 | IM 密码 DES |
| `ipL$TkeiEmfy1gTXb2XHrdLN0a@7c^vu` | 同上 | UA schild salt |
| `Qt9FIw9o4pwRjOyqM6yizZBh682qN2TU` | 同上 | 验证码 captchaId |
| RSA 公钥 | `MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQC79d8...` | 设备信息加密 |
| 默认签名 | `1e27068798b6697821abbeb44a17da5483c4fb7fad7b9ce7890465ed04d0cbe0` | 设备信息 |
| 学习通签名 | 同上 | 目标客户端 |

> 这些值来自公开客户端行为，不是本项目的私密凭据。它们会随学习通更新失效。

---

## 13. 不支持/不可移植项

| 项 | Android 依据 | iOS 处理 |
| --- | --- | --- |
| `Host` 头覆盖 | `ChaoxingSignRoute` | 回源域名，风险 R2 |
| `android_id` / MediaDrm / APK 签名 | `ChaoxingDeviceInfoHelper` | 合成稳定身份，风险 R1 |
| OAID | UMeng | 无，随机设备码 |
| Baidu BD-09 / 逆地理 | 百度 SDK | MapKit + 坐标系转换 |
| ONNX 验证码 | `captcha.ort` | 手动滑块；M6 CoreML |
| Easemob SDK | Hyphenate | 实时消息使用官方 `HyphenateChat` 5.2.0；历史/群列表 REST + protobuf |
| ZXing / ML Kit | CameraX | AVFoundation 实时扫码；相册图片识别使用 Vision |
| 友盟 / Sentry | 统计与崩溃 | 不接入 |
| Stackbricks 自更新 | CDN manifest | App Store / TestFlight |
| 导出 ContentProvider | 课程数据 | 暂无，考虑 App Intents |
| 秘钥命令后门 | `ggg1215love` | **不移植** |

---

## 14. iOS 实现对照

| 协议步骤 | Swift 文件 |
| --- | --- |
| 客户端身份 / UA | `Core/Device/ClientInfo.swift`, `DeviceInfoBuilder.swift` |
| AES / RSA / MD5 / DES | `Core/Crypto/Crypto.swift` |
| Cookie | `Core/Networking/CookieJar.swift` |
| HTTP / 重定向 / 超时 | `Core/Networking/HTTPClient.swift` |
| 登录 / 用户信息 / 恢复 | `Core/Networking/AuthService.swift` |
| 会话对象 | `Core/Networking/ChaoxingClient.swift` |
| 课程 / 活动 | `Domain/Services/CourseService.swift`, `ActivityService.swift` |
| preSign / 五类签到 / 结果判断 | `Domain/Services/ChaoxingSigner.swift` |
| 验证码 | `Domain/Services/CaptchaService.swift` |
| 人脸 | `Domain/Services/FaceService.swift` |
| 云盘 | `Domain/Services/CloudService.swift` |
| 代签导入/分享 | `Domain/Services/OtherUserService.swift` |
| 编排 | `App/SignSession.swift`, `Features/Sign/SignFlowModel.swift` |

---

## 15. 变更纪律

1. 任何接口变更先改本文，附上抓包/日志证据。
2. 字段顺序、空字符串、`ext` 原样编码、`locationResult.mockData` 嵌套等「怪癖」是协议的一部分，不要“顺手修正”。
3. 错误词表是状态机输入，不是展示文案；新增响应先归类再映射。
4. 设备码/`fid`/`enc2`/`signEnc2` 都是跨请求状态，必须随账号隔离。
5. 不在日志中输出密码、Cookie、`enc`、`validate`、`faceEnc`。
