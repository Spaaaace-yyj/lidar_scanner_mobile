# 测试与真机验收

## 自动验证

电脑测试包含：原有项目保存/PCD/回放/故障恢复、协议碎片/边界/CRC、Python/Kotlin一致的golden、会话去重/迟到请求拒绝、手机断线扫描继续/重连快照/最终保存、模式锁互斥、目录边界。完整ROS/Qt/VTK/MCAP和真实Point-LIO链路沿用电脑仓库CI。合成原始传感器输入不能证明实机地图精度。

手机CI执行 Flutter静态分析、controller/widget小屏测试、ARM64 debug/release APK、Kotlin纯JVM协议测试。没有插入真实小米14前，不能将CI通过写成“AOA真机通过”。最终构建记录见GitHub Actions与交付记录。

本次开发环境不能直接连接用户手机；以下测试需用户按设备逐项执行并反馈日志/版本。USB连接兼容性、实测FPS/延迟/功耗、真实雷达扫描质量仍属硬件验收。

## 真机记录表

| 项目 | 记录 |
|---|---|
| 手机 | 小米14 |
| HyperOS | 3.0.307.0 |
| Android版本 / API | `adb shell getprop ro.build.version.release` / `...sdk` |
| 电脑CPU / RAM | 待记录 |
| USB线 / 端口 / 枚举速度 | 待记录，`lsusb -t` |
| 电脑 / 手机提交 | 填本次使用的SHA |
| 环境 | Ubuntu22.04 + ROS2 Humble，系统Python3.10 |

## 执行清单

| ID | 操作 | 通过条件 |
|---|---|---|
| H01 | 安装APK，启动电脑手机模式，插线授权 | lsusb为18d1:2d00/01，App显示USB连接，手机无需网络共享 |
| H02 | 电脑手机模式运行时启动Qt；反向再测 | 第二模式被拒绝，当前采集不被停止；包括指定另一项目目录的情况 |
| H03 | 手机启驱动、新建、开始；初始化保持静止 | 雷达/IMU状态清楚，实时点云/里程计/时长增加 |
| H04 | 活跃扫描拔USB 30秒，再重插 | 同一active_project，归档点数/时长持续增加，重连恢复地图，未自动停止/重启Point-LIO |
| H05 | 扫描时锁屏、后台、返回退出再打开 | 电脑持续扫描；旧USB线程释放后重连；需要时提示拔插，不产生多个I/O会话 |
| H06 | 扫描时拔雷达网线/电源 | 错误可读，保存前面数据，项目interrupted；重启后新建项目，禁止续扫旧项目 |
| H07 | 全屏、旋转、双指平移/缩放、跟随、俯视 | 无遮挡/黑屏，全屏仍可菜单/结束保存，手动操作退出跟随 |
| H08 | 完成项目，查看map.pcd与Point-LIO分片 | 加载预览，完整点数和预览含义明确；电脑文件可正常读取 |
| H09 | 回放播放/暂停/seek/倍速 | 点云/轨迹随进度变化，seek完成前不连续提交，关闭回放可新建项目 |
| H10 | 重命名、移回收站、导出 | 名称正确、文件在电脑、回收可恢复，导出含录包/PCD/里程计 |
| H11 | 扫描中快速/重复点击、操作期间拔线 | 无重复项目/重复启动；响应丢失不自动重发，重连以电脑状态为准 |
| H12 | 80k点持续30min，边移动相机边采集 | 目标交互>=30FPS，预览无秒级累积延迟，内存不无限增长，归档无因预览丢失 |
| H13 | USB线替换、USB-A→C与C→C、Hub | 记录真实速度和兼容性；充电不等于已协商AOA |
| H14 | 明确关闭电脑后台，再切Qt | 等保存完退出，Qt原有扫描/回放功能正常 |

记录视图FPS、USB MB/s、电脑CPU、手机温度及操作响应。80k×16×4≈5.12MB/s只是预览payload预算。地图显示4Hz与屏幕重绘FPS不同；不能以4Hz地图更新推断只有4FPS。

故障资料：电脑服务终端输出、项目logs/radar.log/mapper.log/recorder.log、App运行日志、`adb logcat`（先过滤个人信息）、两个仓库SHA、`lsusb -t`和Android版本。先用配套手机模式`--demo --project-root /tmp/scanner-mobile-demo`验证AOA/UI，再接真实雷达；Flutter独立DEMO不经过AOA，不能替代此步骤。


## 本次自动验收结果

2026-12-11：[手机 CI](https://github.com/Spaaaace-yyj/lidar_scanner_mobile/actions/runs/48721544734) 的分析、7 项 Flutter 测试、5 项 Kotlin 测试、模拟器原生渲染交互和 ARM64 debug/release APK 全部通过。[电脑 CI](https://github.com/Spaaaace-yyj/lidar_scanner/actions/runs/48721828822) 的 48 项后端测试、7 项环境测试、完整构建、Qt 流程和真实 Point-LIO 程序合成输入链路全部通过。

交付基线、安装包校验值和截图见 [DELIVERY.md](DELIVERY.md)。H01–H14 仍用于实际小米 14 和雷达现场验收。
