import 'dart:async';

import 'package:esca_settings/backend.dart';
import 'package:esca_settings/kit/kit.dart';

/// The services as a fixed set of answers, recording what is asked of them.
class FakeBackend implements SettingsBackend {
  final calls = <String>[];
  final changed$ = StreamController<void>.broadcast();
  final found$ = StreamController<BleDevice>.broadcast();

  List<LanPort> ports = const [
    LanPort(iface: 'eth0', carrier: true, speedMbps: 1000, addresses: ['10.42.0.54/24'], gateway: '10.42.0.1', uplink: true),
    LanPort(iface: 'eth1', carrier: true, speedMbps: 100, isStatic: true, staticAddress: '192.168.10.2/24', role: 'cameras'),
    LanPort(iface: 'eth2'),
    LanPort(iface: 'eth3'),
  ];
  Map<String, Object?>? modemState = const {'present': false};
  BtAdapter bt = const BtAdapter(present: true, powered: true, name: 'hci0', address: '00:1A:7D:DA:71:13');
  List<BleDevice> ble = const [
    BleDevice('C4:7C:8D:6A:11:02', 'Temp sensor · Line 2', -58, true),
    BleDevice('3C:71:BF:00:12:34', '', -61, false),
  ];
  CloudStatus? cloudStatus = const CloudStatus(phase: 'online', deviceId: 'esca-dxu-0003-49d1', connected: true, registered: true);
  Map<String, double> healthNow = const {
    'tj_c': 58,
    'vdd_in_mw': 14200,
    'cpu_load_pct': 22,
    'gpu_load_pct': 31,
    'mem_free_mb': 3174,
    'mem_total_mb': 7620,
  };
  GuardLevel? guard = GuardLevel.normal;
  List<String> modes = const ['25W', '15W', '7W'];
  String? mode = '25W';
  List<LogEntry> entries = [
    LogEntry(5, DateTime(2026, 11, 23, 14, 42), 'guard', 'deny', const {'action': 'relay.on', 'target': 'heater', 'reason': 'board at L2'}),
    LogEntry(4, DateTime(2026, 11, 23, 14, 41), 'guard', 'level', const {'level': 2, 'previous': 1, 'reasons': ['tj-shed']}),
    LogEntry(3, DateTime(2026, 11, 23, 14, 30), 'guard', 'level', const {'level': 1, 'previous': 0, 'reasons': ['tj-rising']}),
    LogEntry(2, DateTime(2026, 11, 23, 9, 12), 'android', 'fault', const {'message': 'SystemUI crashed on first start · session restarted'}),
    LogEntry(1, DateTime(2026, 11, 20, 8, 0), 'cloud', 'update', const {'version': '2026.11.1', 'type': 'image', 'result': 'OK'}),
  ];
  AiSummary aiNow = const AiSummary(
    models: [
      ModelInfo(name: 'detector-yolox', state: 'loaded', preferred: 'TENSORRT', loaded: 'TENSORRT', bytes: 36 << 20),
      ModelInfo(name: 'abnet', state: 'registered', preferred: 'TENSORRT'),
      ModelInfo(name: 'ssd-mobilenet', state: 'registered', preferred: 'CPU', bytes: 6 << 20),
    ],
    tensorrt: '10.16.2',
    gpuGrantedPct: 60,
    boards: 2,
    offload: 1,
    aiServer: 'ready',
  );
  AndroidInfo androidNow = const AndroidInfo(state: 'ready', rssMb: 3990, packages: [
    ('com.google.android.apps.maps', 'Maps'),
    ('com.android.vending', 'Google Play Store'),
    ('com.google.android.googlequicksearchbox', 'Google'),
  ]);
  SystemInfo sys = SystemInfo(
    time: DateTime(2026, 11, 23, 14, 32),
    timezone: 'Asia/Ho_Chi_Minh',
    ntp: true,
    synced: true,
    hostname: 'esca-dxu-0003',
    board: 'CONTEC DX-U2100',
    module: 'p3768-0000+p3767-0003',
    version: '2026.11.1',
    l4t: 'R39.2.1',
    kernel: '6.8.12',
  );
  Map<String, Object?> prefs = {'ui.theme': 'dark', 'ui.brightness': 80, 'android.idle_stop': true, 'android.autostart': false};

  @override
  Future<List<LanPort>> lanPorts() async => ports;
  @override
  Future<Map<String, Object?>?> modem() async => modemState;
  @override
  Future<void> setLinkConfig(String iface, Map<String, Object?> config) async => calls.add('link $iface $config');
  @override
  Future<void> confirmLink(String iface) async => calls.add('confirm $iface');
  @override
  Future<BtAdapter> adapter() async => bt;
  @override
  Future<void> setPowered(bool on) async => calls.add('powered $on');
  @override
  Future<List<BleDevice>> bleDevices() async => ble;
  @override
  Future<void> bleScan(bool on) async => calls.add('scan $on');
  @override
  Stream<BleDevice> get bleFound => found$.stream;
  @override
  Future<void> blePair(String address) async => calls.add('pair $address');
  @override
  Future<void> bleForget(String address) async => calls.add('forget $address');
  @override
  Future<void> openPhoneSetup(int seconds) async => calls.add('setup $seconds');
  @override
  Future<CloudStatus?> cloud() async => cloudStatus;
  @override
  Future<void> startOnboarding() async => calls.add('onboard');
  @override
  Future<void> forgetCloud() async => calls.add('forget-cloud');
  @override
  Future<Map<String, double>> health() async => healthNow;
  @override
  Future<List<Sample>> history(String metric, Duration span) async => [
        for (var i = 0; i < 24; i++)
          (DateTime(2026, 11, 22, 15).add(Duration(hours: i)), metric == 'tj_c' ? 50.0 + (i % 6) * 3 : 9000.0 + i * 200),
      ];
  @override
  Future<GuardLevel?> level() async => guard;
  @override
  Future<List<String>> powerModes() async => modes;
  @override
  Future<String?> powerMode() async => mode;
  @override
  Future<void> setPowerMode(String name) async => calls.add('mode $name');
  @override
  Future<List<LogEntry>> log({String? kind, Duration span = const Duration(days: 7), int limit = 200}) async =>
      entries.where((e) => kind == null || e.kind == kind).toList();
  @override
  Future<String> exportLog(String target) async {
    calls.add('export $target');
    return '/media/usb/esca-events-1.jsonl';
  }

  @override
  Future<AiSummary> ai() async => aiNow;
  @override
  Future<void> unloadModel(String name) async => calls.add('unload $name');
  @override
  Future<void> refreshModels() async => calls.add('refresh');
  @override
  Future<AndroidInfo> android() async => androidNow;
  @override
  Future<void> androidStart() async => calls.add('android start');
  @override
  Future<void> androidStop() async => calls.add('android stop');
  @override
  Future<SystemInfo> system() async => sys;
  @override
  Future<void> setTimezone(String zone) async => calls.add('tz $zone');
  @override
  Future<void> setNtp(bool on) async => calls.add('ntp $on');
  @override
  Future<void> restart() async => calls.add('restart');
  @override
  Future<Map<String, Object?>> preferences() async => prefs;
  @override
  Future<void> setPreference(String key, Object value) async {
    calls.add('pref $key=$value');
    prefs = {...prefs, key: value};
  }

  @override
  Stream<void> get changed => changed$.stream;
  @override
  Future<void> dispose() async {}
}
