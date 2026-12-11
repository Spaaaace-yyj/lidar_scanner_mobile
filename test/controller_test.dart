import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:lidar_scanner_mobile/scanner_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('scan state remains authoritative across a phone disconnect', () {
    final c = ScannerController();
    c.onNative({'type': 'link', 'state': 'ready', 'message': 'ready'});
    c.onMessage({
      'event': 'status',
      'data': {'active_project': 'p1', 'state': 'scanning', 'connected': true},
    });
    c.onNative({'type': 'link', 'state': 'waiting', 'message': 'detached'});
    expect(c.active, isTrue);
    expect(c.linked, isFalse);
    expect(c.canStart, isFalse);
    c.onNative({'type': 'link', 'state': 'ready', 'message': 'ready'});
    c.onMessage({
      'event': 'status',
      'data': {'active_project': 'p1', 'state': 'scanning', 'connected': true},
    });
    expect(c.active, isTrue);
    expect(c.status['active_project'], 'p1');
    c.dispose();
  });
  test('only draft project with healthy sensors can start', () {
    final c = ScannerController();
    c.linkState = 'ready';
    c.project = {'status': 'completed'};
    c.status = {'connected': true, 'state': 'viewing'};
    expect(c.canStart, isFalse);
    c.project = {'status': 'draft'};
    expect(c.canStart, isTrue);
    c.status['operation'] = 'scan_start';
    expect(c.canStart, isFalse);
    c.dispose();
  });
  test('no shutdown RPC is sent when controller is disposed', () async {
    final sent = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ScannerController.native, (call) async {
          sent.add(call.method);
          return null;
        });
    final c = ScannerController();
    c.status = {'active_project': 'p1'};
    c.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(sent, isEmpty);
  });
  test(
    'pending command fails on detach instead of silently retrying a mutation',
    () async {
      final sent = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(ScannerController.native, (call) async {
            sent.add(call.method);
            return null;
          });
      final c = ScannerController();
      c.linkState = 'ready';
      final command = c.command('scan.start');
      await Future<void>.delayed(Duration.zero);
      c.onNative({'type': 'link', 'state': 'waiting', 'message': 'detached'});
      await command;
      expect(c.error, contains('结果可能未知'));
      expect(sent, ['send']);
      c.dispose();
    },
  );
}
