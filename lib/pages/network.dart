// S1 · Network: the four Ethernet ports with their state and use, the
// address editor, and the LTE modem when one is fitted.

import 'dart:async';

import 'package:flutter/material.dart';

import '../backend.dart';
import '../kit/kit.dart';
import 'common.dart';

class NetworkPage extends StatefulWidget {
  const NetworkPage({super.key, required this.backend});

  final SettingsBackend backend;

  @override
  State<NetworkPage> createState() => _NetworkPageState();
}

class _NetworkPageState extends State<NetworkPage> {
  String? _editing;

  Future<(List<LanPort>, Map<String, Object?>?)> _load() async => (await widget.backend.lanPorts(), await widget.backend.modem());

  @override
  Widget build(BuildContext context) {
    return PageData<(List<LanPort>, Map<String, Object?>?)>(
      backend: widget.backend,
      load: _load,
      builder: (context, data, reload) {
        final (ports, modem) = data;
        final editing = ports.where((p) => p.iface == _editing).firstOrNull;
        return ListView(padding: EdgeInsets.zero, children: [
          const PageTitle('Network'),
          Grid(children: [
            for (var i = 0; i < ports.length; i++)
              _PortCard(
                index: i,
                port: ports[i],
                selected: ports[i].iface == _editing,
                onEdit: () => setState(() => _editing = ports[i].iface),
                onConfirm: () => unawaited(escaAct(context, () => widget.backend.confirmLink(ports[i].iface), done: 'Kept')),
              ),
          ]),
          if (editing != null) ...[
            const SizedBox(height: 16),
            _EditCard(
              key: ValueKey(editing.iface),
              port: editing,
              name: 'LAN ${ports.indexOf(editing)}',
              onCancel: () => setState(() => _editing = null),
              onSave: (config) async {
                final ok = await escaAct(context, () => widget.backend.setLinkConfig(editing.iface, config),
                    done: 'Saved · confirm within 60 s or it is undone');
                if (ok && mounted) setState(() => _editing = null);
                await reload();
              },
            ),
          ],
          const SizedBox(height: 16),
          EscaCard(
            child: EscaRow(
              label: '4G LTE',
              last: true,
              trailing: modem == null || modem['present'] != true
                  ? const EscaPill('Not fitted on this model', tone: PillTone.info)
                  : EscaPill('${modem['state'] ?? 'present'}${modem['operator'] == null ? '' : ' · ${modem['operator']}'}',
                      tone: modem['state'] == 'connected' ? PillTone.ok : PillTone.info),
            ),
          ),
        ]);
      },
    );
  }
}

class _PortCard extends StatelessWidget {
  const _PortCard({required this.index, required this.port, required this.selected, required this.onEdit, required this.onConfirm});

