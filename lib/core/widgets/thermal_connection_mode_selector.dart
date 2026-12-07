import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/printer_service.dart';

/// Termal yazıcı bağlantı modu seçici (Ayarlar + Etiket Bas ekranı ortak).
/// Seçim `pref_thermal_connection_mode` olarak kalıcı kaydedilir.
class ThermalConnectionModeSelector extends ConsumerWidget {
  final bool compact;

  const ThermalConnectionModeSelector({super.key, this.compact = false});

  static IconData iconFor(ThermalConnectionMode m) => switch (m) {
        ThermalConnectionMode.auto => Icons.auto_mode_rounded,
        ThermalConnectionMode.usbOnly => Icons.usb_rounded,
        ThermalConnectionMode.ethernetOnly => Icons.lan_rounded,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(dualPrinterSettingsProvider).connectionMode;
    return SegmentedButton<ThermalConnectionMode>(
      showSelectedIcon: false,
      style: compact
          ? const ButtonStyle(visualDensity: VisualDensity.compact)
          : null,
      segments: [
        for (final m in ThermalConnectionMode.values)
          ButtonSegment<ThermalConnectionMode>(
            value: m,
            icon: Icon(iconFor(m), size: 16),
            label: Text(compact ? m.shortLabel : m.label),
            tooltip: m.label,
          ),
      ],
      selected: {mode},
      onSelectionChanged: (sel) => ref
          .read(dualPrinterSettingsProvider.notifier)
          .setConnectionMode(sel.first),
    );
  }
}
