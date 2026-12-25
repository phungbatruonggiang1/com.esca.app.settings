import 'package:esca_settings/backend.dart';
import 'package:esca_settings/kit/kit.dart';
import 'package:esca_settings/main.dart';
import 'package:esca_settings/pages/ai_android_system.dart';
import 'package:esca_settings/pages/cloud_power_log.dart';
import 'package:esca_settings/pages/network.dart';
import 'package:esca_settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_backend.dart';

final now = DateTime(2026, 11, 23, 14, 32);

Future<FakeBackend> open(WidgetTester tester, {SettingsPage? page, FakeBackend? backend}) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final b = backend ?? FakeBackend();
  await tester.pumpWidget(SettingsApp(backend: b, status: FixedStatusSource(), initial: page, now: now));
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return b;
}

void main() {
  test('netmasks turn into prefixes and back', () {
    expect(prefixOf('255.255.255.0'), 24);
    expect(prefixOf('255.255.0.0'), 16);
    expect(prefixOf('255.0.255.0'), isNull);
    expect(prefixOf('22'), 22);
    expect(maskOf(20), '255.255.240.0');
  });

  test('ports describe their address and use', () {
    final b = FakeBackend();
    expect(b.ports[0].addressText, 'DHCP · 10.42.0.54');
    expect(b.ports[1].addressText, 'Static · 192.168.10.2');
    expect(b.ports[1].use, 'Camera network');
    expect(b.ports[0].speed, '1 Gb/s');
    final p = LanPort.fromJson(const {
      'interface': 'eth1',
      'present': true,
      'uplink': false,
      'link': {'carrier': true, 'speedMbps': 100, 'addresses': ['192.168.10.2/24']},
      'ipConfig': {'method': 'static', 'address': '192.168.10.2/24', 'role': 'cameras'},
    });
    expect(p.isStatic, isTrue);
    expect(p.role, 'cameras');
  });

  testWidgets('the overview shows every category with a line from its service', (tester) async {
    await open(tester);
    for (final t in pageTitles.values) {
      expect(find.text(t), findsOneWidget);
    }
    expect(find.text('4 × Ethernet · 2 connected'), findsOneWidget);
    expect(find.text('Connected · 2026.11.1'), findsOneWidget);
    expect(find.text('25W · 58 °C · L0'), findsOneWidget);
    expect(find.text('3 models · GPU'), findsOneWidget);
    expect(find.text('Running'), findsOneWidget);
  });

  testWidgets('searching narrows the categories', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'dhcp');
    await tester.pump();
    expect(find.text('Network'), findsOneWidget);
    expect(find.text('Android'), findsNothing);
  });

  testWidgets('a category opens beside the rail, and the rail switches pages', (tester) async {
    await open(tester);
    await tester.tap(find.text('Network'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('LAN 0 · eth0'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.tap(find.text('System'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Asia/Ho_Chi_Minh'), findsOneWidget);
    await tester.tap(find.text('‹ All settings'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Search settings'), findsOneWidget);
  });

  testWidgets('network: a port is edited to a static address and saved as a prefix', (tester) async {
    final b = await open(tester, page: SettingsPage.network);
    expect(find.text('1 Gb/s'), findsOneWidget);
    expect(find.text('No cable'), findsNWidgets(2));
    expect(find.text('Not fitted on this model'), findsOneWidget);
    await tester.tap(find.text('LAN 2 · eth2'));
    await tester.pump();
    expect(find.text('Edit LAN 2'), findsOneWidget);
    await tester.tap(find.text('Static'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextFormField, '').first, '192.168.20.5');
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(b.calls.single, 'link eth2 {method: static, role: uplink, address: 192.168.20.5/24}');
  });

  testWidgets('network: a bad address is refused before it reaches the service', (tester) async {
    final b = await open(tester, page: SettingsPage.network);
    await tester.tap(find.text('LAN 3 · eth3'));
    await tester.pump();
    await tester.tap(find.text('Static'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextFormField, '').first, '300.1');
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.textContaining('Enter an IPv4 address'), findsOneWidget);
    expect(b.calls, isEmpty);
  });

  testWidgets('bluetooth: paired sensors, nearby ones from the scan, pair and forget', (tester) async {
    final b = await open(tester, page: SettingsPage.bluetooth);
    expect(b.calls, contains('scan true'));
    expect(find.text('USB dongle'), findsOneWidget);
    expect(find.text('Temp sensor · Line 2'), findsOneWidget);
    expect(find.text('Unnamed BLE device'), findsOneWidget);
    b.found$.add(const BleDevice('AA:BB:CC:00:00:04', 'Door sensor 4', -74, false));
    await tester.pump();
    expect(find.text('Door sensor 4'), findsOneWidget);
    await tester.tap(find.text('Pair').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(b.calls, contains('pair 3C:71:BF:00:12:34'));
    await tester.tap(find.text('Forget'));
    await tester.pump();
    expect(b.calls, contains('forget C4:7C:8D:6A:11:02'));
    await tester.tap(find.text('Allow'));
    await tester.pump();
    expect(b.calls, contains('setup 300'));
  });

  testWidgets('cloud: connection state and re-registering', (tester) async {
    final b = await open(tester, page: SettingsPage.cloud);
    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('esca-dxu-0003-49d1'), findsOneWidget);
    expect(find.text('2026.11.1 · image'), findsOneWidget);
    await tester.tap(find.text('Re-register device'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(b.calls, ['forget-cloud', 'onboard']);
  });

  testWidgets('power: readings, level and switching the power mode', (tester) async {
    final b = await open(tester, page: SettingsPage.power);
    expect(find.text('58 °C'), findsOneWidget);
    expect(find.text('14.2 W'), findsOneWidget);
    expect(find.text('Protection L0 · Normal'), findsOneWidget);
    await tester.tap(find.text('15W'));
    await tester.pump();
    expect(b.calls, contains('mode 15W'));
  });

  testWidgets('log: entries in words, filtered, exported', (tester) async {
    final b = await open(tester, page: SettingsPage.log);
    expect(find.text('Refused'), findsOneWidget);
    expect(find.text('relay.on heater · board at L2'), findsOneWidget);
    expect(find.text('Reducing load · temperature'), findsOneWidget);
    await tester.tap(find.text('Faults'));
    await tester.pump();
    expect(find.text('SystemUI crashed on first start · session restarted'), findsOneWidget);
    expect(find.text('Refused'), findsNothing);
    await tester.tap(find.text('Export'));
    await tester.pump();
    expect(b.calls, contains('export usb'));
  });

  testWidgets('AI & models: where each runs and unloading', (tester) async {
    final b = await open(tester, page: SettingsPage.ai);
    expect(find.text('detector-yolox'), findsOneWidget);
    expect(find.text('Loaded'), findsOneWidget);
    expect(find.text('GPU · TensorRT'), findsNWidgets(2));
    expect(find.text('CPU · TFLite'), findsOneWidget);
    expect(find.text('2 found on the network · 1 accept offloaded work'), findsOneWidget);
    await tester.tap(find.text('Unload idle models'));
    await tester.pump();
    expect(b.calls, ['unload detector-yolox']);
  });

  testWidgets('android: state, apps and its preferences', (tester) async {
    final b = await open(tester, page: SettingsPage.android);
    expect(find.text('Running'), findsOneWidget);
    expect(find.text('3.9 GB'), findsOneWidget);
    expect(find.text('location needs GPS'), findsOneWidget);
    await tester.tap(find.byType(EscaSwitch).last);
    await tester.pump();
    expect(b.calls, contains('pref android.autostart=true'));
    await tester.tap(find.text('Stop'));
    await tester.pump();
    expect(b.calls, contains('android stop'));
  });

  testWidgets('system: about, time and the theme preference', (tester) async {
    final b = await open(tester, page: SettingsPage.system);
    expect(find.text('CONTEC DX-U2100'), findsOneWidget);
    expect(find.text('14:32 · synced'), findsOneWidget);
    expect(find.text('R39.2.1 · kernel 6.8.12'), findsOneWidget);
    await tester.tap(find.text('Light'));
    await tester.pump();
    expect(b.calls, contains('pref ui.theme=light'));
    await tester.tap(find.text('Restart'));
    await tester.pump();
    expect(b.calls, contains('restart'));
  });

  test('pages are found by the names other applications use', () {
    expect(pageFrom('logs'), SettingsPage.log);
    expect(pageFrom('bluetooth'), SettingsPage.bluetooth);
    expect(pageFrom('nope'), isNull);
    expect(usedBy('abnet'), 'ADAS Perception');
    expect(logMatches(FakeBackend().entries.first, LogFilter.refused), isTrue);
  });
}
