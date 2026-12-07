// lib/features/spare_parts/views/audit_logs_page.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/widgets/erp_ui.dart';
import '../../../core/widgets/state_feedback_widget.dart';

final auditLogsProvider = FutureProvider.autoDispose<List<dynamic>>((ref) async {
  final response = await dioClient.get('/api/audit-logs');
  return response.data as List<dynamic>;
});

class AuditLogsPage extends ConsumerWidget {
  const AuditLogsPage({super.key});

  (Color, IconData) _resolveActionMeta(String action) {
    switch (action.toUpperCase()) {
      case 'DELETE':
        return (AppColors.dangerRed, Icons.delete_outline_rounded);
      case 'SALE':
        return (AppColors.successGreen, Icons.payments_outlined);
      case 'CREATE':
        return (AppColors.accentBlue, Icons.add_circle_outline_rounded);
      case 'UPDATE':
        return (AppColors.energeticOrange, Icons.edit_outlined);
      default:
        return (AppColors.textMuted, Icons.info_outline_rounded);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final logsAsync = ref.watch(auditLogsProvider);

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: const Text('Personel İşlem Kayıtları'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Yenile',
            onPressed: () => ref.invalidate(auditLogsProvider),
          ),
        ],
      ),
      body: logsAsync.when(
        data: (logs) {
          if (logs.isEmpty) {
            return StateFeedbackWidget.empty(
              icon: Icons.history_toggle_off_rounded,
              title: 'İşlem Kaydı Yok',
              message: 'Henüz hiçbir personel işlem kaydı bulunmuyor.',
            );
          }

          return LayoutBuilder(
            builder: (context, constraints) {
              final isDesktop = constraints.maxWidth >= 860;

              if (isDesktop) {
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: ErpDataTable<dynamic>(
                    columns: const [
                      ErpTableColumn(label: 'Tarih / Saat', fixedWidth: 150),
                      ErpTableColumn(label: 'İşlem Türü', fixedWidth: 135),
                      ErpTableColumn(label: 'Personel', fixedWidth: 160),
                      ErpTableColumn(label: 'İşlem Detayı', flex: 4),
                    ],
                    items: logs,
                    rowBuilder: (context, rawLog, _) {
                      final log = rawLog as Map<String, dynamic>;
                      final rawDate =
                          (log['date'] ?? log['created_at'] ?? '').toString();
                      final parsedDate = DateTime.tryParse(rawDate);
                      final dateStr = parsedDate != null
                          ? DateFormat('dd.MM.yyyy HH:mm')
                              .format(parsedDate.toLocal())
                          : '-';
                      final action = (log['action'] ?? 'INFO').toString();
                      final (actionColor, actionIcon) =
                          _resolveActionMeta(action);

                      return [
                        Text(
                          dateStr,
                          style: ErpTheme.tabular(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                        ErpStatusBadge(
                          label: action,
                          color: actionColor,
                          icon: actionIcon,
                        ),
                        Text(
                          (log['username'] ?? 'Bilinmiyor').toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                        Text(
                          (log['details'] ?? 'Detay yok').toString(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                      ];
                    },
                  ),
                );
              }

              return RefreshIndicator(
                onRefresh: () async => ref.refresh(auditLogsProvider),
                child: ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: logs.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final log = logs[index] as Map<String, dynamic>;
                    final rawDate =
                        (log['date'] ?? log['created_at'] ?? '').toString();
                    final parsedDate = DateTime.tryParse(rawDate);
                    final dateStr = parsedDate != null
                        ? DateFormat('dd.MM.yyyy HH:mm')
                            .format(parsedDate.toLocal())
                        : '-';
                    final action = (log['action'] ?? 'INFO').toString();
                    final (actionColor, actionIcon) =
                        _resolveActionMeta(action);

                    return Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: AppColors.surface(context),
                        borderRadius:
                            BorderRadius.circular(ErpTheme.cardRadius),
                        border: Border.all(color: AppColors.border(context)),
                      ),
                      child: IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(width: 3, color: actionColor),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Row(
                                          children: [
                                            Icon(
                                              actionIcon,
                                              size: 15,
                                              color: actionColor,
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              (log['username'] ?? 'Bilinmiyor')
                                                  .toString(),
                                              style: TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 13.5,
                                                color: AppColors.textPrimary(
                                                  context,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        Text(
                                          dateStr,
                                          style: ErpTheme.tabular(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w500,
                                            color: AppColors.textTertiary(
                                              context,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      (log['details'] ?? 'Detay yok')
                                          .toString(),
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color:
                                            AppColors.textSecondary(context),
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => StateFeedbackWidget.error(
          error: err,
          onRetry: () => ref.invalidate(auditLogsProvider),
        ),
      ),
    );
  }
}