  final int index;
  final LanPort port;
  final bool selected;
  final VoidCallback onEdit;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    final state = !port.present
        ? const EscaPill('Absent', tone: PillTone.info)
        : port.carrier
            ? EscaPill(port.speed)
            : const _MutedPill('No cable');
    return Material(
      color: t.card,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14), side: BorderSide(color: selected ? t.primary : t.line, width: selected ? 2 : 1)),
      child: InkWell(
        onTap: onEdit,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            EscaRow(
                label: 'LAN $index · ${port.iface}',
                trailing: state,
                dense: true),
            InfoRow('Address', port.addressText),
            if (port.carrier && port.gateway.isNotEmpty && port.role == 'uplink')
              InfoRow('Gateway', port.gateway, last: !port.unconfirmed)
            else
              InfoRow('Use', port.use, last: !port.unconfirmed),
            if (port.unconfirmed)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(children: [
                  const Expanded(child: EscaPill('New address not confirmed', tone: PillTone.warn)),
                  EscaButton('Keep', compact: true, onPressed: onConfirm),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}

class _MutedPill extends StatelessWidget {
  const _MutedPill(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => EscaTag(text);
}

class _EditCard extends StatefulWidget {
  const _EditCard({super.key, required this.port, required this.name, required this.onCancel, required this.onSave});

  final LanPort port;
  final String name;
  final VoidCallback onCancel;
  final Future<void> Function(Map<String, Object?> config) onSave;

  @override
  State<_EditCard> createState() => _EditCardState();
}

/// "24" from "255.255.255.0"; null when it is not a mask.
int? prefixOf(String mask) {
  final parts = mask.split('.');
  if (parts.length != 4) return int.tryParse(mask);
  var bits = 0;
  var ended = false;
  for (final p in parts) {
    final v = int.tryParse(p);
    if (v == null || v < 0 || v > 255) return null;
    for (var i = 7; i >= 0; i--) {
      final on = (v >> i) & 1 == 1;
      if (on && ended) return null;
      if (on) {
        bits++;
      } else {
        ended = true;
      }
    }
  }
  return bits;
}

String maskOf(int prefix) {
  final m = prefix == 0 ? 0 : (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;
  return [24, 16, 8, 0].map((s) => (m >> s) & 0xFF).join('.');
}

class _EditCardState extends State<_EditCard> {
  late bool _static = widget.port.isStatic;
  late final _addr = TextEditingController(text: widget.port.staticAddress.split('/').first);
  late final _mask = TextEditingController(
      text: widget.port.staticAddress.contains('/') ? maskOf(int.tryParse(widget.port.staticAddress.split('/').last) ?? 24) : '255.255.255.0');
  late final _gw = TextEditingController(text: widget.port.staticGateway);
  late String _role = widget.port.role;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _addr.dispose();
    _mask.dispose();
    _gw.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final config = <String, Object?>{'method': _static ? 'static' : 'dhcp', 'role': _role};
    if (_static) {
      final prefix = prefixOf(_mask.text.trim());
      final ok = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(_addr.text.trim());
      if (!ok || prefix == null) {
        setState(() => _error = 'Enter an IPv4 address and a netmask such as 255.255.255.0');
        return;
      }
      config['address'] = '${_addr.text.trim()}/$prefix';
      final gw = _gw.text.trim();
      if (gw.isNotEmpty && gw != 'none') config['gateway'] = gw;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    await widget.onSave(config);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    return EscaCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        EscaCardTitle('Edit ${widget.name}'),
        Row(children: [
          EscaRadio(value: false, group: _static, label: 'Automatic (DHCP)', onChanged: (v) => setState(() => _static = v)),
          const SizedBox(width: 24),
          EscaRadio(value: true, group: _static, label: 'Static', onChanged: (v) => setState(() => _static = v)),
          const SizedBox(width: 32),
          Text('Use', style: TextStyle(fontSize: 13, color: t.muted)),
          const SizedBox(width: 10),
          DropdownButton<String>(
            value: const ['uplink', 'cameras', 'devices', 'local'].contains(_role) ? _role : 'uplink',
            underline: const SizedBox(),
            dropdownColor: t.card,
            items: const [
              DropdownMenuItem(value: 'uplink', child: Text('Internet')),
              DropdownMenuItem(value: 'cameras', child: Text('Camera network')),
              DropdownMenuItem(value: 'devices', child: Text('Device network')),
              DropdownMenuItem(value: 'local', child: Text('Local only')),
            ],
            onChanged: (v) => setState(() => _role = v ?? 'uplink'),
          ),
        ]),
        const SizedBox(height: 10),
        if (_static)
          Row(children: [
            Expanded(child: EscaField(label: 'IP address', controller: _addr)),
            const SizedBox(width: 14),
            Expanded(child: EscaField(label: 'Netmask', controller: _mask)),
            const SizedBox(width: 14),
            Expanded(child: EscaField(label: 'Gateway', controller: _gw, hint: 'none')),
          ]),
        if (_error != null) ...[const SizedBox(height: 8), Text(_error!, style: TextStyle(color: t.crt, fontSize: 13))],
        const SizedBox(height: 14),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          EscaButton('Cancel', ghost: true, onPressed: widget.onCancel),
          const SizedBox(width: 10),
          EscaBusyButton(label: 'Save', busyLabel: 'Saving…', busy: _busy, onPressed: _save),
        ]),
      ]),
    );
  }
}
