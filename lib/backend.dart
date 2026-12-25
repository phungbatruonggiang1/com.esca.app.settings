// Everything Settings shows and changes, behind one interface so each page
// can be tested without the bus. Settings holds no state of its own: every
// value is the owning service's answer.
//
//   Network          Settings1.Ethernet (ListLinks, SetLinkConfig), .Modem
//   Bluetooth & BLE  Settings1.Bluetooth (adapter), Ble1 (scan, pair, setup)
//   Cloud & updates  Cloud1, Log1 (update history)
//   Power & thermal  Health1, Guard1, Power1
//   Log              Log1
//   AI & models      Inference1, Capability1, AiServer1
//   Android          Android1, preferences
//   System           Settings1.System, preferences, Power1.Restart

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';

import 'kit/kit.dart';

// --- what the pages show --------------------------------------------------------

@immutable
class LanPort {
  const LanPort({
    required this.iface,
    this.present = true,
    this.carrier = false,
    this.speedMbps = 0,
    this.addresses = const [],
    this.gateway = '',
    this.isStatic = false,
    this.staticAddress = '',
    this.staticGateway = '',
    this.dns = const [],
    this.role = 'uplink',
    this.uplink = false,
    this.unconfirmed = false,
  });

  factory LanPort.fromJson(Map<String, Object?> j) {
    final link = (j['link'] as Map?)?.cast<String, Object?>() ?? const {};
    final ip = (j['ipConfig'] as Map?)?.cast<String, Object?>() ?? const {};
    return LanPort(
      iface: j['interface'] as String? ?? '',
      present: j['present'] as bool? ?? false,
      carrier: link['carrier'] as bool? ?? false,
      speedMbps: asInt(link['speedMbps']) ?? 0,
      addresses: [for (final a in (link['addresses'] as List? ?? const [])) '$a'],
      gateway: link['gateway'] as String? ?? '',
      isStatic: ip['method'] == 'static',
      staticAddress: ip['address'] as String? ?? '',
      staticGateway: ip['gateway'] as String? ?? '',
      dns: [for (final d in (ip['dns'] as List? ?? const [])) '$d'],
      role: ip['role'] as String? ?? 'uplink',
      uplink: j['uplink'] as bool? ?? false,
      unconfirmed: j['unconfirmed'] as bool? ?? false,
    );
  }

  final String iface;
  final bool present, carrier;
  final int speedMbps;
  final List<String> addresses;
  final String gateway;
  final bool isStatic;
  final String staticAddress, staticGateway;
  final List<String> dns;

  /// uplink, cameras, devices or local: what the port is for.
  final String role;
  final bool uplink;

  /// A changed address waiting to be confirmed, or it is reverted.
  final bool unconfirmed;

  String get speed => speedMbps >= 1000 ? '${speedMbps ~/ 1000} Gb/s' : '$speedMbps Mb/s';

  String get addressText {
    final first = addresses.isEmpty ? '' : addresses.first.split('/').first;
    if (isStatic) return 'Static · ${staticAddress.split('/').first}';
    return first.isEmpty ? 'DHCP' : 'DHCP · $first';
  }

  String get use => switch (role) {
        'cameras' => 'Camera network',
        'devices' => 'Device network',
        'local' => 'Local only',
        _ => uplink ? 'Internet (uplink)' : 'Internet',
      };
}

@immutable
class BtAdapter {
  const BtAdapter({this.present = false, this.powered = false, this.name = '', this.address = ''});

  final bool present, powered;
  final String name, address;
}

@immutable
class BleDevice {
  const BleDevice(this.address, this.name, this.rssi, this.paired);

  final String address, name;
  final int rssi;
  final bool paired;
}

@immutable
class CloudStatus {
  const CloudStatus({this.phase = '', this.deviceId = '', this.connected = false, this.registered = false, this.lastError = '', this.queued = 0});

  final String phase, deviceId;
  final bool connected, registered;
  final String lastError;
  final int queued;
}

@immutable
class LogEntry {
  const LogEntry(this.seq, this.time, this.source, this.kind, this.data);

  final int seq;
  final DateTime time;
  final String source, kind;

  /// The event's JSON payload.
  final Object? data;
}

@immutable
class ModelInfo {
  const ModelInfo({required this.name, required this.state, this.preferred = '', this.loaded = '', this.bytes = 0, this.error = ''});

  final String name;

  /// registered, loading, loaded, failed …
  final String state;

