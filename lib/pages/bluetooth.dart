// S2 · Bluetooth & BLE: the adapter (a USB dongle on this board), paired
// BLE sensors, and nearby ones to pair, through esca-bled (Ble1). A phone
// running the ESCA setup app is let in through Ble1.OpenSetup.

import 'dart:async';

import 'package:flutter/material.dart';

import '../backend.dart';
import '../kit/kit.dart';
import 'common.dart';

class BluetoothPage extends StatefulWidget {
  const BluetoothPage({super.key, required this.backend});

  final SettingsBackend backend;

  @override
  State<BluetoothPage> createState() => _BluetoothPageState();
}

class _BluetoothPageState extends State<BluetoothPage> {
  final _nearby = <String, BleDevice>{};
  StreamSubscription<BleDevice>? _found;
  bool _scanning = false;
  final _pairing = <String>{};

  @override
  void initState() {
    super.initState();
    _found = widget.backend.bleFound.listen((d) => setState(() => _nearby[d.address] = d), onError: (_) {});
    _startScan();
  }

  Future<void> _startScan() async {
    try {
      await widget.backend.bleScan(true);
      if (mounted) setState(() => _scanning = true);
    } catch (_) {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  void dispose() {
    _found?.cancel();
    if (_scanning) unawaited(widget.backend.bleScan(false).catchError((_) {}));
    super.dispose();
  }

  Future<(BtAdapter, List<BleDevice>)> _load() async {
    final a = await widget.backend.adapter();
    List<BleDevice> devices;
    try {
      devices = await widget.backend.bleDevices();
    } catch (_) {
      devices = const [];
    }
    return (a, devices);
  }

  Future<void> _pair(BleDevice d, Future<void> Function() reload) async {
    setState(() => _pairing.add(d.address));
    await escaAct(context, () => widget.backend.blePair(d.address), done: '${d.name.isEmpty ? d.address : d.name} paired');
    if (mounted) setState(() => _pairing.remove(d.address));
    await reload();
  }

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    return PageData<(BtAdapter, List<BleDevice>)>(
      backend: widget.backend,
      load: _load,
      builder: (context, data, reload) {
        final (adapter, devices) = data;
        final paired = devices.where((d) => d.paired).toList();
        final nearby = {
          for (final d in devices.where((d) => !d.paired)) d.address: d,
          ..._nearby,
        }..removeWhere((k, _) => paired.any((p) => p.address == k));
        final sorted = nearby.values.toList()..sort((a, b) => b.rssi.compareTo(a.rssi));
        return ListView(padding: EdgeInsets.zero, children: [
          PageTitle('Bluetooth', trailing: [
            EscaSwitch(
              value: adapter.powered,
              onChanged: adapter.present
                  ? (on) => unawaited(escaAct(context, () => widget.backend.setPowered(on)).then((_) => reload()))
                  : null,
            ),
          ]),
          EscaCard(
            child: Row(children: [
              EscaPill(adapter.present ? 'USB dongle' : 'No adapter', tone: adapter.present ? PillTone.info : PillTone.warn),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  adapter.present
                      ? 'This board has no built-in Bluetooth. Adapter found: ${adapter.name.isEmpty ? 'hci0' : adapter.name}'
                          '${adapter.address.isEmpty ? '' : ' · ${adapter.address}'}.'
                      : 'This board has no built-in Bluetooth. Plug a USB Bluetooth dongle in to pair BLE sensors.',
                  style: TextStyle(fontSize: 14, color: t.text2),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 16),
          const EscaLabel('Paired'),
          const SizedBox(height: 8),
          EscaCard(
            child: paired.isEmpty
                ? const Padding(padding: EdgeInsets.all(4), child: EscaNote('No sensor paired yet', size: 14))
                : Column(children: [
                    for (var i = 0; i < paired.length; i++)
                      EscaRow(
                        label: paired[i].name.isEmpty ? paired[i].address : paired[i].name,
                        sub: 'BLE · ${paired[i].address}',
                        last: i == paired.length - 1,
                        trailing: EscaButton('Forget', ghost: true, compact: true,
                            onPressed: () => unawaited(escaAct(context, () => widget.backend.bleForget(paired[i].address)).then((_) => reload()))),
                      ),
                  ]),
          ),
          const SizedBox(height: 16),
          Row(children: [
            const EscaLabel('Nearby'),
            const SizedBox(width: 12),
            if (_scanning) ...[const EscaSpinner(size: 14, stroke: 2), const SizedBox(width: 8), const EscaNote('Scanning…')],
            if (!_scanning && adapter.present) EscaButton('Scan', ghost: true, compact: true, onPressed: _startScan),
          ]),
          const SizedBox(height: 8),
          EscaCard(
            child: Column(children: [
              for (final d in sorted)
                EscaRow(
                  label: d.name.isEmpty ? 'Unnamed BLE device' : d.name,
                  sub: '${d.rssi} dBm · ${d.address}',
                  trailing: _pairing.contains(d.address)
                      ? const Row(mainAxisSize: MainAxisSize.min, children: [EscaSpinner(size: 16, stroke: 2), SizedBox(width: 8), Text('Pairing…')])
                      : EscaButton('Pair', compact: true, onPressed: () => unawaited(_pair(d, reload))),
                ),
              EscaRow(
                label: 'Phone · ESCA Setup',
                sub: 'Lets the ESCA phone app set this board up for 5 minutes',
                last: true,
                trailing: EscaButton('Allow', ghost: true, compact: true,
                    onPressed: adapter.present
                        ? () => unawaited(escaAct(context, () => widget.backend.openPhoneSetup(300), done: 'Phone setup open for 5 minutes'))
                        : null),
              ),
            ]),
          ),
        ]);
      },
    );
  }
}
