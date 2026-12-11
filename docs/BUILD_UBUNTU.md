# Ubuntu 22.04 / VSCode / 小米 14 开发指南

## 1. 检查已有环境

在普通终端执行，建议先 `conda deactivate`，避免 Java、Python 和 SDK 路径混用。手机端不依赖 ROS Python；电脑端必须使用 Ubuntu 系统 Python 3.10。

```bash
which flutter
flutter --version
which java
java -version
flutter doctor -v
adb version
```

项目固定 Flutter **3.35.7**。有其他版本时可并存安装，不覆盖原有 SDK：

```bash
sudo apt update
sudo apt install -y git curl unzip xz-utils zip libglu1-mesa openjdk-17-jdk android-sdk-platform-tools
mkdir -p ~/development
git clone --branch 3.35.7 --depth 1 https://github.com/flutter/flutter.git ~/development/flutter-3.35.7
export PATH="$HOME/development/flutter-3.35.7/bin:$PATH"
export JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
flutter --version
flutter config --jdk-dir="$JAVA_HOME"
```

把 PATH 加入 `~/.bashrc`，打开新终端后生效；arm64 电脑需调整 JDK 路径。已有 SDK 的目录不同就使用自己的路径，勿盲目复制不存在的目录。网络慢时可按 [Flutter 中国网络配置](https://docs.flutter.dev/community/china) 配置官方说明的镜像；项目无第三方 Dart 包依赖。

## 2. Android SDK

已有 Android Studio：打开 SDK Manager，安装 SDK Platform 36、Build Tools 36.0.0、Platform Tools、Command-line Tools (latest)。不需要创建 NDK/C++ 环境。

无 Android Studio：从 [Android 官方下载页](https://developer.android.com/studio#command-tools) 下载 Linux Command-line Tools，解压为 `~/Android/Sdk/cmdline-tools/latest/bin/sdkmanager`。不要多套一层 cmdline-tools 目录。

```bash
export ANDROID_HOME="$HOME/Android/Sdk"
export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"
sdkmanager 'platform-tools' 'platforms;android-36' 'build-tools;36.0.0'
sdkmanager --licenses
flutter config --android-sdk "$ANDROID_HOME"
flutter doctor --android-licenses
flutter doctor -v
```

按提示阅读并接受实际需要的许可。`flutter doctor` 的 Chrome/Linux desktop 部分可未配置，Android toolchain 必须通过。Gradle 使用 8.13、AGP 8.9.1、Kotlin 2.1.0，首次下载较久。

## 3. VSCode

安装 `Dart-Code.flutter`（自动包含 Dart 扩展），打开仓库根目录。命令面板 `Flutter: Change SDK` 选择 3.35.7。状态栏选择小米设备。仓库已提供 `.vscode/launch.json`：真实 AOA 和合成界面演示两个配置。

```bash
flutter pub get
flutter analyze
flutter test
```

仓库包含本次通过 CI 的 `pubspec.lock`，项目仅依赖 Flutter SDK 与官方测试包；使用固定 Flutter 3.35.7 执行 `flutter pub get`。升级 Flutter 前重新执行全部测试，不在日常调试时直接 `flutter upgrade`。

## 4. 小米 14 安装

开发者选项启用 USB 调试，按 HyperOS 实际提示开启 USB 安装权限；电脑第一次连接后允许调试 RSA 授权。若没有弹窗，检查数据线是否仅充电、电脑 USB 权限及 `adb devices` 的 unauthorized 状态。

```bash
adb devices
flutter devices
flutter run -d 实际设备ID
```

VSCode F5 等同于运行当前选择的配置。USB AOA 模式切换会重新枚举设备，某些系统上 ADB/热重载会断开；先停止电脑 AOA 服务完成 APK 安装，再启动服务并在手机手动打开 App。**真实扫描推荐独立 APK，不依赖 IDE 会话。**

构建开发/优化测试包：

```bash
flutter build apk --debug --target-platform android-arm64
flutter build apk --release --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

也可 `flutter install --release -d 实际设备ID`。卸载会清除 App 配件授权和偏好设置，不会影响电脑项目。不同电脑/CI 的 debug 签名不同，如提示 `INSTALL_FAILED_UPDATE_INCOMPATIBLE`，卸载旧测试 App 后再装；正式使用配置自己的固定签名。

## 5. 正式签名

默认 release 使用 debug key，仅便于真机性能测试。需要正式分发时创建自己的密钥，不提交密钥或密码：

```bash
keytool -genkeypair -v -keystore "$HOME/lidar-scanner-release.jks" -keyalg RSA -keysize 2048 -validity 10000 -alias scanner
```

创建被 git 忽略的 `android/key.properties`：

```properties
storeFile=/home/你的用户名/lidar-scanner-release.jks
storePassword=你的密码
keyAlias=scanner
keyPassword=你的密码
```

重新构建 release 并妥善备份密钥；升级安装必须使用相同签名。

## 6. USB AOA 排查

电脑先执行 `./scripts/install_aoa_rules.sh`；安装 `python3-usb libusb-1.0-0`。检查 `id -nG` 包含 plugdev；已包含时不必再次注销，首次加组且未生效时重新登录或用 `newgrp plugdev` 打开新终端。运行服务的终端要属于同一登录用户，不用 sudo。

```bash
lsusb
/usr/bin/python3 -c "import usb.core; print([(hex(d.idVendor),hex(d.idProduct)) for d in usb.core.find(find_all=True)])"
```

- 切换前默认识别小米 VID `2717` 和小米14实机的 `18d1:4e11`。后者在 `lsusb` 中可能显示旧名称“Google Inc. Nexus One”，不代表手机型号改变。若电脑仍仅显示 `backend ready` 而无USB阶段日志，先关闭服务，在电脑仓库执行 `git pull`、`./build.sh`、`./scripts/install_aoa_rules.sh`，拔插后重新启动手机模式。此修复无需更新手机APK。
- 其他手机核实 `lsusb` 后，可用 `./scripts/start_mobile_service.sh --usb-vendor 0x实际VID` 覆盖探测列表，并为该设备补充udev权限。
- 切换后应为 `18d1:2d00` / `18d1:2d01`；主机只占用 interface 0，不占用 ADB interface。
- 无权限：重载udev并拔插；若当前终端尚无plugdev组则重新登录或用newgrp。检查终端AOA日志，不要以root运行整个扫描程序。
- 正常电脑日志应显示发现手机、AOA协议版本与切换请求、识别 `18d1:2d00/2d01`、打开接口0和App握手完成。停在哪一步，就保留该次启动到拔插后的完整 `[USB AOA]` 输出及 `lsusb` 输出排查。
- 手机未弹 App/授权：先手动打开 App，点菜单“重新连接 USB”，重新拔插。检查 `android.hardware.usb.accessory` 支持：`adb shell pm list features | rg usb`。
- 未检测到 accessory：电脑服务必须已经启动，USB-C 连接需电脑为 host，关闭 OTG 反向角色；部分线材/集线器限制角色。先用短的已知可传数据的 USB-A→C 线确认，再测试 C→C。
- 手机能充电不代表数据/角色正确。AOA 不能保证所有 HyperOS/Android 组合都可用，以真机枚举和验收记录为准。
- USB断开只中断控制视图，**不要反复点开始扫描**。重连后看电脑状态；丢失响应的指令可能已经执行，App 不自动重发。

在开发设备记录 `adb shell getprop ro.build.version.release`、`adb shell getprop ro.build.version.sdk` 和 HyperOS 版本。项目不把 HyperOS 版本直接当作 Android 版本。

## 7. 日常命令

### 真机扫描请安装release版

`flutter run` 默认安装debug APK。断开Flutter、再点手机图标，仍是同一个debug APK，不会自动变为release。性能验收建议先保存并关闭电脑手机服务，拔插恢复普通ADB连接，然后在本仓库执行：

```bash
git pull --ff-only
flutter pub get
flutter build apk --release --target-platform android-arm64
adb devices
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

安装完成后启动电脑手机模式，打开手机App并重新连接AOA。也可以用 `flutter run --release -d 手机序列号` 安装运行；AOA切换可能让调试连接断开，不代表扫描服务停止。

大范围建图延迟的修复还需要电脑仓库更新后运行 `./build.sh`，仅换release不能替代该修复。新版电脑把预览移出ROS回调、USB状态/位姿保留最新值；手机渲染每帧消费最新位姿，避免旧路径积压。

画面显示的FPS是重绘速度，地图Hz才是新点云实际更新率。“接收至显示”是手机收到完整点云到GPU上传之间的等待，不是完整端到端延迟。“IMU观测”是电脑观察回调频率，须与录包/真实驱动输出一起判断。

### 常用检查

```bash
dart format lib test integration_test
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm64
cd android
./gradlew app:testDebugUnitTest --no-daemon
```

只在缓存/SDK 版本切换后必要时 `flutter clean && flutter pub get`。电脑 Qt 和真实 ROS 建图验证位于配套电脑仓库 CI，不能用手机 Demo 测试替代。
