// lib/features/spare_parts/views/receipt_detail_page.dart
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/network/dio_error_handler.dart';
import '../../../core/services/erp_pdf_helper.dart';
import '../../../core/theme/erp_theme.dart';
import '../../../core/utils/snackbar_utils.dart';
import '../../../core/widgets/erp_ui.dart';
import '../models/sale_record_model.dart';

class ReceiptDetailPage extends StatefulWidget {
  final String receiptId;
  final List<SaleRecord> records;

  const ReceiptDetailPage({
    super.key,
    required this.receiptId,
    required this.records,
  });

  @override
  State<ReceiptDetailPage> createState() => _ReceiptDetailPageState();
}

class _ReceiptDetailPageState extends State<ReceiptDetailPage> {
  bool _isPrintingPdf = false;

  Future<void> _handlePrintReceiptPdf() async {
    if (widget.records.isEmpty) return;
    final ids = widget.records
        .map((r) => int.tryParse(r.id ?? ''))
        .whereType<int>()
        .toList();
    if (ids.isEmpty) {
      AppSnackBar.showError(
        context,
        'Fiş PDF oluşturmak için geçerli satış ID bulunamadı.',
      );
      return;
    }

    setState(() => _isPrintingPdf = true);
    try {
      await ErpPdfHelper.previewOnParSaleReceiptPdf(
        ids.first,
        basketSaleIds: ids,
        context: context,
      );
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(
          context,
          'Satış fişi PDF oluşturulamadı: ${DioErrorHandler.getErrorMessage(e)}',
        );
      }
    } finally {
      if (mounted) setState(() => _isPrintingPdf = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currencyFormat = NumberFormat.currency(locale: 'tr_TR', symbol: '₺');
    final records = widget.records;
    final receiptId = widget.receiptId;

    final firstRecord = records.first;
    final isVirman = firstRecord.isTorosVirman;
    final totalAmount = records.fold(0.0, (sum, item) => sum + item.totalPrice);
    final dateString = firstRecord.createdAt != null
        ? DateFormat('dd.MM.yyyy HH:mm').format(firstRecord.createdAt!.toLocal())
        : '-';

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        title: Text(
          isVirman ? 'Toros Virman Satış Detayı' : 'Satış Fişi Detayı',
        ),
        actions: [
          IconButton(
            tooltip: 'ONPAR Satış Fişi PDF Yazdır',
            onPressed: _isPrintingPdf ? null : _handlePrintReceiptPdf,
            icon: _isPrintingPdf
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(
                    Icons.picture_as_pdf_outlined,
                    color: AppColors.energeticOrange,
                  ),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop = constraints.maxWidth >= 760;

          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 960),
              child: Column(
                children: [
                  // ── ÜST FİŞ BİLGİ KARTI ──
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.surface(context),
                      borderRadius: BorderRadius.circular(ErpTheme.cardRadius),
                      border: Border.all(
                        color: isVirman
                            ? AppColors.energeticOrange.withValues(alpha: 0.45)
                            : AppColors.border(context),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                ErpCodePill(
                                  text: isVirman
                                      ? 'İŞ EMRİ: ${firstRecord.workOrderNumber ?? receiptId}'
                                      : 'FİŞ NO: ${receiptId.replaceAll('FIS-', '')}',
                                  icon: isVirman
                                      ? Icons.car_repair_rounded
                                      : Icons.receipt_long_outlined,
                                ),
                                if (isVirman)
                                  const ErpStatusBadge(
                                    label: 'Toros Virman',
                                    color: AppColors.energeticOrange,
                                    icon: Icons.swap_horiz_rounded,
                                  )
                                else
                                  ErpStatusBadge(
                                    label: firstRecord.paymentMethodLabel,
                                    color: AppColors.accentBlue,
                                  ),
                              ],
                            ),
                            Text(
                              dateString,
                              style: ErpTheme.tabular(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary(context),
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 20),
                        Wrap(
                          spacing: 16,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (firstRecord.buyerName?.isNotEmpty == true)
                              Text(
                                isVirman
                                    ? 'Servis Müşterisi: ${firstRecord.buyerName}'
                                    : 'Müşteri: ${firstRecord.buyerName}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                  color: AppColors.textPrimary(context),
                                ),
                              ),
                            if (firstRecord.companyName?.isNotEmpty == true)
                              Text(
                                'Şirket: ${firstRecord.companyName}',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondary(context),
                                ),
                              ),
                            if (firstRecord.vehiclePlate?.isNotEmpty == true)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ErpPlateBadge(
                                    plate: firstRecord.vehiclePlate!,
                                    compact: true,
                                  ),
                                  if (firstRecord.vehicleBrandModel
                                          ?.isNotEmpty ==
                                      true) ...[
                                    const SizedBox(width: 8),
                                    Text(
                                      firstRecord.vehicleBrandModel!,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: AppColors.textSecondary(context),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                          ],
                        ),
                        if (isVirman) ...[
                          const SizedBox(height: 10),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppColors.energeticOrange
                                  .withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: AppColors.energeticOrange
                                    .withValues(alpha: 0.30),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.verified_outlined,
                                  size: 16,
                                  color: AppColors.energeticOrange,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Toros Tamirhane iş emrinde kullanılan OnPar yedek parçalarının iç satış/mahsup kaydıdır. Parça stokları iş emri kabulünde düşülmüş olup mükerrer stok düşümü yapılmamıştır.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textPrimary(context),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ] else if (firstRecord.notes?.isNotEmpty == true) ...[
                          const SizedBox(height: 10),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppColors.warningAmber
                                  .withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: AppColors.warningAmber
                                    .withValues(alpha: 0.3),
                              ),
                            ),
                            child: Text(
                              'Not: ${firstRecord.notes}',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textPrimary(context),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'GENEL TOPLAM',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.5,
                                color: AppColors.textTertiary(context),
                              ),
                            ),
                            Text(
                              currencyFormat.format(totalAmount),
                              style: ErpTheme.tabular(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                color: AppColors.successGreen,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Satılan Kalemler',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14.5,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                        ErpCodePill(text: '${records.length} KALEM'),
                      ],
                    ),
                  ),

                  Expanded(
                    child: isDesktop
                        ? Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                            child: ErpDataTable<SaleRecord>(
                              columns: const [
                                ErpTableColumn(label: 'Parça Adı', flex: 4),
                                ErpTableColumn(
                                  label: 'Adet',
                                  fixedWidth: 90,
                                  alignment: Alignment.centerRight,
                                ),
                                ErpTableColumn(
                                  label: 'Birim Fiyat',
                                  fixedWidth: 140,
                                  alignment: Alignment.centerRight,
                                ),
                                ErpTableColumn(
                                  label: 'Toplam (₺)',
                                  fixedWidth: 150,
                                  alignment: Alignment.centerRight,
                                ),
                              ],
                              items: records,
                              rowBuilder: (context, item, _) => [
                                Text(
                                  item.partName ?? 'Bilinmeyen Ürün',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                    color: AppColors.textPrimary(context),
                                  ),
                                ),
                                Text(
                                  '${item.quantity}',
                                  style: ErpTheme.tabular(
                                    fontSize: 13,
                                    color: AppColors.textPrimary(context),
                                  ),
                                ),
                                Text(
                                  currencyFormat.format(item.unitPrice),
                                  style: ErpTheme.tabular(
                                    fontSize: 13,
                                    color: AppColors.textSecondary(context),
                                  ),
                                ),
                                Text(
                                  currencyFormat.format(item.totalPrice),
                                  style: ErpTheme.tabular(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary(context),
                                  ),
                                ),
                              ],
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                            itemCount: records.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final item = records[index];
                              return Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: AppColors.surface(context),
                                  borderRadius: BorderRadius.circular(
                                    ErpTheme.cardRadius,
                                  ),
                                  border: Border.all(
                                    color: AppColors.border(context),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 32,
                                      height: 32,
                                      decoration: BoxDecoration(
                                        color: AppColors.successGreen
                                            .withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Icon(
                                        Icons.check_rounded,
                                        size: 18,
                                        color: AppColors.successGreen,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item.partName ?? 'Bilinmeyen Ürün',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 13.5,
                                              color: AppColors.textPrimary(
                                                context,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${item.quantity} Adet × ${currencyFormat.format(item.unitPrice)}',
                                            style: ErpTheme.tabular(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w500,
                                              color: AppColors.textSecondary(
                                                context,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      currencyFormat.format(item.totalPrice),
                                      style: ErpTheme.tabular(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14.5,
                                        color: AppColors.textPrimary(context),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
