import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

typedef Json = Map<String, dynamic>;
const demoBuild = bool.fromEnvironment('SCANNER_DEMO');

class ScannerController extends ChangeNotifier {
  static const native = MethodChannel('scanner/native');
  static const events = EventChannel('scanner/events');
  final bool demo;
  ScannerController({this.demo = demoBuild});
  Json status = {}, settings = {}, project = {}, replay = {}, metrics = {};
  List<Json> projects = [], logs = [];
  String linkState = 'waiting', linkMessage = '等待 USB 连接', error = '';
  int? texture;
  double usbBytes = 0;
  bool fullscreen = false, follow = false, requesting = false;
  String page = 'live';
  String notice = '';
  final Map<int, Completer<dynamic>> _pending = {};
  StreamSubscription<dynamic>? _subscription;
  Timer? _demoTimer;
  int _nextId = 0;
  bool _disposed = false;
  bool get linked => linkState == 'ready';
  bool get active => status['active_project'] != null;
  bool get busy =>
      requesting || (status['operation'] ?? '').toString().isNotEmpty;
  bool get idle => linked && !active && !busy;
  String get phase {
    final op = (status['operation'] ?? '').toString();
    return const {
          'export': '正在导出项目',
          'load_pcd': '正在加载点云',
          'open_replay': '正在打开回放',
          'driver_start': '正在启动雷达',
          'driver_stop': '正在停止雷达',
          'driver_restart': '正在重启雷达',
          'shutdown': '保存并关闭中',
        }[op] ??
        phaseLabel(status['state'] as String? ?? 'idle');
  }

  bool get driver => status['driver_running'] == true;
  bool get lidar => status['connected'] == true;
  String get projectName {
    final path = (status['pcd_path'] ?? '').toString();
    return path.isNotEmpty
        ? 'PCD · ${path.split('/').last}'
        : (project['name'] as String? ?? '尚未选择项目');
  }

  bool get canStart => idle && lidar && project['status'] == 'draft';
  void changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> initialize() async {
    _subscription = events.receiveBroadcastStream().listen(
      (dynamic event) {
        if (!_disposed) onNative(Map<String, dynamic>.from(event as Map));
      },
      onError: (Object e) {
        error = '$e';
        changed();
      },
    );
    try {
      texture = await native.invokeMethod<int>('create', {'demo': demo});
      if (demo) _startDemo();
    } catch (e) {
      error = '无法启动三维视图：$e';
    }
    changed();
  }

  void onNative(Json event) {
    switch (event['type']) {
      case 'link':
        if (demo) return;
        linkState = event['state'] as String;
        linkMessage = event['message'] as String;
        if (!linked) {
          for (final p in _pending.values) {
            if (!p.isCompleted)
              p.completeError(StateError('手机连接已断开；已发送指令的结果可能未知，重连后以电脑状态为准'));
          }
          _pending.clear();
        }
      case 'message':
        onMessage(jsonDecode(event['json'] as String) as Json);
      case 'usb.stats':
        usbBytes = (event['bytes_per_second'] as num).toDouble();
      case 'render.stats':
        metrics = event;
      case 'render.error':
        error = event['message'] as String;
    }
    changed();
  }

  void onMessage(Json message) {
    if (message.containsKey('id')) {
      final pending = _pending.remove(message['id']);
      if (pending != null && !pending.isCompleted) {
        if (message['ok'] == true)
          pending.complete(message['result']);
        else
          pending.completeError(
            StateError(
              (message['error'] as Json?)?['message']?.toString() ?? '操作失败',
            ),
          );
      }
      return;
    }
    final data = message['data'];
    switch (message['event']) {
      case 'status':
        status = Map<String, dynamic>.from(data as Map);
        final selected = status['selected_project'];
        if (selected == null) project = {};
        if (status['ros_available'] == false &&
            (status['ros_error'] ?? '').toString().isNotEmpty)
          error = status['ros_error'].toString();
        if ((status['error'] ?? '').toString().isNotEmpty)
          error = status['error'].toString();
      case 'projects':
        projects = (data as List)
            .map((v) => Map<String, dynamic>.from(v as Map))
            .toList();
      case 'project':
        project = Map<String, dynamic>.from(data as Map);
      case 'settings':
        settings = Map<String, dynamic>.from(data as Map);
      case 'replay':
        replay = Map<String, dynamic>.from(data as Map);
      case 'error':
        error = (data as Json)['message'].toString();
      case 'log':
        logs.add(Map<String, dynamic>.from(data as Map));
        if (logs.length > 300) logs.removeAt(0);
      case 'exported':
        info('项目已导出至电脑：${(data as Json)['path']}');
      case 'pcd.loaded':
        page = 'live';
        info('已加载 ${(data as Json)['total_points']} 点，手机显示抽样预览');
    }
    changed();
  }

