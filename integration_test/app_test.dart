import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lidar_scanner_mobile/main.dart' as app;
import 'package:lidar_scanner_mobile/scanner_controller.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'native GLES demo uploads points and landscape controls remain usable',
    (tester) async {
      expect(
        demoBuild,
        isTrue,
        reason: 'Integration test must explicitly enable synthetic demo',
      );
      await app.main();
      await tester.pumpAndSettle();
      final deadline = DateTime.now().add(const Duration(seconds: 25));
      while (find.textContaining('60000 预览点').evaluate().isEmpty &&
          DateTime.now().isBefore(deadline)) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(find.textContaining('60000 预览点'), findsOneWidget);
      await tester.tap(find.text('启动雷达'));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('新建项目'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '移动端验收');
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始建图'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('正在建图'), findsOneWidget);
      await tester.tap(find.byTooltip('全屏查看'));
      await tester.pump();
      expect(find.text('结束保存'), findsOneWidget);
      expect(find.text('新建项目'), findsNothing);
      await tester.tap(find.byTooltip('跟随里程计'));
      await tester.pump();
      await tester.tap(find.byTooltip('适配全部点云'));
      await tester.pump();
      await tester.tap(find.text('结束保存'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '结束保存'));
      await tester.pumpAndSettle();
      expect(find.text('地图查看'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
