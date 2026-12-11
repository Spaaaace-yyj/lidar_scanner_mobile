import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'scanner_controller.dart';

const background = Color(0xff0b1017),
    panel = Color(0xff141e2a),
    muted = Color(0xff93a6ba),
    accent = Color(0xff54ddc2);
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const ScannerApp());
}

class ScannerApp extends StatelessWidget {
  final ScannerController? controller;
  const ScannerApp({super.key, this.controller});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Lidar Scanner',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: background,
      colorScheme: ColorScheme.fromSeed(
        seedColor: accent,
        brightness: Brightness.dark,
        surface: panel,
      ),
      fontFamily: 'sans-serif',
      dividerColor: Colors.white12,
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: background,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        isDense: true,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      dialogTheme: const DialogThemeData(backgroundColor: panel),
    ),
    home: ScannerHome(controller: controller),
  );
}

class ScannerHome extends StatefulWidget {
  final ScannerController? controller;
  const ScannerHome({super.key, this.controller});
  @override
  State<ScannerHome> createState() => _ScannerHomeState();
}

class _ScannerHomeState extends State<ScannerHome> {
  late final ScannerController c;
  final scaffold = GlobalKey<ScaffoldState>();
  double lastScale = 1;
  double? seekValue;
  Size? lastSize;
  @override
  void initState() {
    super.initState();
    c = widget.controller ?? ScannerController();
    c.addListener(update);
    if (widget.controller == null) c.initialize();
  }