  void info(String value) {
    notice = value;
    logs.add({'source': '手机', 'text': value});
    if (logs.length > 300) logs.removeAt(0);
    changed();
  }

  Future<dynamic> rpc(String method, [Json params = const {}]) async {
    if (!linked) throw StateError('请先连接电脑的手机控制服务');
    if (demo) return _demoRpc(method, params);
    _nextId = _nextId % 1000000 + 1;
    final id = _nextId, pending = Completer<dynamic>();
    _pending[id] = pending;
    // Install the error listener before the USB send: detach can race invokeMethod.
    final response = pending.future.timeout(
      const Duration(seconds: 12),
      onTimeout: () {
        throw TimeoutException('指令响应超时；请重连同步状态，勿重复提交不确定的操作');
      },
    );
    try {
      await native.invokeMethod<void>('send', {
        'json': jsonEncode({'id': id, 'method': method, 'params': params}),
      });
    } catch (e) {
      if (!pending.isCompleted) pending.completeError(e);
    }
    try {
      return await response;
    } finally {
      _pending.remove(id);
    }
  }

  Future<void> command(String method, [Json params = const {}]) async {
    requesting = true;
    error = '';
    notice = '';
    changed();
    try {
      final result = await rpc(method, params);
      if (method == 'project.create' || method == 'project.open') {
        project = Map<String, dynamic>.from(result as Map);
        page = 'live';
      }
      if (method == 'replay.open') page = 'live';
      if (method == 'replay.close') replay = {};
      if (method == 'settings.update')
        settings = Map<String, dynamic>.from(result as Map);
      if (method.startsWith('project.') && method != 'project.export')
        await refreshProjects();
    } catch (e) {
      error = e.toString().replaceFirst('Bad state: ', '');
    } finally {
      requesting = false;
      changed();
    }
  }

  Future<void> refreshProjects() async {
    projects = (await rpc('projects.list') as List)
        .map((v) => Map<String, dynamic>.from(v as Map))
        .toList();
    changed();
  }

  Future<Json?> details(String id) async {
    try {
      return Map<String, dynamic>.from(
        await rpc('project.info', {'id': id}) as Map,
      );
    } catch (e) {
      error = '$e';
      changed();
      return null;
    }
  }

  Future<Json?> listFiles([String? path]) async {
    try {
      return Map<String, dynamic>.from(
        await rpc('files.list', {if (path != null) 'path': path}) as Map,
      );
    } catch (e) {
      error = '$e';
      changed();
      return null;
    }
  }

  Future<void> reconnect() async {
    if (!demo) await native.invokeMethod<void>('reconnect');
  }

  void camera(String action, [Json args = const {}]) {
    final wasFollow = follow;
    if (action == 'follow') follow = args['enabled'] == true;
    if (['fit', 'top', 'orbit', 'pan'].contains(action)) follow = false;
    native.invokeMethod<void>('camera', {'action': action, ...args}).catchError(
      (Object e) {
        error = '$e';
        changed();
      },
    );
    if (wasFollow != follow ||
        (action != 'orbit' && action != 'pan' && action != 'zoom'))
      changed();
  }

  void setPage(String value) {
    page = value;
    changed();
  }

  void toggleFullscreen() {
    fullscreen = !fullscreen;
    changed();
  }

  void clearError() {
    error = '';
    changed();
  }

