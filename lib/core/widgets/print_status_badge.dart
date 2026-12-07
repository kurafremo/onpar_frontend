import 'dart:async';

import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../services/hardware_feedback.dart';
import '../services/printer_service.dart';
import '../theme/erp_theme.dart';

/// Her termal baskıdan sonra sağ üstte beliren durum rozeti + ses.
///
/// Hangi motorun (Ethernet / USB Spooler / Paylaşım / PDF-GDI) ve hangi hedefin
/// (IP:port veya Windows yazıcı adı) kullanıldığını 4 sn gösterir.
class PrintStatusBadge extends StatefulWidget {
  const PrintStatusBadge({super.key});

  @override
  State<PrintStatusBadge> createState() => _PrintStatusBadgeState();
}

class _PrintStatusBadgeState extends State<PrintStatusBadge> {
  ThermalPrintReport? _report;
  bool _visible = false;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    PrinterService.printReportNotifier.addListener(_onReport);
  }

  @override
  void dispose() {
    PrinterService.printReportNotifier.removeListener(_onReport);
    _hideTimer?.cancel();
    super.dispose();
  }

  void _onReport() {
    final r = PrinterService.printReportNotifier.value;
    if (r == null || !mounted) return;
    r.success ? HardwareFeedback.success() : HardwareFeedback.error();
    _hideTimer?.cancel();
    setState(() {
      _report = r;
      _visible = true;
    });
    _hideTimer = Timer(Duration(seconds: r.success ? 4 : 7), () {
      if (mounted) setState(() => _visible = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = _report;
    if (r == null) return const SizedBox.shrink();
    final color = r.success ? AppColors.successGreen : AppColors.dangerRed;
    final title = r.success ? 'Etiket basıldı' : 'Etiket basılamadı';
    final detail = r.success
        ? '${r.transportUsed} → ${r.target}'
        : (r.attemptLogs.isNotEmpty ? r.attemptLogs.last : 'Yazıcıya ulaşılamadı');

    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: _visible ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        child: Material(
          color: Colors.transparent,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 420),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.corporateNavy.withValues(alpha: 0.96),
              borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
              border: Border.all(color: color.withValues(alpha: 0.7), width: 1.2),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  r.success ? Icons.print_rounded : Icons.print_disabled_rounded,
                  size: 18,
                  color: color,
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        detail,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFFCBD5E1),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
