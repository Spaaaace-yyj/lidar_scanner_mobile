# v0.2 交付记录

日期：2026-12-11。交付对象：Ubuntu 22.04 / ROS 2 Humble 扫描仪和小米 14 手机终端。

软件自动验证通过；小米 14 / HyperOS 3.0.307.0 的实际 AOA 连接、持续扫描及性能按 [真机验收清单](ACCEPTANCE.md) 现场确认。

## 长时间扫描预览延迟修复 · 2026-12-11

运行时代码基线：手机 [`8abec57`](https://github.com/Spaaaace-yyj/lidar_scanner_mobile/commit/8abec5792e49f4bacfe5449a408ee8ae7a77ecad)，电脑 [`47cca7a`](https://github.com/Spaaaace-yyj/lidar_scanner/commit/47cca7aa4c450db0cd8c9a652b3f37af40090c26)。本次文档提交仅补充验证记录与APK下载链接，运行时代码与上述基线一致。

手机每次GLES绘制只消费最新位姿，避免旧Handler任务积压；项目重置和轨迹同步使用有界邮箱。新增地图快照更新Hz、手机接收至显示耗时，IMU明确标为观察端频率。电脑预览改为独立线程与连续点槽缓存，USB位姿/状态只保留最新值；完整数据保存绕过显示队列。

[AndroidCI](https://github.com/Spaaaace-yyj/lidar_scanner_mobile/actions/runs/48803708145)已通过静态检查、7项Flutter测试、7项原生JVM测试、ARM64 debug/release APK和Android35模拟器原生GLES/横屏界面验收。[本次APK与报告](https://github.com/Spaaaace-yyj/lidar_scanner_mobile/actions/runs/48803708145/artifacts/16534546168)包含16.4MB release APK；[模拟器验证产物](https://github.com/Spaaaace-yyj/lidar_scanner_mobile/actions/runs/48803708145/artifacts/16534136179)包含截图和日志。

[电脑CI](https://github.com/Spaaaace-yyj/lidar_scanner/actions/runs/48803627915)通过65项后台测试、7项构建环境测试、35万点满缓存基准、完整Humble构建、ROS关闭、Qt操作和Point-LIO/MCAP合成输入流程。开发环境快照由约171ms降至1–2ms量级，属于CPU微基准，不代表小米14实测端到端延迟。

请同时更新电脑和手机，并按 [release安装说明](BUILD_UBUNTU.md#真机扫描请安装release版) 用相同路线复测至少10分钟。断开Flutter再点图标仍是debug版本；本次Android模拟器和合成测试不代替真机长时间扫描性能验证。

## 功能基线

- 电脑提供两个互斥入口：Qt 桌面模式和 USB AOA 手机模式。既有 Qt、ROS 建图和项目数据保存功能继续使用同一个后台状态机。
- 手机横屏界面控制雷达启动、停止、重启，以及新建项目、开始建图和结束保存。
- 项目列表、打开、重命名、回收站、完整项目导出到电脑；完整地图和 Point-LIO PCD 分片查看，项目回放、暂停、倍速和时间定位。
- 原生 GLES 三维纹理，支持旋转、平移、缩放、适配、俯视与里程计跟随；全屏保留状态、菜单和结束保存入口。
- 手机拔线、锁屏或退出界面后电脑继续扫描；重连同步当前项目、状态、PCD 上下文和点云。雷达断联或重启会结束项目并保存已有数据，后续需要新建项目。

电脑代码基线：[188b5d2](https://github.com/Spaaaace-yyj/lidar_scanner/commit/188b5d20b10456a8995b1749bdc67225814b4b33)。
手机代码基线：[af6a15e](https://github.com/Spaaaace-yyj/lidar_scanner_mobile/commit/af6a15ed53effdbcb61aaebddc0e1be560c31420)。
最终交付补充文档、截图和本次构建使用的依赖锁，运行时代码与上述基线相同。

## 验证证据

| 项目 | 结果 |
|---|---|
| Flutter 格式与静态分析 | 通过，无分析问题 |
| Flutter 控制和小屏界面测试 | 7 项通过，包括断线不重复提交、全屏保存入口、菜单可达、回放滑块稳定 |
| Kotlin 协议测试 | 5 项通过，包括跨语言 golden、碎片组帧、长度边界、CRC、截断和 USB 包边界 |
| Android 模拟器集成 | API 35 / Pixel 6 模拟器通过：60,000 点原生渲染、建图操作、全屏及视角控制 |
| ARM64 APK | debug 和 release 构建通过，优化版约 16.4 MB |
| 电脑后台与构建环境 | 48 项后端测试、7 项环境测试通过 |
| Ubuntu / Humble 完整软件链路 | 完整工作空间构建、Qt/VTK 流程、MCAP 和实际 Point-LIO 程序的合成输入测试通过 |
| 小米 14 真机 / 真实雷达 | 待现场验收 |

[手机完整 CI](https://github.com/Spaaaace-yyj/lidar_scanner_mobile/actions/runs/48721544734) · [电脑完整 CI](https://github.com/Spaaaace-yyj/lidar_scanner/actions/runs/48721828822)。
[APK 和测试报告](https://github.com/Spaaaace-yyj/lidar_scanner_mobile/actions/runs/48721544734/artifacts/16490633254) · [原始模拟器截图及日志](https://github.com/Spaaaace-yyj/lidar_scanner_mobile/actions/runs/48721544734/artifacts/16490603500)。GitHub 产物按其保留期托管，需要登录下载。

![Android 模拟器中的横屏三维界面](images/mobile-demo.jpg)

截图来自软件 GPU 模拟器，使用合成场景；文档图按比例缩小。小米 14 的实测帧率、USB 吞吐、温度和响应延迟在 H12 记录。

## 安装包与构建环境

包名：`com.spaaaace.lidar_scanner_mobile`，版本 0.2.0 / versionCode 1，ABI 为 arm64-v8a。最低 API 26，目标及编译 SDK 36。HyperOS 版本与 Android API 分别记录。

本次 CI 优化版 APK：

- 文件：`build/app/outputs/flutter-apk/app-release.apk`
- 大小：16,428,301 bytes
- SHA256：`1fe20906c80caebf44e86f369ddc969b8c010ac95bfbd6658a64d8f642b2544a`

固定构建基线：Flutter 3.35.7、Dart 3.9、JDK 17、Android SDK 36 / Build Tools 36.0.0、Gradle 8.13、AGP 8.9.1、Kotlin 2.1.0。`pubspec.lock` 来自上述通过验证的构建。默认 APK 为开发测试签名，正式签名步骤见 [编译指南](BUILD_UBUNTU.md)。

## 使用与验收边界

电脑先关闭 Qt 模式并等待保存结束，再运行 `./scripts/start_mobile_service.sh`。手机安装 APK 后直接打开，连接数据线并允许 USB 配件访问。开发安装可用 ADB，日常 AOA 操作无需 IDE。

所有原始数据、录包、完整 PCD 和里程计保存在电脑；手机接收有界预览。“导出到电脑”复制到电脑目录。手机项目/PCD 查看及回放需要电脑在线。桌面原有离线查看功能继续可用。

本期范围不含地图后端优化、摄像头、彩色重建、手机独立 ROS 或完整项目下载到手机。软件测试已覆盖模拟掉线和保存流程；实际线材、USB 角色/权限、HyperOS 行为、长时间采集及地图质量按 H01–H14 验收。
