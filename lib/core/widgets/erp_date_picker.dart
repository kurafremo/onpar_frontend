import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../constants/app_colors.dart';

/// Uygulama genelinde tek tip, Apple (iOS/macOS Takvim) tarzı Türkçe tarih seçici.
///
/// Neden kendi takvimimiz? Uygulamada `MaterialLocalizations` için Türkçe delege yok;
/// Material `showDatePicker` İngilizce ay/gün adları ve "CANCEL / OK" ile açılıyordu.
/// Bu seçici tamamen Türkçe, çevrimdışı, klavye (Esc/Enter) destekli ve koyu/açık temaya uyumludur.
class ErpDatePicker {
  ErpDatePicker._();

  static const List<String> monthNames = [
    'Ocak',
    'Şubat',
    'Mart',
    'Nisan',
    'Mayıs',
    'Haziran',
    'Temmuz',
    'Ağustos',
    'Eylül',
    'Ekim',
    'Kasım',
    'Aralık',
  ];
  static const List<String> weekdayShort = [
    'Pzt',
    'Sal',
    'Çar',
    'Per',
    'Cum',
    'Cmt',
    'Paz',
  ];
  static const List<String> weekdayLong = [
    'Pazartesi',
    'Salı',
    'Çarşamba',
    'Perşembe',
    'Cuma',
    'Cumartesi',
    'Pazar',
  ];

  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// "7 Aralık 2026"
  static String formatLong(DateTime d) =>
      '${d.day} ${monthNames[d.month - 1]} ${d.year}';

  /// "7 Aralık 2026 Pazartesi"
  static String formatLongWithWeekday(DateTime d) =>
      '${formatLong(d)} ${weekdayLong[d.weekday - 1]}';

  /// "Bugün", "Dün", "Yarın" ya da "7 Ara Pzt"
  static String relativeLabel(DateTime d, {DateTime? now}) {
    final today = dateOnly(now ?? DateTime.now());
    final diff = dateOnly(d).difference(today).inDays;
    if (diff == 0) return 'Bugün';
    if (diff == -1) return 'Dün';
    if (diff == 1) return 'Yarın';
    return '${d.day} ${monthNames[d.month - 1].substring(0, 3)} ${weekdayShort[d.weekday - 1]}';
  }

  /// Yalnız tarih seçer. İptal edilirse `null`.
  static Future<DateTime?> pickDate(
    BuildContext context, {
    DateTime? initialDate,
    DateTime? firstDate,
    DateTime? lastDate,
    String title = 'Tarih Seçin',
    List<ErpDatePreset>? presets,
  }) {
    return _show(
      context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
      title: title,
      presets: presets,
      withTime: false,
    );
  }

  /// Tarih + saat (24 saat, 5 dk adım) seçer. İptal edilirse `null`.
  static Future<DateTime?> pickDateTime(
    BuildContext context, {
    DateTime? initialDate,
    DateTime? firstDate,
    DateTime? lastDate,
    String title = 'Tarih ve Saat Seçin',
    List<ErpDatePreset>? presets,
    TimeOfDay defaultTime = const TimeOfDay(hour: 17, minute: 0),
  }) {
    return _show(
      context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
      title: title,
      presets: presets,
      withTime: true,
      defaultTime: defaultTime,
    );
  }

  static Future<DateTime?> _show(
    BuildContext context, {
    DateTime? initialDate,
    DateTime? firstDate,
    DateTime? lastDate,
    required String title,
    List<ErpDatePreset>? presets,
    required bool withTime,
    TimeOfDay defaultTime = const TimeOfDay(hour: 17, minute: 0),
  }) {
    final first = dateOnly(firstDate ?? DateTime(2020));
    final last = dateOnly(lastDate ?? DateTime(2100));
    var initial = initialDate ?? DateTime.now();
    if (dateOnly(initial).isBefore(first)) initial = first;
    if (dateOnly(initial).isAfter(last)) initial = last;
    if (withTime && initialDate == null) {
      initial = DateTime(
        initial.year,
        initial.month,
        initial.day,
        defaultTime.hour,
        defaultTime.minute,
      );
    }
    return showDialog<DateTime>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (_) => _ErpDatePickerDialog(
        initial: initial,
        first: first,
        last: last,
        title: title,
        presets: presets,
        withTime: withTime,
      ),
    );
  }
}

