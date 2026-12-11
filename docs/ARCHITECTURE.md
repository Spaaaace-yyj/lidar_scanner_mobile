# 架构与工程约束

```mermaid
flowchart TD
    A["启动入口"] --> Q["Qt 模式"]
    A --> M["手机模式"]
    Q --> L["每用户模式锁"]
    M --> L
    L --> B["Scanner Manager"]
    B --> R["ROS 驱动 / Point-LIO / 录包"]
    B --> P["项目与完整归档"]
```

两个入口互斥，锁在默认runtime目录，与自定义项目根目录/socket分离。OS退出自动释放flock，锁文件中旧PID只作诊断，不能当作锁是否活跃的依据。Qt在连接时检查mode；mobile模式IPC只允许status，所有实际手机控制来自AOA。

电脑 `ScannerManager` 仍是唯一状态机，数据格式与保存规则不变。Qt模式保留原IPC JSON/Base64；手机模式二进制预览走AOA，listener把低速事件送到AOA Outbox。后台异步任务继续使用既有互斥operation机制，手机不另起ROS节点或维护第二套扫描状态机。

手机层次：

| 层 | 责任 |
|---|---|
| Flutter Widgets | 横屏交互、项目与设置、状态HUD、确认和错误 |
| ScannerController | RPC pending/timeout、权威状态更新、断线不重发变更 |
| Kotlin AccessoryLink | accessory权限、独占FD、读写线程、握手/心跳与重连 |
| Kotlin FrameDecoder/CloudAssembler | 有界组帧、session/offset/CRC验证 |
| Kotlin CloudRenderer | SurfaceProducer + EGL/GLES3、VBO、相机/轨迹、实测FPS |

大点云不跨MethodChannel；只有纹理ID、手势、RPC JSON和低频状态跨Flutter通道。pose和trajectory在原生处理；点云/轨迹绘制与电脑4Hz地图更新独立，手机自己在可用GPU上重绘当前地图。默认渲染尺寸宽边最多1600像素，避免小屏不必要的全分辨率GPU负担。

Android前台保持屏幕常亮，进入后台主动关闭手机会话并暂停GL，电脑继续采集。不额外申请后台常驻/前台服务权限。重新打开 accessory 发 session.hello，电脑更换会话ID并同步。部分vendor内核阻塞I/O无法立即取消时，等待旧线程释放；不能同时开多个FD读同一个accessory，必要时用户重新拔插。电脑挂死/断电不在“手机掉线继续扫描”的承诺范围，项目恢复沿用既有崩溃恢复机制。

SurfaceProducer发生尺寸/前后台生命周期变化时销毁旧EGLSurface并使用新Surface；GL资源和线程在Activity销毁时释放。USB数据缓冲最多一个正在组装快照和一个待上传快照，电脑预览与归档队列互不阻塞。

连接信任模型：AOA是本地物理USB控制通道，需要Android配件授权；本版没有远程网络监听、云服务或USB文件下载端点。保留本地实际使用范围，不对陌生USB主机开放额外网络控制。
