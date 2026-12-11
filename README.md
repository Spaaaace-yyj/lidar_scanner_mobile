# Lidar Scanner Mobile

面向小米 14 的横屏 Flutter 扫描终端，通过 **USB Android Open Accessory（AOA）** 控制 Ubuntu 上的 MID360 Agras / Point-LIO 扫描仪。所有原始数据和算法仍在电脑运行，手机负责操作与实时三维预览。

配套电脑端：[Spaaaace-yyj/lidar_scanner](https://github.com/Spaaaace-yyj/lidar_scanner)。必须使用带 AOA 支持的版本。Qt 模式与手机模式互斥，电脑原有功能保留。

![横屏三维界面 · Android 模拟器合成场景](docs/images/mobile-demo.jpg)

软件自动验证已通过，详见 [交付记录](docs/DELIVERY.md)。[下载本版 APK 和测试报告](https://github.com/Spaaaace-yyj/lidar_scanner_mobile/actions/runs/48803708145/artifacts/16534546168)，登录 GitHub 后解压，选择 `build/app/outputs/flutter-apk/app-release.apk` 安装。截图来自软件 GPU 模拟器，真机帧率按验收清单记录。

## 功能

- 雷达驱动启动、停止、手动重启；新建项目、开始建图、结束保存。
- 项目列表、重命名、移入电脑回收站、完整项目导出到电脑。
- 查看完整地图 / Point-LIO PCD 分片，回放点云和里程计，支持暂停、倍速及拖动进度。
- GLES 3.0 原生三维视图：单指旋转、双指平移/缩放、双击适配、跟随里程计、俯视、高度/强度着色。
- 全屏预览保留连接/雷达/采集状态与结束保存入口，侧边菜单管理项目和设备。
- USB 拔线、锁屏或退出 App 后 **电脑继续扫描**；重连同步状态和当前点云。雷达断联/重启按电脑既有规则结束项目，需重新新建项目。

手机默认最多 80,000 预览点，电脑约 4 Hz 更新地图，渲染和手势独立运行。XYZI 二进制直接进入 Android 原生 GLES，不经 Flutter JSON/Base64。实际 FPS、MB/s 在画面左下角显示。流畅度需用实际数据和手机验收，不能用 USB 标称带宽代替性能测试。

长时间大范围建图请同步更新电脑后台和本App；新版预览、USB状态及手机位姿均避免积压旧数据，画面新增地图Hz和接收至显示耗时。性能复测请使用 [release APK](docs/BUILD_UBUNTU.md#真机扫描请安装release版)：断开 `flutter run` 后再开图标仍然是debug版本。

## 第一次运行

### 1. Ubuntu 电脑

```bash
cd ~/Code/HBUT2025_rm_vision/lidar_scanner
git pull
./scripts/install_dependencies.sh
./build.sh
./scripts/install_aoa_rules.sh
# id -nG 已含 plugdev 则无需注销；首次加组未生效时重新登录，再拔插数据线
./scripts/start_mobile_service.sh
```

小米14可能枚举为 `18d1:4e11`。若一直显示“连接你的扫描仪”且无授权提示，请更新电脑仓库、运行 `./build.sh` 并重新安装USB规则后拔插；手机APK无需为此重编译。详细判断见 [USB AOA排查](docs/BUILD_UBUNTU.md#6-usb-aoa-排查)。

关闭已运行的 Qt 窗口/后台后再运行手机模式。切回桌面：在服务终端 Ctrl+C，等待保存完成，再运行 `./scripts/start_scanner.sh`。两个入口争用同一模式锁，不能同时控制设备。不要用 sudo 运行扫描服务。

### 2. 编译安装手机 App

固定开发基线：**Ubuntu 22.04、Flutter 3.35.7、Dart 3.9、JDK 17、Android SDK Platform 36 / Build Tools 36.0.0**。不要求手机系统是 Android 36；最低支持 API 26，目标 API 36。HyperOS 3.0.307.0 的底层 Android 版本请在真机验收时记录。

完整配置见 [Ubuntu / VSCode 编译指南](docs/BUILD_UBUNTU.md)。如果已经有 Flutter：

```bash
flutter --version
flutter doctor -v
flutter doctor --android-licenses
cd ~/Code/HBUT2025_rm_vision
git clone https://github.com/Spaaaace-yyj/lidar_scanner_mobile.git
cd lidar_scanner_mobile
flutter pub get
flutter analyze
flutter test
adb devices
flutter devices
flutter run -d <flutter_devices列出的设备ID>
```

不输入尖括号，替换为实际 ID。VSCode 安装 Flutter 扩展，打开本仓库，选择“小米 14 · USB AOA”，按 F5。

推荐完成安装后直接点手机桌面 App，避免依赖调试会话：

```bash
flutter build apk --release --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

默认 release APK 使用本机 debug 签名，仅供开发测试；正式签名配置见编译指南。GitHub Actions 每次提交执行分析、测试、ARM64 APK 构建并提供 `lidar-scanner-mobile-apks` artifact，需要登录 GitHub 下载解压安装。

### 3. 扫描

电脑启动手机模式 → 手机用数据线连接电脑 USB host 口 → 同意 USB 配件授权/打开 App → 启动雷达 → 等待雷达在线 → 新建项目 → 开始建图。初始化保持设备静止。完成后点击“结束保存”，等待保存完成再断电。

AOA 无须 USB 网络共享、ADB 转发或网络权限。开发安装可启用 USB 调试；生产使用不依赖 ADB。手机重枚举后通常为 `18d1:2d00` 或 `18d1:2d01`（含 ADB）。如果 AOA 切换导致 `flutter run` 断开，安装 APK 后直接打开使用。不要同时使用 MTP 文件传输与 AOA。

## 开发与交付文档

- [需求与范围](docs/REQUIREMENTS.md)
- [架构和模式切换](docs/ARCHITECTURE.md)
- [USB 协议 LSAO/1](docs/USB_PROTOCOL.md)
- [横屏交互说明](docs/UX.md)
- [配置、编译、安装与故障排查](docs/BUILD_UBUNTU.md)
- [测试与真机验收](docs/ACCEPTANCE.md)
- [本次交付与构建证据](docs/DELIVERY.md)

界面演示：`flutter run --dart-define=SCANNER_DEMO=true`。明确标注合成数据、不连接电脑、不生成真实录包；演示不能验证 USB AOA 或建图质量。

不包含后端地图优化、摄像头/彩色重建、手机独立运行 ROS、完整项目下载到手机。PCD 与项目回放由电脑读取，手机接收有界预览；导出操作明确是导出到电脑。

## 协议与开源

本项目采用 [BSD-3-Clause](LICENSE)。Flutter、Android 和 Gradle 的相关许可见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。雷达社区驱动和 Point-LIO 的来源及各自协议沿用电脑仓库的 `THIRD_PARTY_NOTICES.md`，本仓库不复制这些算法源码。