  /// Backends it prefers and where it is loaded ("TENSORRT", "CPU").
  final String preferred, loaded;
  final int bytes;
  final String error;
}

@immutable
class AiSummary {
  const AiSummary({this.models = const [], this.tensorrt, this.gpuGrantedPct, this.boards = 0, this.offload = 0, this.aiServer});

  final List<ModelInfo> models;

  /// TensorRT version, null without it.
  final String? tensorrt;
  final int? gpuGrantedPct;

  /// Other ESCA boards found, and how many accept offloaded work.
  final int boards, offload;

  /// The AI server's state, null when it is not running.
  final String? aiServer;
}

@immutable
class AndroidInfo {
  const AndroidInfo({this.state = 'unavailable', this.reason = '', this.rssMb, this.packages = const []});

  final String state, reason;
  final int? rssMb;
  final List<(String, String)> packages;
}

@immutable
class SystemInfo {
  const SystemInfo({
    this.time,
    this.timezone = '',
    this.ntp = false,
    this.synced = false,
    this.hostname = '',
    this.board = '',
    this.module = '',
    this.version = '',
    this.l4t = '',
    this.kernel = '',
  });

  final DateTime? time;
  final String timezone;
  final bool ntp, synced;
  final String hostname, board, module, version, l4t, kernel;
}

/// One point of a metric's history: (time, value).
typedef Sample = (DateTime, double);

abstract interface class SettingsBackend {
  // Network
  Future<List<LanPort>> lanPorts();
  Future<Map<String, Object?>?> modem();
  Future<void> setLinkConfig(String iface, Map<String, Object?> config);
  Future<void> confirmLink(String iface);

  // Bluetooth & BLE
  Future<BtAdapter> adapter();
  Future<void> setPowered(bool on);
  Future<List<BleDevice>> bleDevices();
  Future<void> bleScan(bool on);
  Stream<BleDevice> get bleFound;
  Future<void> blePair(String address);
  Future<void> bleForget(String address);
  Future<void> openPhoneSetup(int seconds);

  // Cloud & updates
  Future<CloudStatus?> cloud();
  Future<void> startOnboarding();
  Future<void> forgetCloud();

  // Power & thermal
  Future<Map<String, double>> health();
  Future<List<Sample>> history(String metric, Duration span);
  Future<GuardLevel?> level();
  Future<List<String>> powerModes();
  Future<String?> powerMode();
  Future<void> setPowerMode(String name);

  // Log
  Future<List<LogEntry>> log({String? kind, Duration span = const Duration(days: 7), int limit = 200});
  Future<String> exportLog(String target);

  // AI & models
  Future<AiSummary> ai();
  Future<void> unloadModel(String name);
  Future<void> refreshModels();

  // Android
  Future<AndroidInfo> android();
  Future<void> androidStart();
  Future<void> androidStop();

  // System
  Future<SystemInfo> system();
  Future<void> setTimezone(String zone);
  Future<void> setNtp(bool on);
  Future<void> restart();

  // Preferences
  Future<Map<String, Object?>> preferences();
  Future<void> setPreference(String key, Object value);

  /// Anything changed that a page shows: look again.
  Stream<void> get changed;
  Future<void> dispose();
}

// --- the bus --------------------------------------------------------------------

class DBusSettingsBackend implements SettingsBackend {
  DBusSettingsBackend([DBusClient? client]) : _c = client ?? escaBus();

  final DBusClient _c;
  static const _s = 'vn.sparc.esca.Settings1';
  static const _ble = 'vn.sparc.esca.Ble1';

  Future<List<DBusValue>> _settings(String iface, String method, [List<DBusValue> args = const []]) =>
      escaCall(_c, _s, method, args, iface: '$_s.$iface', timeout: const Duration(seconds: 20));

  @override
  Future<List<LanPort>> lanPorts() async {
    final r = await _settings('Ethernet', 'ListLinks');
    final j = escaJson(r.first);
    return [for (final l in (j as List? ?? const [])) LanPort.fromJson((l as Map).cast<String, Object?>())];
  }