/// Hızlı seçim kısayolu ("Bugün", "Dün", "+1 Hafta" ...).
class ErpDatePreset {
  final String label;
  final DateTime date;
  const ErpDatePreset(this.label, this.date);

  /// Geçmişe dönük raporlar için (Satış Defteri vb.)
  static List<ErpDatePreset> past({DateTime? now}) {
    final t = ErpDatePicker.dateOnly(now ?? DateTime.now());
    return [
      ErpDatePreset('Bugün', t),
      ErpDatePreset('Dün', t.subtract(const Duration(days: 1))),
      ErpDatePreset('1 Hafta Önce', t.subtract(const Duration(days: 7))),
      ErpDatePreset('Ay Başı', DateTime(t.year, t.month, 1)),
    ];
  }

  /// İleri tarihli planlama için (tahmini teslim vb.)
  static List<ErpDatePreset> future({DateTime? now}) {
    final t = ErpDatePicker.dateOnly(now ?? DateTime.now());
    return [
      ErpDatePreset('Bugün', t),
      ErpDatePreset('Yarın', t.add(const Duration(days: 1))),
      ErpDatePreset('2 Gün Sonra', t.add(const Duration(days: 2))),
      ErpDatePreset('1 Hafta Sonra', t.add(const Duration(days: 7))),
    ];
  }
}

class _ErpDatePickerDialog extends StatefulWidget {
  final DateTime initial;
  final DateTime first;
  final DateTime last;
  final String title;
  final List<ErpDatePreset>? presets;
  final bool withTime;

  const _ErpDatePickerDialog({
    required this.initial,
    required this.first,
    required this.last,
    required this.title,
    required this.presets,
    required this.withTime,
  });

  @override
  State<_ErpDatePickerDialog> createState() => _ErpDatePickerDialogState();
}

class _ErpDatePickerDialogState extends State<_ErpDatePickerDialog> {
  late DateTime _selected;
  late DateTime _visibleMonth;

  @override
  void initState() {
    super.initState();
    _selected = widget.initial;
    _visibleMonth = DateTime(widget.initial.year, widget.initial.month);
  }

  bool _isSelectable(DateTime d) {
    final x = ErpDatePicker.dateOnly(d);
    return !x.isBefore(widget.first) && !x.isAfter(widget.last);
  }

  bool get _canGoPrev =>
      DateTime(_visibleMonth.year, _visibleMonth.month).isAfter(
        DateTime(widget.first.year, widget.first.month),
      );

  bool get _canGoNext =>
      DateTime(_visibleMonth.year, _visibleMonth.month).isBefore(
        DateTime(widget.last.year, widget.last.month),
      );

  void _shiftMonth(int delta) {
    setState(() {
      _visibleMonth = DateTime(_visibleMonth.year, _visibleMonth.month + delta);
    });
  }

  void _selectDay(DateTime day) {
    if (!_isSelectable(day)) return;
    setState(() {
      _selected = DateTime(
        day.year,
        day.month,
        day.day,
        _selected.hour,
        _selected.minute,
      );
      _visibleMonth = DateTime(day.year, day.month);
    });
  }