  void _startDemo() {
    linkState = 'ready';
    linkMessage = '离线界面演示 · 合成数据';
    status = {
      'state': 'idle',
      'driver_running': false,
      'connected': false,
      'demo': true,
      'free_bytes': 120000000000,
      'duration': 0,
      'rates': {'lidar_hz': 10, 'imu_hz': 200},
    };
    settings = {
      'lidar_ip': '192.168.1.1',
      'host_ip': '192.168.1.50',
      'configure_dest': false,
      'project_root': '演示数据仅保存在内存',
      'preview_voxel': .12,
      'preview_max_points': 120000,
    };
    projects = [
      {
        'id': 'demo-room',
        'name': '示例 · 室内扫描',
        'status': 'completed',
        'duration': 84.0,
        'point_count': 3400000,
        'mode': 'demo',
        'created_at': '合成数据',
      },
    ];
    _demoTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (active) {
        status['duration'] = (status['duration'] as num).toDouble() + .5;
        status['point_count'] = ((status['point_count'] as num?) ?? 0) + 15000;
      }
      if (replay['playing'] == true) {
        replay['position'] =
            ((replay['position'] as num).toDouble() +
                    .5 * (replay['speed'] as num))
                .clamp(0, 84.0);
        if (replay['position'] == 84.0) replay['playing'] = false;
      }
      changed();
    });
  }

  dynamic _demoRpc(String method, Json p) {
    switch (method) {
      case 'projects.list':
        return projects;
      case 'project.info':
        return {
          ...projects.firstWhere((e) => e['id'] == p['id']),
          'pcd_files': [
            {'name': '合成演示点云', 'path': 'demo.pcd'},
          ],
          'has_replay': true,
        };
      case 'project.create':
        project = {
          'id': 'demo-${projects.length}',
          'name': p['name'],
          'status': 'draft',
          'mode': 'demo',
        };
        projects.insert(0, project);
        status['selected_project'] = project['id'];
        status['state'] = 'ready';
        return project;
      case 'project.open':
        project = Map<String, dynamic>.from(
          projects.firstWhere((v) => v['id'] == p['id']),
        );
        status['selected_project'] = p['id'];
        status['state'] = 'viewing';
        return project;
      case 'project.rename':
        projects.firstWhere((v) => v['id'] == p['id'])['name'] = p['name'];
        return {};
      case 'project.trash':
        projects.removeWhere((v) => v['id'] == p['id']);
        project = {};
        status['selected_project'] = null;
        return {};
      case 'driver.start':
        status['driver_running'] = true;
        status['connected'] = true;
        return {};
      case 'driver.stop':
        status['driver_running'] = false;
        status['connected'] = false;
        return {};
      case 'driver.restart':
        if (active) _demoRpc('scan.stop', {});
        status['driver_running'] = true;
        status['connected'] = true;
        return {};
      case 'scan.start':
        status['active_project'] = project['id'];
        status['state'] = 'scanning';
        status['duration'] = 0.0;
        return {};
      case 'scan.stop':
        status['active_project'] = null;
        status['state'] = 'viewing';
        project['status'] = 'completed';
        return {};
      case 'replay.open':
        replay = {
          'position': 0.0,
          'duration': 84.0,
          'speed': 1.0,
          'playing': false,
        };
        status['state'] = 'replaying';
        return {};
      case 'replay.play':
        replay['playing'] = true;
        return {};
      case 'replay.pause':
        replay['playing'] = false;
        return {};
      case 'replay.seek':
        replay['position'] = p['position'];
        return {};
      case 'replay.speed':
        replay['speed'] = p['speed'];
        return {};
      case 'replay.close':
        replay = {};
        status['state'] = 'viewing';
        return {};
      case 'settings.update':
        settings = {...settings, ...p};
        return settings;
      case 'pcd.open':
        return {};
      case 'project.export':
        info('演示模式不写入电脑文件');
        return {};
      case 'shutdown':
        info('演示模式未连接电脑服务');
        return {};
      case 'status':
        return status;
      default:
        throw StateError('演示模式不支持此操作');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _subscription?.cancel();
    _demoTimer?.cancel();
    for (final p in _pending.values) {
      if (!p.isCompleted) p.completeError(StateError('界面关闭'));
    }
    _pending.clear();
    super.dispose();
  }
}

String phaseLabel(String s) =>
    const {
      'idle': '待机',
      'ready': '准备就绪',
      'starting': '准备录制',
      'initializing': '初始化中 · 保持静止',
      'scanning': '正在建图',
      'finalizing': '正在保存 · 请勿断电',
      'viewing': '地图查看',
      'replaying': '项目回放',
      'error': '采集已中断',
    }[s] ??
    s;
String projectLabel(String s) =>
    const {
      'draft': '未开始',
      'starting': '准备中',
      'recording': '采集中',
      'finalizing': '保存中',
      'completed': '已完成',
      'interrupted': '已中断 · 数据保留',
    }[s] ??
    s;
String clock(num seconds) {
  final n = seconds.toInt();
  return '${(n ~/ 3600).toString().padLeft(2, '0')}:${(n ~/ 60 % 60).toString().padLeft(2, '0')}:${(n % 60).toString().padLeft(2, '0')}';
}
