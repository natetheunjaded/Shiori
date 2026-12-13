# 构建、外置盘布局与安装

## 外置硬盘

使用 `/Volumes/data` 的 APFS 分区。该分区的物理设备通过 USB 连接；APFS 可保留 SDK 所需的符号链接和执行权限。

| 内容 | 目录 |
| --- | --- |
| 源码与 Xcode 工程 | `/Volumes/data/LightNovelLab/Shiori` |
| SDK 原始参考与兼容副本 | `/Volumes/data/LightNovelLab/Toolchains` |
| 编译对象、App、IPA、测试程序 | `/Volumes/data/LightNovelLab/Build` |
| Clang / Xcode / Python 缓存 | `/Volumes/data/LightNovelLab/Cache` |
| 构建与测试临时文件 | `/Volumes/data/LightNovelLab/Temp` |

本机的 Apple Clang 14、`ld`、`lipo`、Python 3 和 macOS 系统框架直接复用，未移动系统工具。开发脚本将 `TMPDIR` 和 Clang 模块缓存指向外置盘。需要手动命令时，可先执行：

```sh
source scripts/dev-env.sh
```

## 无完整 Xcode 的构建

```sh
python3 scripts/generate_project.py
python3 scripts/build.py
```

脚本编译每个 `.m` 文件，链接系统公开框架、Core Text 与 `libxml2`，然后将 armv7 与 arm64 合并并签名。最低系统由编译目标 `armv7-apple-ios7.0` / `arm64-apple-ios7.0` 和 Info.plist 共同指定。ARC 在编译对象时启用，链接阶段直接链接系统 Objective-C 运行时，避免依赖 CLT 缺失的旧 `libarclite`。

参数：

```sh
python3 scripts/build.py --arch armv7
python3 scripts/build.py --arch arm64
python3 scripts/build.py --sdk "/path/to/iPhoneOS.sdk"
python3 scripts/build.py --signing unsigned
```

`--sdk` 应指定包含目标架构的设备 SDK。构建脚本只生成设备 App，不生成模拟器 App。

## SDK 来源及兼容处理

已在外置盘保存两个稀疏检出的 SDK 参考仓库：

- `https://github.com/theos/sdks`，提交 `0222fd5413cf4b9af096f37b4621afa2688572f7`。
- `https://github.com/xybp888/iOS-SDKs`，提交 `4a48e5409f8ea6ac422c44d91b86fa0f8ae010ff`。

两个 iOS 10.3 镜像的链接声明各有缺项：前者的部分声明偏向 arm64，后者缺少 arm64 异常展开声明。`scripts/prepare_sdk.py` 生成独立的 `iPhoneOS10.3-compat.sdk`，保留设备架构，分别使用 ARM32 / ARM64 对应的 unwind 导出。它不改动原始 checkout，也不把 SDK 的库或私有框架打进 App。

如已有两个参考目录，只需：

```sh
python3 scripts/prepare_sdk.py
```

使用正常安装的 Xcode SDK 时通常不需要这一步。本项目源码只调用 UIKit、Foundation、CoreFoundation、CoreGraphics、CoreText、CFNetwork、ImageIO、QuartzCore 和 Security 的公开 API。

## Xcode

打开 `Shiori.xcodeproj`，选择 Shiori Scheme，设置 Bundle Identifier 和签名团队。

工程以 Xcode 7.3 可读的格式生成。要实际构建并安装到 iOS 7，请选用仍支持 iOS 7 / armv7 的 Xcode 与 SDK 组合；例如 Xcode 7.3.1 的设备工具链可用于这一代系统。当前最新版 Xcode 的最低部署要求与旧设备支持范围已改变，仅修改 Deployment Target 并不足以恢复旧设备支持。

工程的共享 Workspace 设置把 Build Products、Intermediates 和 Derived Data 指向外置盘。命令行也可明确指定：

```sh
xcodebuild -project Shiori.xcodeproj -scheme Shiori \
  -configuration Debug -sdk iphoneos \
  -derivedDataPath /Volumes/data/LightNovelLab/Cache/DerivedData \
  SYMROOT=/Volumes/data/LightNovelLab/Build/Xcode/Products \
  OBJROOT=/Volumes/data/LightNovelLab/Build/Xcode/Intermediates
```

本机目前仅有 Command Line Tools，因此未执行 `xcodebuild` / iOS 模拟器运行。

## 签名与安装

默认输出 `Build/Shiori-iOS7-8-AppSync.ipa`，供越狱＋AppSync 设备在 Filza 或安装工具中使用。签名使用 SHA-1，包含 `application-identifier=org.shiori.reader` 和 `get-task-allow=true`。两个架构都检查 entitlement；打包后再次解压验证签名。

原 `Shiori-unsigned.ipa` 在 iOS 8.4 实机返回 `ApplicationVerificationFailed: Application is missing the application-identifier entitlement.`；新版同机安装成功。不要继续把旧包当作修复包测试。非越狱设备需使用下面的开发证书方式。

若有开发证书和匹配的 provisioning profile，可以传入：

```sh
python3 scripts/build.py \
  --identity "iPhone Developer: Your Name (...)" \
  --profile "/external/path/profile.mobileprovision"
```

脚本会根据 profile 中的 entitlement 签名，输出 `Shiori-signed.ipa`。Profile 的 App ID 需要匹配 `org.shiori.reader`；使用不同 Bundle ID 时同时修改 Info.plist 与工程生成脚本。`--identity` 和 `--profile` 需一起传入。

本地已有 libimobiledevice 工具时可执行实际设备安装检查：

```sh
python3 scripts/device_install_check.py
```

该脚本安装项目的 IPA，查询应用注册结果，并将报告、包 SHA-256 与相关安装日志保存到外置盘 `Build/DeviceDiagnostics`。默认复用外置盘上已有的 Legacy-iOS-Kit 工具，也可用 `--tools` 指定工具目录。检查不会卸载应用或清除书架。

## 检查

```sh
python3 scripts/test.py
python3 scripts/verify_artifact.py
python3 scripts/test_online.py
```

测试程序和临时数据都位于外置盘，测试结束删除的是自己创建的临时样例，不接触用户书架。`verify_artifact.py` 检查两种架构、最低系统、原生阅读依赖、旧系统签名、entitlement、资源、执行权限和 IPA 解压后的签名完整性。

网络测试使用 `Build/NetworkDiagnostics` 中的匿名响应与证书链。若这些文件尚不存在，先执行 `python3 scripts/probe_online.py`。在线请求检查使用同一份生产 Objective-C 传输代码，不访问登录凭据。