  @override
  Future<Map<String, Object?>?> modem() async {
    try {
      final j = escaJson((await _settings('Modem', 'GetState')).first);
      return (j as Map?)?.cast<String, Object?>();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> setLinkConfig(String iface, Map<String, Object?> config) async {
    await _settings('Ethernet', 'SetLinkConfig', [DBusString(iface), DBusString(jsonEncode(config))]);
  }

  @override
  Future<void> confirmLink(String iface) async {
    await _settings('Ethernet', 'ConfirmIpConfig', [DBusString(iface)]);
  }

  @override
  Future<BtAdapter> adapter() async {
    final r = await escaTry(_c, _s, 'GetState', const [], '$_s.Bluetooth');
    final j = (r == null ? null : escaJson(r.first) as Map?)?.cast<String, Object?>() ?? const {};
    return BtAdapter(
      present: j['present'] == true,
      powered: j['powered'] == true,
      name: j['name'] as String? ?? '',
      address: j['address'] as String? ?? '',
    );
  }

  @override
  Future<void> setPowered(bool on) async {
    await _settings('Bluetooth', 'SetPowered', [DBusBoolean(on)]);
  }

  @override
  Future<List<BleDevice>> bleDevices() async {
    final r = await escaCall(_c, _ble, 'ListDevices', const []);
    return [
      for (final d in (r.first as DBusArray).children)
        if (d is DBusStruct)
          BleDevice(d.children[0].asString(), d.children[1].asString(), d.children[2].asInt16(), d.children[3].asBoolean()),
    ];
  }

  @override
  Future<void> bleScan(bool on) async {
    await escaCall(_c, _ble, 'Scan', [DBusBoolean(on), DBusArray.string(const [])]);
  }

  @override
  Stream<BleDevice> get bleFound => escaSignals(_c, _ble, 'DeviceFound')
      .map((s) => BleDevice(s.values[0].asString(), s.values[1].asString(), s.values[2].asInt16(), false));

  @override
  Future<void> blePair(String address) async {
    await escaCall(_c, _ble, 'Pair', [DBusString(address)], timeout: const Duration(seconds: 60));
  }

  @override
  Future<void> bleForget(String address) async {
    await escaCall(_c, _ble, 'Forget', [DBusString(address)]);
  }

  @override
  Future<void> openPhoneSetup(int seconds) async {
    await escaCall(_c, _ble, 'OpenSetup', [DBusUint32(seconds)]);
  }

  @override
  Future<CloudStatus?> cloud() async {
    final r = await escaTry(_c, 'vn.sparc.esca.Cloud1', 'GetStatus');
    if (r == null) return null;
    final m = escaDict(r.first);
    return CloudStatus(
      phase: m['phase'] as String? ?? '',
      deviceId: m['device_id'] as String? ?? '',
      connected: m['connected'] == true,
      registered: m['registered'] == true,
      lastError: m['last_error'] as String? ?? '',
      queued: asInt(m['queued']) ?? 0,
    );
  }

  @override
  Future<void> startOnboarding() async {
    await escaCall(_c, 'vn.sparc.esca.Cloud1', 'StartOnboarding', [const DBusUint32(600)]);
  }

  @override
  Future<void> forgetCloud() async {
    await escaCall(_c, 'vn.sparc.esca.Cloud1', 'Forget', const []);
  }

  @override
  Future<Map<String, double>> health() async {
    final r = await escaTry(_c, 'vn.sparc.esca.Health1', 'GetSnapshot');
    if (r == null) return const {};
    final out = <String, double>{};
    for (final e in escaDict(r.first).entries) {
      final v = e.value;
      final d = v is List && v.isNotEmpty ? asDouble(v.first) : asDouble(v);
      if (d != null) out[e.key] = d;
    }
    return out;
  }

  @override
  Future<List<Sample>> history(String metric, Duration span) async {
    final r = await escaTry(_c, 'vn.sparc.esca.Health1', 'GetHistory', [DBusString(metric), DBusUint32(span.inSeconds)]);
    if (r == null) return const [];
    return [
      for (final p in (r.first as DBusArray).children)
        if (p is DBusStruct) (DateTime.fromMillisecondsSinceEpoch(p.children[0].asUint64()), p.children[1].asDouble()),
    ];
  }

  @override
  Future<GuardLevel?> level() async {
    final r = await escaTry(_c, 'vn.sparc.esca.Guard1', 'GetLevel');
    return r == null ? null : GuardLevel(r[0].asUint32(), r[1].asStringArray().toList());
  }

  @override
  Future<List<String>> powerModes() async {
    final r = await escaTry(_c, 'vn.sparc.esca.Power1', 'ListModes');
    if (r == null) return const [];
    return [for (final m in (r.first as DBusArray).children) if (m is DBusStruct) m.children[1].asString()];
  }

  @override
  Future<String?> powerMode() async => (await escaTry(_c, 'vn.sparc.esca.Power1', 'GetMode'))?.first.asString();

  @override
  Future<void> setPowerMode(String name) async {
    await escaCall(_c, 'vn.sparc.esca.Power1', 'SetMode', [DBusString(name)], timeout: const Duration(seconds: 30));
  }

  @override
  Future<List<LogEntry>> log({String? kind, Duration span = const Duration(days: 7), int limit = 200}) async {
    final from = DateTime.now().subtract(span).millisecondsSinceEpoch;
    final r = await escaCall(_c, 'vn.sparc.esca.Log1', 'Query', [
      DBusDict.stringVariant({
        'from': DBusUint64(from),
        'limit': DBusUint32(limit),
        if (kind != null) 'kind': DBusString(kind),
      })
    ]);
    final out = <LogEntry>[];
    for (final e in (r.first as DBusArray).children) {
      if (e is! DBusStruct) continue;
      Object? data;
      try {
        data = jsonDecode(e.children[4].asString());
      } catch (_) {
        data = e.children[4].asString();
      }
      out.add(LogEntry(e.children[0].asUint64(), DateTime.fromMillisecondsSinceEpoch(e.children[1].asUint64()),
          e.children[2].asString(), e.children[3].asString(), data));
    }
    out.sort((a, b) => b.time.compareTo(a.time));
    return out;
  }

  @override
  Future<String> exportLog(String target) async {
    final r = await escaCall(_c, 'vn.sparc.esca.Log1', 'Export',
        [const DBusUint64(0), DBusUint64(DateTime.now().millisecondsSinceEpoch), DBusString(target)]);
    return r.first.asString();
  }

  @override
  Future<AiSummary> ai() async {
    const inf = 'vn.sparc.esca.Inference1';
    final rows = await escaTry(_c, inf, 'ListModels');
    final models = <ModelInfo>[
      if (rows != null)
        for (final m in (rows.first as DBusArray).children)
          if (m is DBusStruct)
            ModelInfo(
              name: m.children[0].asString(),
              state: m.children[1].asString(),
              preferred: m.children[2].asString(),
              loaded: m.children[3].asString(),
              bytes: m.children[5].asUint64(),
              error: m.children[6].asString(),
            ),
    ];
    final budget = await escaTry(_c, inf, 'GetBudget');
    final b = budget == null ? const <String, Object?>{} : escaDict(budget.first);
    Future<int> count(String value) async {
      final r = await escaTry(_c, 'vn.sparc.esca.Capability1', 'FindDevices', [const DBusString('/load/accepts_offload'), DBusString(value)]);
      return r == null ? 0 : (r.first as DBusArray).children.length;
    }

    final yes = await count('true');
    final no = await count('false');
    final server = await escaTry(_c, 'vn.sparc.esca.AiServer1', 'GetHealth');
    String? serverState;
    if (server != null) {
      final h = escaPlain(server.first);
      serverState = h is Map ? '${h['state'] ?? h['status'] ?? 'running'}' : '$h';
    }
    return AiSummary(
      models: models,
      tensorrt: b['tensorrt'] == true ? '${b['version'] ?? ''}' : null,
      gpuGrantedPct: asInt(b['granted_pct']),
      boards: yes + no,
      offload: yes,
      aiServer: serverState,
    );
  }

  @override
  Future<void> unloadModel(String name) async {
    await escaCall(_c, 'vn.sparc.esca.Inference1', 'UnloadModel', [DBusString(name)]);
  }

  @override
  Future<void> refreshModels() async {
    await escaCall(_c, 'vn.sparc.esca.Inference1', 'Refresh', const []);
  }

  @override
  Future<AndroidInfo> android() async {
    const a = 'vn.sparc.esca.Android1';
    final st = await escaTry(_c, a, 'GetState');
    if (st == null) return const AndroidInfo();
    final usage = await escaTry(_c, a, 'GetUsage');
    final pk = await escaTry(_c, a, 'ListPackages');
    return AndroidInfo(
      state: st[0].asString(),
      reason: st[1].asString(),
      rssMb: usage == null ? null : asInt(escaDict(usage.first)['rss_mb']),
      packages: [
        if (pk != null)
          for (final p in (pk.first as DBusArray).children)
            if (p is DBusStruct) (p.children[0].asString(), p.children[1].asString()),
      ],
    );
  }

  @override
  Future<void> androidStart() async {
    await escaCall(_c, 'vn.sparc.esca.Android1', 'Start', const [], timeout: const Duration(seconds: 30));
  }

  @override
  Future<void> androidStop() async {
    await escaCall(_c, 'vn.sparc.esca.Android1', 'Stop', [const DBusString('settings')], timeout: const Duration(seconds: 30));
  }

  static Future<String> _read(String path) async {
    try {
      return (await File(path).readAsString()).replaceAll('\u0000', '').trim();
    } catch (_) {
      return '';
    }
  }

  @override
  Future<SystemInfo> system() async {
    final r = await escaTry(_c, _s, 'GetState', const [], '$_s.System');
    final j = (r == null ? null : escaJson(r.first) as Map?)?.cast<String, Object?>() ?? const {};
    var version = '';
    for (final line in (await _read('/etc/os-release')).split('\n')) {
      if (line.startsWith('VERSION_ID=')) version = line.substring(11).replaceAll('"', '');
    }
    final l4t = RegExp(r'R(\d+) \(release\), REVISION: ([\d.]+)').firstMatch(await _read('/etc/nv_tegra_release'));
    final kernel = (await _read('/proc/sys/kernel/osrelease')).split('-').first;
    final t = j['time'];
    return SystemInfo(
      time: t is String ? DateTime.tryParse(t) : (t is num ? DateTime.fromMillisecondsSinceEpoch(t.toInt() * 1000) : null),
      timezone: j['timezone'] as String? ?? '',
      ntp: j['ntp'] == true,
      synced: j['synced'] == true,
      hostname: j['hostname'] as String? ?? '',
      board: await _read('/proc/device-tree/model'),
      module: await _read('/proc/device-tree/nvidia,dtsfilename').then((s) => s.split('/').last.replaceAll('.dts', '')),
      version: version,
      l4t: l4t == null ? '' : 'R${l4t.group(1)}.${l4t.group(2)}',
      kernel: kernel,
    );
  }

  @override
  Future<void> setTimezone(String zone) async {
    await _settings('System', 'SetTimezone', [DBusString(zone)]);
  }

  @override
  Future<void> setNtp(bool on) async {
    await _settings('System', 'SetNtp', [DBusBoolean(on)]);
  }

  @override
  Future<void> restart() async {
    await escaCall(_c, 'vn.sparc.esca.Power1', 'Restart', [const DBusString('settings')]);
  }

  @override
  Future<Map<String, Object?>> preferences() async {
    final r = await escaTry(_c, _s, 'List', [const DBusString('')], '$_s.Preferences');
    final j = r == null ? null : escaJson(r.first);
    return (j as Map?)?.cast<String, Object?>() ?? const {};
  }

  @override
  Future<void> setPreference(String key, Object value) async {
    await _settings('Preferences', 'Set', [DBusString(key), DBusString(jsonEncode(value))]);
  }

  @override
  Stream<void> get changed => StreamGroupLite.merge<Object?>([
        escaSignals(_c, _s, 'Changed', iface: '$_s.Ethernet'),
        escaSignals(_c, _s, 'UplinkChanged', iface: '$_s.Ethernet'),
        escaSignals(_c, _s, 'Changed', iface: '$_s.Bluetooth'),
        escaSignals(_c, _s, 'PreferenceChanged', iface: '$_s.Preferences'),
        escaSignals(_c, 'vn.sparc.esca.Cloud1', 'PhaseChanged'),
        escaSignals(_c, 'vn.sparc.esca.Cloud1', 'ConnectionChanged'),
        escaSignals(_c, 'vn.sparc.esca.Android1', 'StateChanged'),
        escaSignals(_c, 'vn.sparc.esca.Power1', 'ModeChanged'),
        escaSignals(_c, 'vn.sparc.esca.Guard1', 'LevelChanged'),
        escaSignals(_c, 'vn.sparc.esca.Inference1', 'ModelStateChanged'),
      ]).map((_) {});

  @override
  Future<void> dispose() => _c.close();
}

/// Merges streams; enough of package:async's StreamGroup for this.
class StreamGroupLite {
  static Stream<T> merge<T>(List<Stream<T>> streams) {
    late StreamController<T> c;
    final subs = <StreamSubscription<T>>[];
    c = StreamController<T>.broadcast(
      onListen: () {
        for (final s in streams) {
          subs.add(s.listen(c.add, onError: (Object _) {}));
        }
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
        subs.clear();
      },
    );
    return c.stream;
  }
}
