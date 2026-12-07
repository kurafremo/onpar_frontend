import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/erp_theme.dart';
import '../../../../core/utils/plate_utils.dart';
import '../../../toros/models/cross_shop_models.dart';
import '../../../toros/providers/toros_provider.dart';
import '../../providers/spare_part_provider.dart';

/// POS ana ödeme panelindeki büyük plaka alanı.
///
/// - Yazarken otomatik büyük harf ve `34 ABC 123` biçimi ([PlateTextInputFormatter]).
/// - Geçmiş OnPar satışları + Toros araçlarından otomatik tamamlama (`/api/sales/plate-suggestions`).
/// - Plakada Toros'ta açık iş emri varsa rozet ve "Toros İş Emrine de İşle (İç Transfer)" seçeneği.
class PosPlatePanel extends ConsumerStatefulWidget {
  final TextEditingController controller;

  /// İç transfer anahtarı (yalnız açık iş emri bulunduğunda gösterilir).
  final bool internalTransfer;
  final ValueChanged<bool> onInternalTransferChanged;

  /// Plakanın Toros durumu değiştiğinde (null = açık iş emri yok / plaka boş).
  final ValueChanged<ActiveByPlateResult?> onActiveOrderChanged;

  /// Düzenleme modunda iç transfer sunulmaz.
  final bool allowInternalTransfer;

  const PosPlatePanel({
    super.key,
    required this.controller,
    required this.internalTransfer,
    required this.onInternalTransferChanged,
    required this.onActiveOrderChanged,
    this.allowInternalTransfer = true,
  });

  @override
  ConsumerState<PosPlatePanel> createState() => _PosPlatePanelState();
}

