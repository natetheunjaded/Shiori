# iOS 8 / 9 在线连接修复（1.2.0）

## 这次故障的实际原因

2026-11-29 使用匿名请求核对得到：

| 请求 | 实际结果 | 处理 |
| --- | --- | --- |
| `https://www.wenku8.net/modules/article/toplist.php?...` | Cloudflare 403，响应含 `cf-mitigated: challenge` | 明确识别浏览器验证；默认线路改为 `www.wenku8.cc` |
| `.cc` 网站路由附带 `charset=gbk` | 多个接口返回 nginx 403 | 移除该参数，仍按响应字节识别 UTF-8 / GB18030 |
| `.cc/book/1.htm`、目录、正文 | HTTP 200，可解析真实内容 | 直接在原生阅读器使用 |
| `.cc` 排行榜 / 搜索 / 分类 | 未登录时跳转登录页 | 显示登录入口，不当作空结果或服务器错误 |
| `https://app.wenku8.com/api.php` | 证书名称为 `s1.n9z.net`，与 `app.wenku8.com` 不匹配 | 保留校验，不信任该错误证书 |
| `http://app.wenku8.com/api.php` | 请求返回 `0` | 明确显示旧接口拒绝；不报告签到成功 |

403 和证书错误不来自同一个原因。补根证书不能让 Cloudflare 403 自动消失；关闭证书校验也不能恢复被服务器拒绝的接口。

## 用户操作

1. 安装 `Build/Shiori-1.2.0-iOS7-8-AppSync.ipa`，版本为 **1.2.0 / Build 3**。本地书架和阅读记录保留。通用路径 `Build/Shiori-iOS7-8-AppSync.ipa` 也指向本次构建的相同内容。
2. 打开“更多 → 网络与接口”，线路选择 `https://www.wenku8.cc`。升级时会自动迁移旧默认 `.net` 地址；切换网站后需重新登录。
3. 点击“检查连接”。作品详情、分卷目录和正文应显示连接正常；排行榜在未登录时显示“连接正常，需要登录”。
4. 在“更多 → 文库账号”填写账号、密码及新验证码。原生登录使用当前表单的实际提交地址 `/login.php?do=submit`，登录后再请求用户资料确认会话。
5. 返回发现 / 搜索页面后重试。未登录的情况下，也可使用“搜索 → 书号”打开公开作品详情及目录。

设备日期必须正确，因为证书验证包含有效期检查。无需为了本 App 修改系统全局证书信任。

## 旧系统 HTTPS

`SHNetworkPolicy` 在应用自己的 NSURLSession 内补充 ISRG Root X1，来源为：

`https://letsencrypt.org/certs/isrgrootx1.pem`

证书 DER 的 SHA-256 指纹：

```text
96:BC:EC:06:26:49:76:F3:74:60:77:9A:CF:28:C5:A7:
CF:E8:A3:C0:AA:E1:1A:8F:FC:EE:05:C0:BD:DF:08:C6
```

仅在文库域名范围内追加该公开根；仍通过 `SecPolicyCreateSSL` 与 `SecTrustEvaluate` 检查域名、证书链及有效期。不使用接受所有证书的回调，不将叶证书当根信任，也不自动将账号登录降级为 HTTP。

独立“网站登录／验证”使用系统网页视图，其 HTTPS 信任由系统处理。旧系统如仍在这个页面遇到证书错误，请使用原生账号表单；网站的现代 Cloudflare 验证也可能不支持旧浏览器。

## 签到范围

旧版本把参考实现中的 HTTP 端点直接改成 HTTPS，这是错误的：该服务器没有提供匹配 `app.wenku8.com` 的证书。

1.2.0 将签到地址变为可配置，保留“旧签到 HTTP 兼容”开关，默认关闭。开启后只发送签到请求，不发送账号密码；HTTP 请求没有加密。如果服务器返回 `0`，表示拒绝旧请求；返回 `4`，表示移动接口未识别登录会话。网页登录和旧移动 API 的会话不保证互通。

本次没有文库真实账号，未验证登录后的排行榜、云书架或签到成功，不能宣称签到已恢复。新版本修复了错误 HTTPS 地址和错误提示；服务器侧的接口授权／登录要求必须通过有效会话或受支持的接口解决。

## 已验证

- 生产 NSURLSession 传输在 macOS 直接匿名请求 5 项：书籍信息、完整目录、章节正文、验证码、排行榜登录跳转，全部符合预期。
- 23 项网络与真实响应检查：Cloudflare 分类、HTTP 错误、当前登录 form action、同源密码提交、会话确认、详情／目录／正文解析、签到错误码、根证书链验证，以及错误域名和过期证书拒绝。
- 原有 30 项数据与解析检查、31 项 Core Text 阅读检查。
- 新包维持 iOS 7.0、armv7 / arm64 和 AppSync 签名。最终设备安装结果见 `Build/DeviceDiagnostics/`。

抓取的响应、证书链和结果在外置盘 `Build/NetworkDiagnostics/`，没有保存账号密码。重跑实时检查：

```sh
python3 scripts/probe_online.py
python3 scripts/test_online.py
python3 scripts/test.py
```