  void _confirm() => Navigator.of(context).pop(
    widget.withTime ? _selected : ErpDatePicker.dateOnly(_selected),
  );

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.energeticOrange;
    final presets = (widget.presets ?? const <ErpDatePreset>[])
        .where((p) => _isSelectable(p.date))
        .toList();

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): _confirm,
        const SingleActivator(LogicalKeyboardKey.numpadEnter): _confirm,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _selectDay(_selected.subtract(const Duration(days: 1))),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _selectDay(_selected.add(const Duration(days: 1))),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _selectDay(_selected.subtract(const Duration(days: 7))),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _selectDay(_selected.add(const Duration(days: 7))),
      },
      child: Focus(
        autofocus: true,
        child: Dialog(
          backgroundColor: AppColors.surface(context),
          surfaceTintColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    widget.title.toUpperCase(),
                    style: TextStyle(
                      fontSize: 11,
                      letterSpacing: 0.8,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textTertiary(context),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    ErpDatePicker.formatLong(_selected),
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                  Text(
                    widget.withTime
                        ? '${ErpDatePicker.weekdayLong[_selected.weekday - 1]} • ${DateFormat('HH:mm').format(_selected)}'
                        : ErpDatePicker.weekdayLong[_selected.weekday - 1],
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: accent,
                    ),
                  ),
                  if (presets.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final p in presets)
                          _PresetPill(
                            label: p.label,
                            selected:
                                ErpDatePicker.dateOnly(p.date) ==
                                ErpDatePicker.dateOnly(_selected),
                            onTap: () => _selectDay(p.date),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  _buildMonthHeader(context),
                  const SizedBox(height: 6),
                  _buildWeekdayRow(context),
                  const SizedBox(height: 2),
                  _buildDayGrid(context, accent),
                  if (widget.withTime) ...[
                    const SizedBox(height: 10),
                    Divider(height: 1, color: AppColors.border(context)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(
                          Icons.schedule_rounded,
                          size: 18,
                          color: AppColors.textSecondary(context),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Saat',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                        const Spacer(),
                        SizedBox(
                          width: 150,
                          height: 96,
                          child: CupertinoTheme(
                            data: CupertinoThemeData(
                              brightness: Theme.of(context).brightness,
                              textTheme: CupertinoTextThemeData(
                                dateTimePickerTextStyle: TextStyle(
                                  fontSize: 19,
                                  color: AppColors.textPrimary(context),
                                ),
                              ),
                            ),
                            child: CupertinoDatePicker(
                              mode: CupertinoDatePickerMode.time,
                              use24hFormat: true,
                              minuteInterval: 5,
                              initialDateTime: DateTime(
                                _selected.year,
                                _selected.month,
                                _selected.day,
                                _selected.hour,
                                _selected.minute - (_selected.minute % 5),
                              ),
                              onDateTimeChanged: (t) => setState(() {
                                _selected = DateTime(
                                  _selected.year,
                                  _selected.month,
                                  _selected.day,
                                  t.hour,
                                  t.minute,
                                );
                              }),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.textSecondary(context),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          child: const Text(
                            'Vazgeç',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          onPressed: _confirm,
                          style: FilledButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text(
                            'Tamam',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMonthHeader(BuildContext context) {
    return Row(
      children: [
        Text(
          '${ErpDatePicker.monthNames[_visibleMonth.month - 1]} ${_visibleMonth.year}',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary(context),
          ),
        ),
        const Spacer(),
        _RoundIconButton(
          icon: Icons.chevron_left_rounded,
          tooltip: 'Önceki ay',
          onTap: _canGoPrev ? () => _shiftMonth(-1) : null,
        ),
        const SizedBox(width: 4),
        _RoundIconButton(
          icon: Icons.chevron_right_rounded,
          tooltip: 'Sonraki ay',
          onTap: _canGoNext ? () => _shiftMonth(1) : null,
        ),
      ],
    );
  }

  Widget _buildWeekdayRow(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Center(
              child: Text(
                ErpDatePicker.weekdayShort[i],
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: i >= 5
                      ? AppColors.textTertiary(context)
                      : AppColors.textSecondary(context),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildDayGrid(BuildContext context, Color accent) {
    final firstOfMonth = DateTime(_visibleMonth.year, _visibleMonth.month, 1);
    final leading = firstOfMonth.weekday - 1; // Pazartesi = 0
    final daysInMonth = DateTime(
      _visibleMonth.year,
      _visibleMonth.month + 1,
      0,
    ).day;
    final today = ErpDatePicker.dateOnly(DateTime.now());
    final selected = ErpDatePicker.dateOnly(_selected);
    final cellCount = ((leading + daysInMonth + 6) ~/ 7) * 7;

    final rows = <Widget>[];
    for (var r = 0; r < cellCount ~/ 7; r++) {
      final cells = <Widget>[];
      for (var c = 0; c < 7; c++) {
        final index = r * 7 + c;
        final dayNum = index - leading + 1;
        if (dayNum < 1 || dayNum > daysInMonth) {
          cells.add(const Expanded(child: SizedBox(height: 40)));
          continue;
        }
        final day = DateTime(_visibleMonth.year, _visibleMonth.month, dayNum);
        final enabled = _isSelectable(day);
        final isSelected = day == selected;
        final isToday = day == today;
        cells.add(
          Expanded(
            child: SizedBox(
              height: 40,
              child: Center(
                child: InkResponse(
                  onTap: enabled ? () => _selectDay(day) : null,
                  radius: 20,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isSelected ? accent : Colors.transparent,
                    ),
                    child: Text(
                      '$dayNum',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: isSelected || isToday
                            ? FontWeight.w800
                            : FontWeight.w500,
                        color: isSelected
                            ? Colors.white
                            : !enabled
                            ? AppColors.textTertiary(
                                context,
                              ).withValues(alpha: 0.45)
                            : isToday
                            ? accent
                            : AppColors.textPrimary(context),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
      rows.add(Row(children: cells));
    }
    return Column(children: rows);
  }
}

class _PresetPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _PresetPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.energeticOrange;
    return Material(
      color: selected
          ? accent.withValues(alpha: 0.14)
          : AppColors.surfaceSubtle(context),
      shape: StadiumBorder(
        side: BorderSide(
          color: selected
              ? accent.withValues(alpha: 0.6)
              : AppColors.border(context),
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: selected ? accent : AppColors.textSecondary(context),
            ),
          ),
        ),
      ),
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  const _RoundIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: AppColors.surfaceSubtle(context),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 32,
            height: 32,
            child: Icon(
              icon,
              size: 20,
              color: onTap == null
                  ? AppColors.textTertiary(context).withValues(alpha: 0.4)
                  : AppColors.textPrimary(context),
            ),
          ),
        ),
      ),
    );
  }
}

/// Apple Takvim simgesi gibi küçük tarih rozeti: üstte ay (renkli şerit), altta büyük gün.
class ErpCalendarBadge extends StatelessWidget {
  final DateTime date;
  final double size;
  final Color? color;

  const ErpCalendarBadge({
    super.key,
    required this.date,
    this.size = 38,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.dangerRed;
    final month = ErpDatePicker.monthNames[date.month - 1]
        .substring(0, 3)
        .toUpperCase();
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: AppColors.surface(context),
          borderRadius: BorderRadius.circular(size * 0.24),
          border: Border.all(color: AppColors.border(context)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Container(
              height: size * 0.3,
              width: double.infinity,
              color: c,
              alignment: Alignment.center,
              child: Text(
                month,
                style: TextStyle(
                  fontSize: size * 0.2,
                  height: 1,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
            Expanded(
              child: Center(
                child: Text(
                  '${date.day}',
                  style: TextStyle(
                    fontSize: size * 0.4,
                    height: 1,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dokunulabilir tarih kartı: [rozet] Bugün / 7 Aralık 2026 Pazartesi [ok].
/// İsteğe bağlı önceki/sonraki gün okları (Satış Defteri gibi günlük ekranlar için).
class ErpDateCard extends StatelessWidget {
  final DateTime? date;
  final String placeholder;
  final String? overrideTitle;
  final bool showTime;
  final VoidCallback? onTap;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback? onClear;

  const ErpDateCard({
    super.key,
    required this.date,
    this.placeholder = 'Tarih seçin',
    this.overrideTitle,
    this.showTime = false,
    this.onTap,
    this.onPrevious,
    this.onNext,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final d = date;
    final title =
        overrideTitle ??
        (d == null ? placeholder : ErpDatePicker.relativeLabel(d));
    final subtitle = d == null || overrideTitle != null
        ? null
        : showTime
        ? '${ErpDatePicker.formatLong(d)} • ${DateFormat('HH:mm').format(d)}'
        : ErpDatePicker.formatLongWithWeekday(d);

    final card = Material(
      color: AppColors.surface(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: AppColors.border(context)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 10, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (d != null)
                ErpCalendarBadge(date: d, size: 34)
              else
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle(context),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.event_outlined,
                    size: 18,
                    color: AppColors.textTertiary(context),
                  ),
                ),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: d == null
                            ? AppColors.textTertiary(context)
                            : AppColors.textPrimary(context),
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              if (onClear != null && d != null)
                InkResponse(
                  onTap: onClear,
                  radius: 14,
                  child: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: AppColors.textTertiary(context),
                  ),
                )
              else
                Icon(
                  Icons.unfold_more_rounded,
                  size: 16,
                  color: AppColors.textTertiary(context),
                ),
            ],
          ),
        ),
      ),
    );

    if (onPrevious == null && onNext == null) return card;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _RoundIconButton(
          icon: Icons.chevron_left_rounded,
          tooltip: 'Önceki gün',
          onTap: onPrevious,
        ),
        const SizedBox(width: 6),
        Flexible(child: card),
        const SizedBox(width: 6),
        _RoundIconButton(
          icon: Icons.chevron_right_rounded,
          tooltip: 'Sonraki gün',
          onTap: onNext,
        ),
      ],
    );
  }
}
