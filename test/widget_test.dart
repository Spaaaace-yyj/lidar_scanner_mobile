import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lidar_scanner_mobile/main.dart';
import 'package:lidar_scanner_mobile/scanner_controller.dart';

void main() {
  testWidgets(
    'landscape fullscreen keeps status and save action, menu remains reachable',
    (tester) async {
      tester.view.physicalSize = const Size(900, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            ScannerController.native,
            (_) async => null,
          );
      final c = ScannerController();
      c.linkState = 'ready';
      c.status = {
        'state': 'scanning',
        'active_project': 'p1',
        'connected': true,
        'duration': 10,
        'rates': {'imu_hz': 200},
      };
      c.project = {'name': '测试扫描'};
      await tester.pumpWidget(ScannerApp(controller: c));
      await tester.pump();
      expect(find.text('结束保存'), findsOneWidget);
      await tester.tap(find.byTooltip('全屏查看'));
      await tester.pump();
      expect(find.text('结束保存'), findsOneWidget);
      expect(find.text('正在建图'), findsOneWidget);
      expect(find.text('新建项目'), findsNothing);
      await tester.tap(find.byTooltip('菜单'));
      await tester.pumpAndSettle();
      expect(find.text('扫描项目'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('退出手机界面'),
        180,
        scrollable: find
            .descendant(
              of: find.byType(Drawer),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.text('退出手机界面'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
  testWidgets('project UI fits a small landscape viewport', (tester) async {
    tester.view.physicalSize = const Size(740, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final c = ScannerController();
    c.linkState = 'ready';
    c.page = 'projects';
    c.projects = [
      {'id': 'p', 'name': '一层走廊', 'status': 'completed', 'point_count': 10000},
    ];
    await tester.pumpWidget(ScannerApp(controller: c));
    await tester.pump();
    expect(find.text('一层走廊'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
  testWidgets(
    'replay slider keeps the finger position during backend progress events',
    (tester) async {
      tester.view.physicalSize = const Size(900, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final c = ScannerController(demo: true);
      c.linkState = 'ready';
      c.replay = {
        'duration': 100.0,
        'position': 10.0,
        'speed': 1.0,
        'playing': false,
      };
      await tester.pumpWidget(ScannerApp(controller: c));
      await tester.pump();
      final slider = find.byType(Slider);
      final gesture = await tester.startGesture(tester.getCenter(slider));
      await gesture.moveBy(const Offset(70, 0));
      await tester.pump();
      final dragged = tester.widget<Slider>(slider).value;
      c.onMessage({
        'event': 'replay',
        'data': {
          'duration': 100.0,
          'position': 11.0,
          'speed': 1.0,
          'playing': false,
        },
      });
      await tester.pump();
      expect(tester.widget<Slider>(slider).value, dragged);
      await gesture.up();
      await tester.pump();
      expect(c.replay['position'], closeTo(dragged, .1));
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
}