  void update() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    c.removeListener(update);
    if (widget.controller == null) c.dispose();
    super.dispose();
  }

  Future<bool> confirm(
    String title,
    String message, {
    String action = '确认',
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;
  Future<String?> textInput(
    String title, {
    String initial = '',
    String hint = '',
  }) async {
    final controller = TextEditingController(text: initial);
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 100,
            decoration: InputDecoration(hintText: hint),
            onSubmitted: (s) {
              if (s.trim().isNotEmpty) Navigator.pop(ctx, s.trim());
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (controller.text.trim().isNotEmpty)
                Navigator.pop(ctx, controller.text.trim());
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
    // Dialog exit animation can still use its text controller; let the route release it naturally.
    return value;
  }

  Future<void> createProject() async {
    final value = await textInput('新建扫描项目', hint: '例如：北楼一层 · 走廊');
    if (value != null) await c.command('project.create', {'name': value});
  }

  Future<void> stopScan() async {
    if (await confirm(
      '结束并保存项目',
      '电脑将停止采集并保存录包、点云地图和里程计。保存期间请勿关闭电脑电源；此项目结束后需新建项目扫描。',
      action: '结束保存',
    ))
      await c.command('scan.stop');
  }

  Future<void> restartDriver() async {
    if (await confirm(
      '重启雷达驱动',
      c.active ? '当前项目将结束并保存已有数据。重启后需要新建项目再扫描。' : '驱动将停止并重新启动，随后等待点云和 IMU 恢复。',
      action: '重启驱动',
    ))
      await c.command('driver.restart');
  }

  Future<void> closePhone() async {
    if (await confirm(
      '退出手机界面',
      '电脑上的扫描和录包会继续。重新打开 App 并连接 USB 后恢复查看。',
      action: '退出界面',
    ))
      SystemNavigator.pop();
  }

  Future<void> back() async {
    if (scaffold.currentState?.isDrawerOpen == true) {
      Navigator.pop(context);
      return;
    }
    if (c.fullscreen) {
      c.toggleFullscreen();
      return;
    }
    if (c.page != 'live') {
      c.setPage('live');
      return;
    }
    await closePhone();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) back();
    },
    child: Scaffold(
      key: scaffold,
      drawer: drawer(),
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(child: viewport()),
            if (c.page != 'live')
              Positioned.fill(
                child: ColoredBox(
                  color: background,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 62, 16, 8),
                    child: page(),
                  ),
                ),
              ),
            Positioned(top: 8, left: 8, right: 8, child: hud()),
            if (c.page == 'live') ...[
              Positioned(right: 12, top: 76, child: viewTools()),
              if (!c.linked)
                Positioned.fill(child: Center(child: connectionCard())),
              Positioned(
                left: 12,
                bottom:
                    (c.fullscreen ? 12.0 : 82.0) +
                    (c.replay.isNotEmpty && !c.active ? 72.0 : 0.0),
                child: IgnorePointer(child: sceneCaption()),
              ),
              if (!c.fullscreen)
                Positioned(left: 12, right: 12, bottom: 12, child: toolbar()),
              if (c.fullscreen && c.active)
                Positioned(right: 12, bottom: 12, child: stopButton()),
              if (c.replay.isNotEmpty && !c.active)
                Positioned(
                  left: 12,
                  right: 76,
                  bottom: c.fullscreen ? 12 : 82,
                  child: replayBar(),
                ),
            ],
            if (c.error.isEmpty && c.notice.isNotEmpty)
              Positioned(
                top: 66,
                left: 12,
                right: c.page == 'live' ? 76 : 12,
                child: glass(
                  Row(
                    children: [
                      const Icon(
                        Icons.check_circle_outline,
                        color: accent,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          c.notice,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭提示',
                        onPressed: () {
                          c.notice = '';
                          c.changed();
                        },
                        icon: const Icon(Icons.close, size: 18),
                      ),
                    ],
                  ),
                ),
              ),
            if (c.error.isNotEmpty)
              Positioned(
                top: 66,
                left: 12,
                right: c.page == 'live' ? 76 : 12,
                child: errorBanner(),
              ),
          ],
        ),
      ),
    ),
  );
  Widget viewport() => LayoutBuilder(
    builder: (context, bounds) {
      final size = Size(bounds.maxWidth, bounds.maxHeight);
      if (lastSize != size && c.texture != null) {
        lastSize = size;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final dpr = MediaQuery.devicePixelRatioOf(context);
          ScannerController.native.invokeMethod<void>('resize', {
            'width': (size.width * dpr).round(),
            'height': (size.height * dpr).round(),
          });
        });
      }
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: () => c.camera('fit'),
        onScaleStart: (_) {
          lastScale = 1;
        },
        onScaleUpdate: (e) {
          if (e.pointerCount >= 2) {
            c.camera('pan', {
              'dx': e.focalPointDelta.dx,
              'dy': e.focalPointDelta.dy,
            });
            c.camera('zoom', {'scale': e.scale / lastScale});
            lastScale = e.scale;
          } else
            c.camera('orbit', {
              'dx': e.focalPointDelta.dx,
              'dy': e.focalPointDelta.dy,
            });
        },
        child: c.texture == null
            ? const ColoredBox(color: background)
            : Texture(textureId: c.texture!),
      );
    },
  );
  Widget glass(Widget child, {EdgeInsets padding = const EdgeInsets.all(10)}) =>
      Container(
        padding: padding,
        decoration: BoxDecoration(
          color: panel.withValues(alpha: .94),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white10),
        ),
        child: child,
      );
  Widget hud() => glass(
    Row(
      children: [
        IconButton(
          tooltip: '菜单',
          onPressed: () => scaffold.currentState?.openDrawer(),
          icon: const Icon(Icons.menu_rounded),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                const Text(
                  'LIDAR',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(width: 18),
                dot(c.linked ? accent : Colors.orange),
                Text(
                  c.demo
                      ? ' 演示'
                      : c.linked
                      ? ' USB AOA'
                      : ' 手机未连接',
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(width: 18),
                dot(c.lidar ? accent : muted),
                Text(
                  c.lidar ? ' 雷达在线' : ' 雷达未就绪',
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(width: 18),
                Text(
                  '${((c.status['rates'] as Map?)?['imu_hz'] as num?)?.toStringAsFixed(0) ?? '—'} Hz IMU观测',
                  style: const TextStyle(fontSize: 12, color: muted),
                ),
                const SizedBox(width: 18),
                Text(
                  c.phase,
                  style: TextStyle(
                    fontSize: 12,
                    color: c.active ? accent : muted,
                  ),
                ),
                if (c.active) ...[
                  const SizedBox(width: 12),
                  Text(
                    clock((c.status['duration'] as num?) ?? 0),
                    style: const TextStyle(
                      fontFeatures: [FontFeature.tabularFigures()],
                      fontSize: 13,
                    ),
                  ),
                ],
                const SizedBox(width: 18),
                Text(
                  '${(((c.status['free_bytes'] as num?) ?? 0) / 1e9).toStringAsFixed(1)} GB 空闲',
                  style: const TextStyle(fontSize: 12, color: muted),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        IconButton(
          tooltip: c.fullscreen ? '退出全屏' : '全屏查看',
          onPressed: c.toggleFullscreen,
          icon: Icon(c.fullscreen ? Icons.fullscreen_exit : Icons.fullscreen),
        ),
      ],
    ),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
  );
  Widget dot(Color color) => Container(
    width: 6,
    height: 6,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
  Widget viewTools() => glass(
    Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: '跟随里程计',
          isSelected: c.follow,
          onPressed: () => c.camera('follow', {'enabled': !c.follow}),
          icon: Icon(Icons.my_location, color: c.follow ? accent : muted),
        ),
        IconButton(
          tooltip: '适配全部点云',
          onPressed: () => c.camera('fit'),
          icon: const Icon(Icons.fit_screen),
        ),
        IconButton(
          tooltip: '俯视',
          onPressed: () => c.camera('top'),
          icon: const Icon(Icons.layers_outlined),
        ),
        PopupMenuButton<int>(
          tooltip: '点云着色',
          icon: const Icon(Icons.palette_outlined),
          onSelected: (v) {
            setState(() => _color = v);
            c.camera('style', {'color': v, 'size': _pointSize});
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 0, child: Text('按高度着色')),
            const PopupMenuItem(value: 1, child: Text('按反射强度')),
            const PopupMenuItem(value: 2, child: Text('单色点云')),
          ],
        ),
      ],
    ),
    padding: const EdgeInsets.all(2),
  );
  Widget sceneCaption() => glass(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          c.projectName,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        Text(
          '${c.metrics['points'] ?? 0} 预览点 · ${((c.metrics['fps'] as num?) ?? 0).toStringAsFixed(0)} FPS · ${(c.usbBytes / 1e6).toStringAsFixed(1)} MB/s',
          style: const TextStyle(fontSize: 11, color: muted),
        ),
        Text(
          '地图 ${((c.metrics['cloud_hz'] as num?) ?? 0).toStringAsFixed(1)} Hz · 接收至显示 ${((c.metrics['cloud_wait_ms'] as num?) ?? 0).toStringAsFixed(0)} ms',
          style: const TextStyle(fontSize: 10, color: muted),
        ),
        if (!c.fullscreen)
          const Text(
            '单指旋转 · 双指平移 / 缩放 · 双击适配',
            style: TextStyle(fontSize: 10, color: muted),
          ),
      ],
    ),
  );
  Widget connectionCard() => glass(
    SizedBox(
      width: 320,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.usb_rounded, color: accent, size: 36),
          const SizedBox(height: 12),
          const Text(
            '连接你的扫描仪',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Text(
            c.linkMessage,
            textAlign: TextAlign.center,
            style: const TextStyle(color: muted),
          ),
          const SizedBox(height: 12),
          FilledButton.tonal(
            onPressed: c.reconnect,
            child: const Text('重新连接 USB'),
          ),
          const SizedBox(height: 6),
          const Text(
            '手机断线不停止电脑采集',
            style: TextStyle(color: muted, fontSize: 11),
          ),
        ],
      ),
    ),
  );
  Widget toolbar() => glass(
    Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                action(Icons.add, '新建项目', c.idle ? createProject : null),
                const SizedBox(width: 8),
                action(
                  Icons.radar,
                  c.driver ? '雷达控制' : '启动雷达',
                  !c.linked || c.busy
                      ? null
                      : () {
                          if (c.driver)
                            showDevice();
                          else
                            c.command('driver.start');
                        },
                ),
                const SizedBox(width: 8),
                action(
                  Icons.folder_open,
                  '项目',
                  c.linked
                      ? () {
                          c.setPage('projects');
                          c.refreshProjects();
                        }
                      : null,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        if (c.active)
          stopButton()
        else
          FilledButton.icon(
            onPressed: c.canStart ? () => c.command('scan.start') : null,
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('开始建图'),
          ),
      ],
    ),
    padding: const EdgeInsets.all(8),
  );
  Widget action(IconData icon, String label, VoidCallback? callback) =>
      TextButton.icon(
        onPressed: callback,
        icon: Icon(icon, size: 20),
        label: Text(label),
      );
  Widget stopButton() => FilledButton.icon(
    style: FilledButton.styleFrom(
      backgroundColor: const Color(0xffd85859),
      foregroundColor: Colors.white,
    ),
    onPressed: c.linked && c.status['state'] != 'finalizing' ? stopScan : null,
    icon: const Icon(Icons.stop_rounded),
    label: Text(c.status['state'] == 'finalizing' ? '保存中…' : '结束保存'),
  );
  Widget errorBanner() => glass(
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.error_outline, color: Colors.orange, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 70),
            child: SingleChildScrollView(
              child: Text(
                c.error,
                style: const TextStyle(fontSize: 12, color: Colors.orange),
              ),
            ),
          ),
        ),
        IconButton(
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          onPressed: c.clearError,
          icon: const Icon(Icons.close, size: 18),
        ),
      ],
    ),
  );
  Widget drawer() => Drawer(
    width: 320,
    backgroundColor: panel,
    child: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Lidar Scanner',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                ),
                Text(
                  '移动控制终端  /  USB AOA',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ],
            ),
          ),
          menu(Icons.view_in_ar, '实时三维', 'live'),
          menu(Icons.folder_outlined, '扫描项目', 'projects'),
          menu(Icons.settings_outlined, '设备与显示设置', 'settings'),
          menu(Icons.notes_rounded, '运行日志', 'logs'),
          menu(Icons.help_outline, '操作帮助', 'help'),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.usb),
            title: const Text('重新连接 USB'),
            onTap: () {
              Navigator.pop(context);
              c.reconnect();
            },
          ),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('退出手机界面'),
            subtitle: const Text('电脑继续扫描'),
            onTap: () {
              Navigator.pop(context);
              closePhone();
            },
          ),
          ListTile(
            leading: const Icon(Icons.power_settings_new, color: Colors.orange),
            title: const Text('关闭电脑后台'),
            onTap: !c.linked
                ? null
                : () async {
                    Navigator.pop(context);
                    if (await confirm(
                      '关闭电脑后台',
                      '电脑会结束并保存当前项目，停止雷达和后台服务。之后需在电脑重新启动手机模式。',
                      action: '保存并关闭',
                    ))
                      await c.command('shutdown');
                  },
          ),
        ],
      ),
    ),
  );
  Widget menu(IconData icon, String label, String page) => ListTile(
    selected: c.page == page,
    selectedTileColor: accent.withValues(alpha: .1),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    leading: Icon(icon),
    title: Text(label),
    onTap: () {
      Navigator.pop(context);
      c.setPage(page);
      if (page == 'projects' && c.linked) c.refreshProjects();
    },
  );
  Widget page() => switch (c.page) {
    'projects' => projectsPage(),
    'settings' => settingsPage(),
    'logs' => logsPage(),
    _ => helpPage(),
  };
  Widget heading(String title, {Widget? trailing}) => Row(
    children: [
      IconButton(
        tooltip: '返回三维',
        onPressed: () => c.setPage('live'),
        icon: const Icon(Icons.arrow_back),
      ),
      Text(
        title,
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
      ),
      const Spacer(),
      if (trailing != null) trailing,
    ],
  );
  Widget projectsPage() => Column(
    children: [
      heading(
        '扫描项目',
        trailing: Row(
          children: [
            TextButton.icon(
              onPressed: c.idle ? () => browsePcd() : null,
              icon: const Icon(Icons.file_open_outlined),
              label: const Text('电脑上的 PCD'),
            ),
            FilledButton.icon(
              onPressed: c.idle ? createProject : null,
              icon: const Icon(Icons.add),
              label: const Text('新建'),
            ),
          ],
        ),
      ),
      const Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: EdgeInsets.only(left: 12, bottom: 8),
          child: Text(
            '项目与原始数据保存在 Ubuntu 电脑 · 手机仅显示预览',
            style: TextStyle(color: muted, fontSize: 12),
          ),
        ),
      ),
      Expanded(
        child: c.projects.isEmpty
            ? const Center(
                child: Text('还没有扫描项目', style: TextStyle(color: muted)),
              )
            : ListView.separated(
                itemCount: c.projects.length,
                separatorBuilder: (_, i) => const SizedBox(height: 6),
                itemBuilder: (context, i) {
                  final p = c.projects[i];
                  return Card(
                    color: panel,
                    child: ListTile(
                      leading: Icon(
                        p['status'] == 'interrupted'
                            ? Icons.warning_amber_rounded
                            : Icons.view_in_ar,
                        color: p['status'] == 'interrupted'
                            ? Colors.orange
                            : accent,
                      ),
                      title: Text(p['name'].toString()),
                      subtitle: Text(
                        '${projectLabel(p['status'].toString())}  ·  ${clock((p['duration'] as num?) ?? 0)}  ·  ${p['point_count'] ?? 0} 点',
                        style: const TextStyle(color: muted, fontSize: 12),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => projectDetail(p),
                    ),
                  );
                },
              ),
      ),
    ],
  );
  Future<void> projectDetail(Json p) async {
    final info = await c.details(p['id'].toString());
    if (info == null || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(info['name'].toString()),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${projectLabel(info['status'].toString())} · ${info['point_count'] ?? 0} 点 · ${clock((info['duration'] as num?) ?? 0)}',
                  style: const TextStyle(color: accent),
                ),
                const SizedBox(height: 8),
                SelectableText(
                  info['path']?.toString() ?? '演示项目',
                  style: const TextStyle(color: muted, fontSize: 12),
                ),
                if ((info['error'] ?? '').toString().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      info['error'].toString(),
                      style: const TextStyle(color: Colors.orange),
                    ),
                  ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonal(
                      onPressed: !c.idle
                          ? null
                          : () {
                              Navigator.pop(ctx);
                              c.command('project.open', {'id': info['id']});
                            },
                      child: const Text('打开项目'),
                    ),
                    FilledButton.tonal(
                      onPressed: !c.idle || info['has_replay'] != true
                          ? null
                          : () {
                              Navigator.pop(ctx);
                              c.command('replay.open', {'id': info['id']});
                            },
                      child: const Text('查看回放'),
                    ),
                    OutlinedButton(
                      onPressed: !c.idle
                          ? null
                          : () async {
                              Navigator.pop(ctx);
                              final name = await textInput(
                                '重命名项目',
                                initial: info['name'].toString(),
                              );
                              if (name != null)
                                await c.command('project.rename', {
                                  'id': info['id'],
                                  'name': name,
                                });
                            },
                      child: const Text('重命名'),
                    ),
                    OutlinedButton(
                      onPressed: !c.idle
                          ? null
                          : () async {
                              Navigator.pop(ctx);
                              if (await confirm(
                                '导出到电脑',
                                '将整个项目复制到电脑 ~/LidarScannerExports，包含录包、PCD 和里程计。此操作不下载到手机。',
                                action: '导出',
                              ))
                                await c.command('project.export', {
                                  'id': info['id'],
                                });
                            },
                      child: const Text('导出到电脑'),
                    ),
                    TextButton(
                      onPressed: !c.idle
                          ? null
                          : () async {
                              Navigator.pop(ctx);
                              if (await confirm(
                                '移入回收站',
                                '项目将移到电脑项目目录的 .trash 文件夹，可在电脑恢复。',
                                action: '移入回收站',
                              ))
                                await c.command('project.trash', {
                                  'id': info['id'],
                                });
                            },
                      child: const Text(
                        '移入回收站',
                        style: TextStyle(color: Colors.orange),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text(
                  '已保存的点云',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                for (final file in (info['pcd_files'] as List? ?? []))
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      Icons.scatter_plot_outlined,
                      color: accent,
                    ),
                    title: Text(file['name'].toString()),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: !c.idle
                        ? null
                        : () {
                            Navigator.pop(ctx);
                            c.setPage('live');
                            c.command('pcd.open', {'path': file['path']});
                          },
                  ),
                if ((info['pcd_files'] as List? ?? []).isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      '尚无 PCD，采集结束保存后可查看',
                      style: TextStyle(color: muted),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Future<void> browsePcd() async {
    if (c.demo) {
      c.setPage('live');
      return;
    }
    Json? listing = await c.listFiles();
    if (listing == null || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: const Text('打开电脑上的 PCD'),
          content: SizedBox(
            width: 600,
            height: 220,
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: '上级目录',
                      onPressed: listing!['parent'] == null
                          ? null
                          : () async {
                              final next = await c.listFiles(
                                listing!['parent'] as String,
                              );
                              if (next != null && ctx.mounted)
                                setDialog(() => listing = next);
                            },
                      icon: const Icon(Icons.arrow_upward),
                    ),
                    Expanded(
                      child: Text(
                        listing!['path'].toString(),
                        style: const TextStyle(fontSize: 12, color: muted),
                        maxLines: 2,
                      ),
                    ),
                  ],
                ),
                Expanded(
                  child: ListView(
                    children: [
                      for (final f in listing!['entries'] as List)
                        ListTile(
                          dense: true,
                          leading: Icon(
                            f['directory'] == true
                                ? Icons.folder_outlined
                                : Icons.scatter_plot,
                          ),
                          title: Text(f['name'].toString()),
                          onTap: () async {
                            if (f['directory'] == true) {
                              final next = await c.listFiles(
                                f['path'] as String,
                              );
                              if (next != null && ctx.mounted)
                                setDialog(() => listing = next);
                            } else {
                              Navigator.pop(ctx);
                              c.setPage('live');
                              c.command('pcd.open', {'path': f['path']});
                            }
                          },
                        ),
                    ],
                  ),
                ),
                const Text(
                  '最多显示 300 项 · 支持主目录和项目目录',
                  style: TextStyle(color: muted, fontSize: 11),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
          ],
        ),
      ),
    );
  }

  Widget replayBar() {
    final duration = ((c.replay['duration'] as num?) ?? 0).toDouble(),
        position = ((c.replay['position'] as num?) ?? 0).toDouble();
    return glass(
      Row(
        children: [
          IconButton(
            tooltip: c.replay['playing'] == true ? '暂停' : '播放',
            onPressed: !c.linked
                ? null
                : () => c.command(
                    c.replay['playing'] == true
                        ? 'replay.pause'
                        : 'replay.play',
                  ),
            icon: Icon(
              c.replay['playing'] == true ? Icons.pause : Icons.play_arrow,
            ),
          ),
          Text(
            c.replay['rebuilding'] == true
                ? '定位中…'
                : clock(seekValue ?? position),
            style: const TextStyle(fontSize: 11),
          ),
          Expanded(
            child: Slider(
              value: (seekValue ?? position).clamp(0, math.max(.001, duration)),
              max: math.max(.001, duration),
              onChanged: !c.linked || c.replay['rebuilding'] == true
                  ? null
                  : (value) {
                      setState(() => seekValue = value);
                    },
              onChangeEnd: (v) {
                setState(() => seekValue = null);
                c.command('replay.seek', {'position': v});
              },
            ),
          ),
          Text(clock(duration), style: const TextStyle(fontSize: 11)),
          PopupMenuButton<double>(
            tooltip: '回放速度',
            initialValue: ((c.replay['speed'] as num?) ?? 1).toDouble(),
            onSelected: (v) => c.command('replay.speed', {'speed': v}),
            itemBuilder: (_) => [
              for (final speed in [.25, .5, 1.0, 2.0, 4.0])
                PopupMenuItem(value: speed, child: Text('$speed×')),
            ],
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text('${c.replay['speed'] ?? 1}×'),
            ),
          ),
          IconButton(
            tooltip: '关闭回放',
            onPressed: () => c.command('replay.close'),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4),
    );
  }

  Future<void> showDevice() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('雷达驱动'),
        content: Text(
          c.lidar ? '点云与 IMU 接收正常' : '驱动已启动，等待雷达数据。请检查网络、电源和 IP 设置。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('返回'),
          ),
          OutlinedButton(
            onPressed: c.active || c.busy
                ? null
                : () {
                    Navigator.pop(ctx);
                    c.command('driver.stop');
                  },
            child: const Text('停止驱动'),
          ),
          FilledButton(
            onPressed: c.busy
                ? null
                : () {
                    Navigator.pop(ctx);
                    restartDriver();
                  },
            child: const Text('重启驱动'),
          ),
        ],
      ),
    );
  }

  Widget settingsPage() => Column(
    children: [
      heading('设备与显示设置'),
      Expanded(
        child: ListView(
          children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.radar),
                title: const Text('雷达驱动'),
                subtitle: Text(
                  c.driver ? (c.lidar ? '正在接收数据' : '等待数据') : '未启动',
                ),
                trailing: Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: !c.linked || c.busy ? null : restartDriver,
                      child: const Text('重启'),
                    ),
                    FilledButton.tonal(
                      onPressed: !c.linked || c.busy || (c.driver && c.active)
                          ? null
                          : () => c.command(
                              c.driver ? 'driver.stop' : 'driver.start',
                            ),
                      child: Text(c.driver ? '停止' : '启动'),
                    ),
                  ],
                ),
              ),
            ),
            Card(
              child: ListTile(
                title: const Text('电脑设备配置'),
                subtitle: Text(
                  '雷达 ${c.settings['lidar_ip'] ?? '—'}  ·  主机 ${c.settings['host_ip'] ?? '—'}',
                ),
                trailing: OutlinedButton(
                  onPressed: c.idle && !c.driver && c.replay.isEmpty
                      ? editSettings
                      : null,
                  child: const Text('修改'),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                '修改网络和项目位置前，先停止雷达与回放。手机断线后电脑仍持续保存；雷达断联会结束当前项目。',
                style: TextStyle(color: muted, fontSize: 12),
              ),
            ),
            Card(
              child: ListTile(
                title: const Text('显示点大小'),
                subtitle: Slider(
                  value: _pointSize,
                  min: 1,
                  max: 6,
                  divisions: 10,
                  label: _pointSize.toStringAsFixed(1),
                  onChanged: (v) {
                    setState(() => _pointSize = v);
                    c.camera('style', {'size': v, 'color': _color});
                  },
                ),
              ),
            ),
            Card(
              child: ListTile(
                title: const Text('点云着色'),
                trailing: DropdownButton<int>(
                  value: _color,
                  items: const [
                    DropdownMenuItem(value: 0, child: Text('高度')),
                    DropdownMenuItem(value: 1, child: Text('反射强度')),
                    DropdownMenuItem(value: 2, child: Text('单色')),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setState(() => _color = v);
                      c.camera('style', {'color': v, 'size': _pointSize});
                    }
                  },
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                '手机默认最多显示 80,000 个预览点，约 4 次/秒更新地图；相机手势与绘制独立运行。原始点云、PCD、录包按电脑原有设置完整保存。',
                style: TextStyle(color: muted, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    ],
  );
  double _pointSize = 2.5;
  int _color = 0;
  Future<void> editSettings() async {
    final lidar = TextEditingController(
          text: c.settings['lidar_ip']?.toString(),
        ),
        host = TextEditingController(text: c.settings['host_ip']?.toString()),
        root = TextEditingController(
          text: c.settings['project_root']?.toString(),
        );
    bool configure = c.settings['configure_dest'] == true;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: const Text('电脑设备配置'),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: lidar,
                    decoration: const InputDecoration(labelText: '雷达 IP'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: host,
                    decoration: const InputDecoration(labelText: '电脑网卡 IP'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: root,
                    decoration: const InputDecoration(labelText: '电脑项目目录'),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('向雷达配置目标 IP'),
                    subtitle: const Text('沿用社区驱动设置'),
                    value: configure,
                    onChanged: (v) => setDialog(() => configure = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                c.command('settings.update', {
                  'lidar_ip': lidar.text.trim(),
                  'host_ip': host.text.trim(),
                  'project_root': root.text.trim(),
                  'configure_dest': configure,
                });
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
  }

  Widget logsPage() => Column(
    children: [
      heading('运行日志'),
      Expanded(
        child: ListView.builder(
          reverse: true,
          itemCount: c.logs.length,
          itemBuilder: (context, i) {
            final log = c.logs[c.logs.length - 1 - i];
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: SelectableText(
                '[${log['source'] ?? '后台'}] ${log['text']}',
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  color: muted,
                ),
              ),
            );
          },
        ),
      ),
    ],
  );
  Widget helpPage() => Column(
    children: [
      heading('操作帮助'),
      const Expanded(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(12),
          child: SelectableText(
            '开始扫描\n电脑启动手机控制模式 → USB 连接并授权 → 启动雷达 → 等待雷达在线 → 新建项目 → 开始建图。初始化时保持设备静止。\n\n三维操作\n单指旋转，双指平移和缩放，双击适配。右侧可跟随里程计、俯视或切换颜色。跟随模式下手动旋转/平移会回到自由视角。\n\n结束与查看\n点击“结束保存”，等待保存完成后再断电。在项目中查看完整地图或 Point-LIO 分片 PCD，打开回放可播放、暂停、拖动时间和调整倍速。\n\n断线与重启\n手机拔线、锁屏或退出界面不会停止电脑采集；重连同步状态。雷达断联或重启将结束当前项目并保留已有数据，需要新建项目扫描。\n\n文件位置\n所有原始数据保存在电脑。手机接收抽样预览，不作为测量输出。“导出到电脑”复制整个项目到 ~/LidarScannerExports。Qt 与手机控制模式互斥；切换前先关闭当前后台服务。\n\n测试平台\n小米 14 / HyperOS 3.0.307.0。AOA 真机行为与性能需按仓库验收清单测试；演示模式只用于界面，不生成真实录包。',
            style: TextStyle(color: muted, height: 1.7),
          ),
        ),
      ),
    ],
  );
}
