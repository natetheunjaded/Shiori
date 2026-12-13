# 参考记录

检索日期：2026-11-29。实现为本工程独立编写的 Objective-C / UIKit 代码，没有复制 Flutter / Rust / Go / Kotlin 实现或第三方封面。

| 项目 | 实际参考内容 |
| --- | --- |
| [niuhuan/wild](https://github.com/niuhuan/wild) | README 功能清单：阅读、分组书架、搜索历史、分类、排行榜、账号、签到。参考 `rust/src/wenku8/client.rs` 的公开 URL、GBK 编码与页面结构，按原生架构重写。检索时主分支提交为 `a7d72716b623a7cbcb73aa95abfb737ac61ead84`。Wild 使用 GPL-3.0。 |
| [pierre0210/wenku8-api](https://github.com/pierre0210/wenku8-api) | `cmd/wenku8-api/main.go` 路由及 `internal/api` 返回结构；实现可选 REST 适配器。提交 `cdc8e2a36a503f20e4d44b93e13feba42cf27c84`。没有假设存在搜索 / 登录 API。 |
| [wzk0/python-wenku8-api](https://github.com/wzk0/python-wenku8-api) | README 中的排行榜类型、网站路由与搜索类型；该项目 MIT 许可。 |
| [gedoor/legado](https://github.com/gedoor/legado) | 借鉴用户熟悉的精细排版思路：独立边距、字距、行高、缩进及阅读主题。本次访问时原仓库只剩公告，无法核对历史源码；没有宣称移植该项目的阅读引擎或书源系统。 |
| [MewX/light-novel-library_Wenku8_Android](https://github.com/MewX/light-novel-library_Wenku8_Android) | 1.2.0 网络排查参考旧公开 API 路由与当前 transport 文档；当前 API 核心是私有子模块，未接入其受限 relay。没有复制 Android 实现。检索提交 `304d3784596616a0a316c7bb512828b1b114b8f0`。 |
| [ISRG Root X1](https://letsencrypt.org/certs/isrgrootx1.pem) | 旧系统补充公开信任根；应用固定指纹，验证范围限定文库域名并继续检查域名与有效期。 |

用户没有指定“wenku8api”的精确仓库 URL，当前采用可检索到的 `pierre0210/wenku8-api` 作为 REST 协议参考，同时提供网站直连解析。若目标仓库是另一个同名项目，可在 `SHClient` 与 `SHHTMLParser` 中增加适配，不影响 UI 和本地阅读层。

## REST 对应关系

```text
GET /novel/index/1234
{
  "index": {
    "title": "作品名",
    "author": "作者",
    "cover": "https://.../cover.jpg",
    "volumeList": [
      {"title": "第一卷", "vid": 99,
       "chapterList": [{"title": "序章", "cid": 10001}]}
    ]
  }
}

GET /novel/chapter/1234/1/1
{"chapter":{"title":"序章","cid":10001,"content":"正文","urls":["https://.../image.jpg"]}}
```

章节 URL 使用卷 / 章的顺序号，缓存及阅读记录使用 `cid`。这两个编号不能混用。

## 原创资源

`SampleLibrary.json` 中的小说和图标为本工程创建。原生界面使用系统控件；书架缺少封面时显示本地文字封面。