class _PosPlatePanelState extends ConsumerState<PosPlatePanel> {
  final FocusNode _focusNode = FocusNode();
  Timer? _activeDebounce;
  int _suggestSeq = 0;
  String _lastCheckedPlate = '';
  bool _checking = false;
  ActiveByPlateResult? _active;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onPlateChanged);
    if (widget.controller.text.isNotEmpty) _onPlateChanged();
  }

  @override
  void didUpdateWidget(covariant PosPlatePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onPlateChanged);
      widget.controller.addListener(_onPlateChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onPlateChanged);
    _activeDebounce?.cancel();
    _focusNode.dispose();
    super.dispose();
  }

  void _onPlateChanged() {
    final norm = PlateUtils.normalize(widget.controller.text);
    if (norm == _lastCheckedPlate) return;
    _activeDebounce?.cancel();
    if (norm.length < 5) {
      _lastCheckedPlate = norm;
      _setActive(null);
      return;
    }
    _activeDebounce = Timer(const Duration(milliseconds: 450), () {
      _checkActiveOrder(norm);
    });
  }

  Future<void> _checkActiveOrder(String norm) async {
    _lastCheckedPlate = norm;
    if (!mounted) return;
    setState(() => _checking = true);
    try {
      final res = await ref
          .read(torosRepositoryProvider)
          .getActiveByPlate(norm);
      if (!mounted || _lastCheckedPlate != norm) return;
      _setActive(res != null && res.hasActiveWorkOrder ? res : null);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  void _setActive(ActiveByPlateResult? value) {
    if (!mounted) return;
    final changed = _active?.primaryOrder?.id != value?.primaryOrder?.id;
    setState(() => _active = value);
    if (changed) {
      widget.onActiveOrderChanged(value);
      if (value == null && widget.internalTransfer) {
        widget.onInternalTransferChanged(false);
      }
    }
  }

  /// Son başarılı öneri listesi. Yazarken her tuşta öneri katmanının (Overlay) kapanıp
  /// yeniden açılması Windows erişilebilirlik ağacında (`ui::AXTree` error 1073) düğüm
  /// yarışına yol açıyordu; geçersizleşen istekte boş liste yerine bu liste döner.
  Iterable<PlateSuggestion> _lastSuggestions = const [];
  String _lastSuggestQuery = '';

  Future<Iterable<PlateSuggestion>> _fetchSuggestions(String text) async {
    final q = PlateUtils.normalize(text);
    if (q.length < 2) {
      _lastSuggestions = const [];
      _lastSuggestQuery = q;
      return const [];
    }
    if (q == _lastSuggestQuery) return _lastSuggestions;
    final seq = ++_suggestSeq;
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (seq != _suggestSeq || !mounted) return _lastSuggestions;
    try {
      final res = await ref
          .read(sparePartRepositoryProvider)
          .getPlateSuggestions(q);
      if (seq != _suggestSeq) return _lastSuggestions;
      _lastSuggestions = res.toList(growable: false);
      _lastSuggestQuery = q;
      return _lastSuggestions;
    } catch (_) {
      return _lastSuggestions;
    }
  }

  /// Sabit boyutlu sonek alanı: spinner / temizle butonu / boşluk arasında geçişte
  /// InputDecorator'ün semantics yapısı değişmez (null <-> widget geçişi yok).
  Widget _buildSuffix(TextEditingController controller) {
    Widget child;
    if (_checking) {
      child = const ExcludeSemantics(
        child: Padding(
          padding: EdgeInsets.all(12),
          child: SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    } else if (controller.text.isEmpty) {
      child = const SizedBox.shrink();
    } else {
      child = Semantics(
        button: true,
        label: 'Plakayı temizle',
        child: IconButton(
          icon: const Icon(Icons.clear_rounded, size: 18),
          onPressed: controller.clear,
        ),
      );
    }
    return SizedBox(width: 44, height: 44, child: Center(child: child));
  }

  @override
  Widget build(BuildContext context) {
    final order = _active?.primaryOrder;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RawAutocomplete<PlateSuggestion>(
          textEditingController: widget.controller,
          focusNode: _focusNode,
          displayStringForOption: (s) => s.displayPlate,
          // Panel ekranın altında: öneriler yukarı açılır
          optionsViewOpenDirection: OptionsViewOpenDirection.up,
          optionsBuilder: (value) => _fetchSuggestions(value.text),
          onSelected: (s) {
            widget.controller.text = PlateUtils.display(s.plate);
            _focusNode.unfocus();
          },
          fieldViewBuilder: (ctx, controller, focusNode, onSubmit) {
            return TextField(
              controller: controller,
              focusNode: focusNode,
              inputFormatters: const [PlateTextInputFormatter()],
              textCapitalization: TextCapitalization.characters,
              onSubmitted: (_) => onSubmit(),
              style: ErpTheme.tabular(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                fontFamily: 'Consolas',
                color: AppColors.textPrimary(context),
              ).copyWith(letterSpacing: 2),
              decoration: InputDecoration(
                isDense: true,
                labelText: 'ARAÇ PLAKASI (opsiyonel)',
                hintText: '34 ABC 123',
                prefixIcon: const Icon(Icons.directions_car_filled_rounded),
                suffixIcon: _buildSuffix(controller),
              ),
            );
          },
          optionsViewBuilder: (ctx, onSelected, options) {
            return Align(
              alignment: Alignment.bottomLeft,
              child: Material(
                elevation: 6,
                borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxHeight: 260,
                    maxWidth: 440,
                  ),
                  child: ListView(
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    children: [
                      for (final s in options)
                        ListTile(
                          dense: true,
                          leading: Icon(
                            s.isTorosVehicle
                                ? Icons.car_repair_rounded
                                : Icons.receipt_long_rounded,
                            size: 18,
                            color: s.hasActiveWorkOrder
                                ? AppColors.energeticOrange
                                : AppColors.textSecondary(ctx),
                          ),
                          title: Text(
                            s.displayPlate,
                            style: ErpTheme.tabular(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              fontFamily: 'Consolas',
                              color: AppColors.textPrimary(ctx),
                            ),
                          ),
                          subtitle: Text(
                            [
                              if (s.vehicleInfo?.isNotEmpty ?? false)
                                s.vehicleInfo!,
                              if (s.customerName?.isNotEmpty ?? false)
                                s.customerName!,
                              if (s.saleCount > 0)
                                '${s.saleCount} OnPar satışı',
                            ].join(' • '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: s.hasActiveWorkOrder
                              ? const Icon(
                                  Icons.build_circle_rounded,
                                  color: AppColors.energeticOrange,
                                  size: 18,
                                )
                              : null,
                          onTap: () => onSelected(s),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        if (order != null) ...[
          const SizedBox(height: 8),
          // Banner tek bir semantics düğümü (metin + anahtar) olarak eklenir/kalkar;
          // alt düğümlerin ayrı ayrı yeniden ebeveynlenmesi AXTree hatası üretiyordu.
          MergeSemantics(
            key: ValueKey('toros-active-order-${order.id}'),
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
              decoration: BoxDecoration(
                color: AppColors.energeticOrange.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                border: Border.all(
                  color: AppColors.energeticOrange.withValues(alpha: 0.55),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.build_circle_rounded,
                    color: AppColors.energeticOrange,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Toros\'ta açık iş emri: #${order.orderNumber}'
                      '${order.vehicleInfo?.isNotEmpty == true ? ' • ${order.vehicleInfo}' : ''}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                  ),
                  if (widget.allowInternalTransfer)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Toros İş Emrine de İşle\n(İç Transfer)',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                        Switch(
                          value: widget.internalTransfer,
                          activeThumbColor: AppColors.energeticOrange,
                          onChanged: widget.onInternalTransferChanged,
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
