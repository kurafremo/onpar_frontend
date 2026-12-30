// lib/core/widgets/erp_ui.dart
import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../theme/erp_theme.dart';

/// İnce Kenarlıklı ve Durum Noktalı Kurumsal Durum Rozeti (Semantic Status Badge)
class ErpStatusBadge extends StatelessWidget {
  final String label;
  final Color color;
  final bool showDot;
  final IconData? icon;

  const ErpStatusBadge({
    super.key,
    required this.label,
    required this.color,
    this.showDot = true,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: color.withValues(alpha: isDark ? 0.36 : 0.26),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ] else if (showDot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: color,
                letterSpacing: 0.15,
                fontFeatures: ErpTheme.tabularFigures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Otomotiv Endüstriyel Plaka Rozeti (Tabular Figures Zorunlu)
class ErpPlateBadge extends StatelessWidget {
  final String plate;
  final bool compact;

  const ErpPlateBadge({
    super.key,
    required this.plate,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final cleanPlate = plate.trim().isEmpty ? 'PLAKASIZ' : plate.trim().toUpperCase();

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: isDark ? const Color(0xFF475569) : AppColors.corporateNavy,
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 4 : 5,
              vertical: compact ? 3 : 4,
            ),
            decoration: const BoxDecoration(
              color: Color(0xFF1D4ED8),
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(5),
                bottomLeft: Radius.circular(5),
              ),
            ),
            child: Text(
              'TR',
              style: TextStyle(
                color: Colors.white,
                fontSize: compact ? 8.5 : 9.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.3,
              ),
            ),
          ),
          Flexible(
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 6 : 8,
                vertical: compact ? 3 : 4,
              ),
              child: Text(
                cleanPlate,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isDark ? Colors.white : AppColors.corporateNavy,
                  fontSize: compact ? 11.5 : 12.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                  fontFeatures: ErpTheme.tabularFigures,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// OEM / Barkod / Stok / Tutar İçin Tabular Hizalı Kod Rozeti
class ErpCodePill extends StatelessWidget {
  final String text;
  final IconData? icon;

  const ErpCodePill({
    super.key,
    required this.text,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle(context),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: AppColors.border(context), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: AppColors.textTertiary(context)),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontFamily: 'Consolas',
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary(context),
                fontFeatures: ErpTheme.tabularFigures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Yüksek Bilgi Yoğunluklu Masaüstü ERP Veri Tablosu Sütun Tanımı
class ErpTableColumn {
  final String label;
  final int flex;
  final double? fixedWidth;
  final Alignment alignment;

  const ErpTableColumn({
    required this.label,
    this.flex = 1,
    this.fixedWidth,
    this.alignment = Alignment.centerLeft,
  });
}

/// Yüksek Bilgi Yoğunluklu (High-Density) Profesyonel Masaüstü ERP Tablosu
/// - Sabit (Sticky) sütun başlıkları
/// - Satır üzerine gelince (hover) yumuşak vurgulama
/// - Sağa hizalı tabular rakam desteği ve 1px keskin kenarlıklar
class ErpDataTable<T> extends StatelessWidget {
  final List<ErpTableColumn> columns;
  final List<T> items;
  final List<Widget> Function(BuildContext context, T item, int index) rowBuilder;
  final void Function(T item)? onRowTap;

  /// Verilirse yalnız bu koşulu sağlayan satırlar tıklanabilir.
  final bool Function(T item)? isRowTappable;
  final ScrollController? scrollController;
  final Widget? footer;
  final bool hasMoreLoading;

  const ErpDataTable({
    super.key,
    required this.columns,
    required this.items,
    required this.rowBuilder,
    this.onRowTap,
    this.isRowTappable,
    this.scrollController,
    this.footer,
    this.hasMoreLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    final borderColor = AppColors.border(context);
    final surfaceColor = AppColors.surface(context);
    final headerBg = AppColors.surfaceSubtle(context);

    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
        border: Border.all(color: borderColor, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          // ── SABİT (STICKY) SÜTUN BAŞLIKLARI ───────────────────────────────
          Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: headerBg,
              border: Border(
                bottom: BorderSide(color: borderColor, width: 1),
              ),
            ),
            child: Row(
              children: columns.map((col) {
                final cell = Align(
                  alignment: col.alignment,
                  child: Text(
                    col.label.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.55,
                      color: AppColors.textTertiary(context),
                    ),
                  ),
                );
                if (col.fixedWidth != null) {
                  return SizedBox(width: col.fixedWidth, child: cell);
                }
                return Expanded(flex: col.flex, child: cell);
              }).toList(),
            ),
          ),

          // ── KAYDIRILABİLİR KOMPAKT ERP SATIRLARI ──────────────────────────
          Expanded(
            child: ListView.separated(
              controller: scrollController,
              padding: EdgeInsets.zero,
              itemCount: items.length + (hasMoreLoading ? 1 : 0),
              separatorBuilder: (_, _) => Divider(
                height: 1,
                thickness: 1,
                color: borderColor,
              ),
              itemBuilder: (context, index) {
                if (index == items.length) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  );
                }

                final item = items[index];
                final cells = rowBuilder(context, item, index);

                return _ErpHoverTableRow(
                  onTap: onRowTap != null && (isRowTappable?.call(item) ?? true) ? () => onRowTap!(item) : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    child: Row(
                      children: List.generate(columns.length, (colIdx) {
                        final col = columns[colIdx];
                        final widget = colIdx < cells.length
                            ? cells[colIdx]
                            : const SizedBox.shrink();
                        final aligned = Align(
                          alignment: col.alignment,
                          child: widget,
                        );
                        if (col.fixedWidth != null) {
                          return SizedBox(width: col.fixedWidth, child: aligned);
                        }
                        return Expanded(flex: col.flex, child: aligned);
                      }),
                    ),
                  ),
                );
              },
            ),
          ),

          // ── ALT ÖZET BANDI (OPSİYONEL) ────────────────────────────────────
          if (footer != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: headerBg,
                border: Border(top: BorderSide(color: borderColor, width: 1)),
              ),
              child: footer!,
            ),
        ],
      ),
    );
  }
}

class _ErpHoverTableRow extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;

  const _ErpHoverTableRow({
    required this.child,
    this.onTap,
  });

  @override
  State<_ErpHoverTableRow> createState() => _ErpHoverTableRowState();
}

class _ErpHoverTableRowState extends State<_ErpHoverTableRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final hoverBg = AppColors.rowHover(context);
    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          color: _hovered ? hoverBg : Colors.transparent,
          child: widget.child,
        ),
      ),
    );
  }
}
