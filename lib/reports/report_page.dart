import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../business/business.dart';
import '../cash/cash_models.dart';
import '../cash/cash_repository.dart';
import '../common/format.dart';
import '../common/widgets.dart';
import '../debts/debt_repository.dart';
import '../settings/home_prefs.dart';
import '../theme/app_style.dart';
import '../theme/app_theme.dart';
import '../debts/debt_models.dart';
import 'report_exporter.dart';
import 'report_visuals.dart';
import 'package:rekap_rapi/l10n/l10n.dart';

enum _Preset { thisMonth, lastMonth, thisYear, custom }

class ReportPage extends StatefulWidget {
  const ReportPage({
    super.key,
    required this.business,
    required this.cash,
    required this.debts,
    required this.changes,
  });

  final Business business;
  final CashRepository cash;
  final DebtRepository debts;
  final ValueNotifier<int> changes;

  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _Loaded {
  _Loaded(this.summary, this.daily, this.byCategory, this.previousByCategory,
      this.debts,
      [this.previous]);
  final Summary summary;

  /// Ringkasan periode sebelumnya, untuk perbandingan laba (null bila tidak dipakai).
  final Summary? previous;
  final List<DailyPoint> daily;
  final List<Map<String, dynamic>> byCategory;

  /// Per kategori periode sebelumnya, untuk tanda naik/turun.
  final List<Map<String, dynamic>>? previousByCategory;

  /// Semua utang dan piutang, untuk kartu jatuh tempo (kosong bila gagal dimuat).
  final List<Debt> debts;
}

/// Satu batang/titik grafik: satu hari, atau satu bulan untuk rentang panjang.
class _Bucket {
  _Bucket(this.label, this.title);
  final String label;
  final String title;
  int cashIn = 0;
  int cashOut = 0;
  int profit = 0;

  /// Berisi hari ini (per hari) atau bulan ini (per bulan).
  bool current = false;
}

class _ReportPageState extends State<ReportPage> {
  _Preset _preset = _Preset.thisMonth;
  late DateTime _from = firstOfMonth(DateTime.now());
  late DateTime _to = lastOfMonth(DateTime.now());
  late Future<_Loaded> _future = _load();
  bool _exporting = false;
  bool _showIncome = false; // donat kategori: pengeluaran dulu

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(_reload);
    homePrefs.addListener(_prefsChanged);
  }

  /// Pilihan grafik di Pengaturan berubah: tampilkan ulang tanpa memuat data lagi.
  void _prefsChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.changes.removeListener(_reload);
    homePrefs.removeListener(_prefsChanged);
    super.dispose();
  }

  Future<_Loaded> _load() async {
    final usaha = !widget.business.isPersonal;
    final (pf, pt) = _previousRange();
    Future<List<Map<String, dynamic>>> byCategory(DateTime f, DateTime t) =>
        usaha ? widget.cash.plByCategory(f, t) : widget.cash.byCategory(f, t);
    final r = await Future.wait([
      widget.cash.summary(_from, _to),
      usaha ? widget.cash.dailyPl(_from, _to) : widget.cash.daily(_from, _to),
      byCategory(_from, _to),
      // Tambahan: bila gagal, grafik utama tetap tampil tanpa perbandingan/jatuh tempo.
      byCategory(pf, pt)
          .then<List<Map<String, dynamic>>?>((v) => v, onError: (_) => null),
      widget.debts.debts().then((v) => v, onError: (_) => <Debt>[]),
      if (widget.business.canSeeProfit) widget.cash.summary(pf, pt),
    ]);
    return _Loaded(
        r[0] as Summary,
        r[1] as List<DailyPoint>,
        r[2] as List<Map<String, dynamic>>,
        r[3] as List<Map<String, dynamic>>?,
        r[4] as List<Debt>,
        r.length > 5 ? r[5] as Summary : null);
  }

  /// Rentang tepat sebelum periode yang dipilih: bulan lalu, tahun lalu, atau rentang sama panjang.
  (DateTime, DateTime) _previousRange() {
    switch (_preset) {
      case _Preset.thisMonth:
      case _Preset.lastMonth:
        final prev = DateTime(_from.year, _from.month - 1);
        return (firstOfMonth(prev), lastOfMonth(prev));
      case _Preset.thisYear:
        return (DateTime(_from.year - 1), DateTime(_from.year - 1, 12, 31));
      case _Preset.custom:
        final days = _to.difference(_from).inDays + 1;
        return (
          _from.subtract(Duration(days: days)),
          _from.subtract(const Duration(days: 1))
        );
    }
  }

  /// Bulan yang pertama tampil di kalender: bulan ini bila ada di periode,
  /// selain itu bulan terakhir periode.
  DateTime get _calendarMonth {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return today.isBefore(_from) || today.isAfter(_to) ? _to : today;
  }

  void _reload() {
    if (mounted) {
      setState(() {
        _future = _load();
      });
    }
  }

  void _toast(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  Future<void> _setPreset(_Preset p) async {
    final now = DateTime.now();
    switch (p) {
      case _Preset.thisMonth:
        _from = firstOfMonth(now);
        _to = lastOfMonth(now);
      case _Preset.lastMonth:
        final prev = DateTime(now.year, now.month - 1);
        _from = firstOfMonth(prev);
        _to = lastOfMonth(prev);
      case _Preset.thisYear:
        _from = DateTime(now.year);
        _to = DateTime(now.year, 12, 31);
      case _Preset.custom:
        final r = await showDateRangePicker(
          context: context,
          firstDate: DateTime(2000),
          lastDate: DateTime(now.year + 1, 12, 31),
          initialDateRange: DateTimeRange(start: _from, end: _to),
        );
        if (r == null) return;
        _from = r.start;
        _to = r.end;
    }
    _preset = p;
    _reload();
  }

  Future<void> _export(bool xlsx) async {
    setState(() => _exporting = true);
    try {
      final exporter = ReportExporter(
          businessName: widget.business.name,
          cash: widget.cash,
          debts: widget.debts,
          incomeLabel: widget.business.isPersonal ? 'Pemasukan' : 'Penjualan');
      if (xlsx) {
        await exporter.exportXlsx(_from, _to);
      } else {
        await exporter.exportCsv(_from, _to);
      }
      _toast(tr('Berkas rekapan dibuat.'));
    } catch (e) {
      _toast(tr('Gagal ekspor: {0}', [e]));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  /// Rentang pendek per hari, rentang panjang per bulan.
  List<_Bucket> _buckets(List<DailyPoint> pts) {
    final now = DateTime.now();
    if (pts.length <= 31) {
      return [
        for (final p in pts)
          _Bucket('${p.day.day}', dateId(p.day))
            ..cashIn = p.cashIn
            ..cashOut = p.cashOut
            ..profit = p.profit
            ..current = p.day.year == now.year &&
                p.day.month == now.month &&
                p.day.day == now.day,
      ];
    }
    final multiYear = pts.first.day.year != pts.last.day.year;
    final byMonth = <String, _Bucket>{};
    for (final p in pts) {
      final key = '${p.day.year}-${p.day.month}';
      final b = byMonth.putIfAbsent(
        key,
        () => _Bucket(
          multiYear
              ? "${monthShort(p.day)} '${p.day.year % 100}"
              : monthShort(p.day),
          monthId(p.day),
        ),
      );
      b.cashIn += p.cashIn;
      b.cashOut += p.cashOut;
      b.profit += p.profit;
      if (p.day.year == now.year && p.day.month == now.month) b.current = true;
    }
    return byMonth.values.toList();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Loaded>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(child: Text(tr('Gagal memuat: {0}', [snap.error])));
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final d = snap.data!;
        final prefs = homePrefs.value;
        final buckets = _buckets(d.daily);
        final hasProfit = buckets.any((b) => b.profit != 0);

        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ContentWidth(
            maxWidth: 900,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
              children: [
                if (snap.connectionState == ConnectionState.waiting)
                  const LinearProgressIndicator(minHeight: 3),
                // Pilihan periode digeser ke kanan-kiri bila tidak muat, tidak turun ke baris baru.
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (final f in <(_Preset, String)>[
                      (_Preset.thisMonth, tr('Bulan ini')),
                      (_Preset.lastMonth, tr('Bulan lalu')),
                      (_Preset.thisYear, tr('Tahun ini')),
                      (_Preset.custom, tr('Pilih tanggal')),
                    ]) ...[
                      ChoiceChip(
                        label: Text(f.$2),
                        selected: _preset == f.$1,
                        onSelected: (_) => _setPreset(f.$1),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
                  child: Text('${dateId(_from)} – ${dateId(_to)}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant)),
                ),
                ListenableBuilder(
                  listenable: homePrefs,
                  builder: (context, _) => _Kpis(
                      summary: d.summary,
                      previous: d.previous,
                      business: widget.business),
                ),
                // Staf hanya melihat kartu Penjualan, Piutang, dan Utang; grafik dan
                // rincian kategori memuat modal dan laba, jadi untuk Pemilik dan Admin.
                if (widget.business.isPersonal ||
                    widget.business.canSeeProfit) ...[
                  if (prefs.rpFlow) ...[
                    SectionTitle(widget.business.isPersonal
                        ? tr('Arus kas')
                        : tr('Penjualan dan pengeluaran')),
                    SoftCard(
                      padding: const EdgeInsets.fromLTRB(8, 16, 16, 12),
                      child: _CashFlowChart(
                        buckets: buckets,
                        inLabel: widget.business.incomeLabel,
                        outLabel: widget.business.isPersonal
                            ? tr('Pengeluaran')
                            : tr('Pengeluaran'),
                      ),
                    ),
                  ],
                  if (!widget.business.isPersonal && prefs.rpProfit) ...[
                    SectionTitle(tr('Laba')),
                    SoftCard(
                      padding: const EdgeInsets.fromLTRB(8, 16, 16, 12),
                      child: hasProfit
                          ? _ProfitChart(buckets: buckets, label: tr('Laba'))
                          : EmptyState(
                              icon: Icons.trending_up_rounded,
                              title: tr('Belum ada data laba'),
                            ),
                    ),
                  ],
                  if (prefs.rpCategory) ...[
                    SectionTitle(tr('Per kategori')),
                    SoftCard(
                        child: CategoryBreakdown(
                      rows: d.byCategory,
                      previous: d.previousByCategory,
                      incomeName: widget.business.incomeLabel,
                      income: _showIncome,
                      onToggle: (v) => setState(() => _showIncome = v),
                    )),
                  ],
                  // Periode lebih dari sebulan: kalender bisa berpindah antarbulan.
                  if (prefs.rpCalendar) ...[
                    SectionTitle(tr('Pengeluaran harian')),
                    SoftCard(
                      child: SpendingCalendar(
                          points: d.daily,
                          month: _calendarMonth,
                          from: _from,
                          to: _to),
                    ),
                  ],
                ],
                if (prefs.rpDue && d.debts.any((x) => !x.settled)) ...[
                  SectionTitle(tr('Jatuh tempo utang piutang')),
                  SoftCard(child: DueDebtsCard(debts: d.debts)),
                ],
                if (widget.business.canManage) ...[
                  SectionTitle(tr('Ekspor')),
                  SoftCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton.icon(
                          onPressed: _exporting ? null : () => _export(true),
                          icon: const Icon(Icons.table_chart_outlined),
                          label: Text(tr('Unduh Excel (.xlsx)')),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: _exporting ? null : () => _export(false),
                          icon: const Icon(Icons.description_outlined),
                          label: Text(tr('Unduh CSV (transaksi kas)')),
                        ),
                        if (_exporting)
                          const Padding(
                            padding: EdgeInsets.only(top: 12),
                            child: LinearProgressIndicator(),
                          ),
                      ],
                    ),
                  ),
                ] else
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(
                      tr('Ekspor rekapan hanya untuk Pemilik dan Admin.'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Kpis extends StatelessWidget {
  const _Kpis({required this.summary, required this.business, this.previous});

  final Summary summary;
  final Summary? previous;
  final Business business;

  /// Selisih laba terhadap periode sebelumnya.
  String? _compare() {
    final p = previous;
    if (p == null) return null;
    final diff = summary.net - p.net;
    if (diff == 0) return tr('sama seperti periode lalu');
    return tr('{0} {1} dari periode lalu',
        [diff > 0 ? tr('naik') : tr('turun'), rupiah(diff.abs())]);
  }

  @override
  Widget build(BuildContext context) {
    // Kartu utama selebar penuh; kartu lain seragam dan membagi lebar sama rata.
    final Widget hero;
    final List<Widget> cards;
    if (business.isPersonal) {
      final net = summary.totalIn - summary.totalOut;
      // Saldo kas adalah kartu utama Pembukuan Pribadi.
      hero = _HeroKpi(
          tr('Saldo kas'),
          summary.balance,
          summary.balance >= 0 ? Brand.deep : Brand.expense,
          Icons.account_balance_wallet_rounded);
      cards = [
        _Kpi(tr('Pemasukan'), summary.totalIn, Brand.income,
            Icons.south_west_rounded),
        _Kpi(tr('Pengeluaran'), summary.totalOut, Brand.expense,
            Icons.north_east_rounded),
        _Kpi(tr('Selisih periode'), net,
            net >= 0 ? Brand.income : Brand.expense, Icons.swap_vert_rounded),
        _Kpi(tr('Piutang belum lunas'), summary.receivableOpen,
            Brand.receivable, Icons.call_received_rounded),
        _Kpi(tr('Utang belum lunas'), summary.payableOpen, Brand.payable,
            Icons.call_made_rounded),
      ];
    } else {
      final profit = summary.net >= 0;
      // Laba hanya untuk Pemilik dan Admin.
      hero = business.canSeeProfit
          ? _HeroKpi(
              profit ? tr('Laba') : tr('Rugi'),
              summary.net.abs(),
              profit ? profitColor(context) : Brand.expense,
              profit ? Icons.trending_up_rounded : Icons.trending_down_rounded,
              sub: _compare())
          : const SizedBox.shrink();
      cards = [
        _Kpi(business.incomeLabel, summary.incomeTotal, Brand.income,
            Icons.south_west_rounded),
        if (business.canSeeProfit)
          _Kpi(tr('Pengeluaran'), summary.expenseTotal, Brand.expense,
              Icons.north_east_rounded),
        _Kpi(tr('Piutang belum lunas'), summary.receivableOpen,
            Brand.receivable, Icons.call_received_rounded),
        _Kpi(tr('Utang belum lunas'), summary.payableOpen, Brand.payable,
            Icons.call_made_rounded),
        // Saldo kas disembunyikan; dihidupkan di Pengaturan.
        if (business.canSeeProfit && homePrefs.value.showCashBalance)
          _Kpi(tr('Saldo kas saat ini'), summary.balance, Brand.deep,
              Icons.account_balance_wallet_rounded),
      ];
    }
    return LayoutBuilder(builder: (context, c) {
      const gap = 12.0;
      final wide = c.maxWidth >= 720;
      // Lebar: semua kartu sebaris bila muat (maks. 4); sempit: dua per baris.
      final cols = wide ? (cards.length <= 5 ? cards.length : 3) : 2;
      final rows = <Widget>[];
      for (var i = 0; i < cards.length; i += cols) {
        final chunk = cards.sublist(i, (i + cols).clamp(0, cards.length));
        rows.add(IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var j = 0; j < chunk.length; j++) ...[
              if (j > 0) const SizedBox(width: gap),
              Expanded(child: chunk[j]),
            ],
          ]),
        ));
      }
      final showHero = hero is! SizedBox;
      return Column(children: [
        if (showHero) ...[hero, const SizedBox(height: gap)],
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const SizedBox(height: gap),
          rows[i],
        ],
      ]);
    });
  }
}

/// Kartu utama (Laba): selebar penuh, angka besar, dengan perbandingan periode lalu.
class _HeroKpi extends StatelessWidget {
  const _HeroKpi(this.label, this.value, this.color, this.icon, {this.sub});

  final String label;
  final int value;
  final Color color;
  final IconData icon;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = StyleTokens.of(context);
    // Gradasi dari warna kartu: pekat di kiri atas, lebih terang di kanan bawah.
    final deep = Color.lerp(color, Colors.black, 0.45)!;
    final gradient = BoxDecoration(
      borderRadius: BorderRadius.circular(26),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: tokens.style == AppStyle.glass
            ? [deep.withValues(alpha: 0.85), color.withValues(alpha: 0.7)]
            : [deep, color],
      ),
      boxShadow: [
        BoxShadow(
            color: color.withValues(alpha: 0.28),
            blurRadius: 18,
            offset: const Offset(0, 8)),
      ],
    );
    // Tiap gaya punya kartu utama sendiri; teks putih di atas warna penuh.
    final (BoxDecoration? deco, Color fg) = switch (tokens.style) {
      AppStyle.standard || AppStyle.glass => (gradient, Colors.white),
      AppStyle.brutal => (
          tokens.card().copyWith(color: color),
          Colors.white,
        ),
      AppStyle.minimal || AppStyle.neumorph || AppStyle.cyber => (
          null,
          color,
        ),
    };
    final muted = fg == Colors.white
        ? Colors.white.withValues(alpha: 0.85)
        : theme.colorScheme.onSurfaceVariant;
    final chip = fg == Colors.white
        ? Colors.white.withValues(alpha: 0.18)
        : color.withValues(alpha: 0.12);
    return StyledBox(
      padding: const EdgeInsets.all(22),
      radius: tokens.style == AppStyle.standard ? 26 : null,
      tint: deco == null ? color : null,
      decoration: deco,
      child: Row(children: [
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label,
                style: theme.textTheme.titleSmall
                    ?.copyWith(color: muted, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(rupiah(value),
                  style: theme.textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w800, color: fg, height: 1.1)),
            ),
            if (sub != null) ...[
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: chip,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(sub!,
                    style: theme.textTheme.labelMedium?.copyWith(color: fg)),
              ),
            ],
          ]),
        ),
        const SizedBox(width: 12),
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: chip,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Icon(icon, color: fg, size: 28),
        ),
      ]),
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi(this.label, this.value, this.color, this.icon);

  final String label;
  final int value;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Kartu bernuansa warna mengikuti gaya tampilan.
    return StyledBox(
      padding: const EdgeInsets.all(14),
      tint: color,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          IconBadge(icon, color: color, size: 32),
          const SizedBox(width: 8),
          Expanded(
            child: FitText(label,
                maxLines: 2,
                minFontSize: 10,
                style: theme.textTheme.labelMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ),
        ]),
        const Spacer(),
        const SizedBox(height: 12),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(rupiah(value),
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w600, color: color)),
        ),
      ]),
    );
  }
}

FlTitlesData _titles(BuildContext context, List<_Bucket> buckets) {
  final muted = Theme.of(context).colorScheme.onSurfaceVariant;
  final style = Theme.of(context)
      .textTheme
      .labelSmall
      ?.copyWith(color: muted, fontSize: 10);
  // Hindari label menumpuk pada rentang bulan yang berisi 28-31 batang.
  final step = buckets.length > 16 ? 5 : (buckets.length > 8 ? 2 : 1);
  return FlTitlesData(
    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
    leftTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 48,
        getTitlesWidget: (v, meta) {
          if (v == meta.max || v == meta.min && v != 0) {
            return const SizedBox.shrink();
          }
          return SideTitleWidget(
            meta: meta,
            child: Text(compact(v), style: style),
          );
        },
      ),
    ),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 26,
        interval: 1,
        getTitlesWidget: (v, meta) {
          final i = v.toInt();
          if (i < 0 || i >= buckets.length || i % step != 0) {
            return const SizedBox.shrink();
          }
          return SideTitleWidget(
            meta: meta,
            space: 6,
            child: Text(buckets[i].label, style: style),
          );
        },
      ),
    ),
  );
}

FlGridData _grid(BuildContext context) => FlGridData(
      show: true,
      drawVerticalLine: false,
      getDrawingHorizontalLine: (_) => FlLine(
        color: Theme.of(context).dividerTheme.color ?? Colors.grey,
        strokeWidth: 1,
      ),
    );

class _Legend extends StatelessWidget {
  const _Legend(this.items);

  final List<(String, Color)> items;

  @override
  Widget build(BuildContext context) =>
      Wrap(spacing: 16, runSpacing: 4, children: [
        for (final i in items)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                    color: i.$2, borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 8),
            Text(i.$1, style: Theme.of(context).textTheme.labelMedium),
          ]),
      ]);
}

class _CashFlowChart extends StatelessWidget {
  const _CashFlowChart({
    required this.buckets,
    this.inLabel = 'Pemasukan',
    this.outLabel = 'Pengeluaran',
  });

  final List<_Bucket> buckets;
  final String inLabel;
  final String outLabel;

  @override
  Widget build(BuildContext context) {
    final peak = buckets.fold<int>(
        0, (m, b) => [m, b.cashIn, b.cashOut].reduce((a, c) => a > c ? a : c));
    if (peak == 0) {
      return EmptyState(
        icon: Icons.bar_chart_rounded,
        title: tr('Belum ada arus kas'),
      );
    }
    final dense = buckets.length > 16;
    final theme = Theme.of(context);
    final net = buckets.fold<int>(0, (s, b) => s + b.cashIn - b.cashOut);
    // Periode sekarang (hari ini / bulan ini) tampil penuh, yang lain meredup.
    final current = buckets.indexWhere((b) => b.current);
    Color shade(Color c, int i) =>
        current < 0 || i == current ? c : c.withValues(alpha: 0.45);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(left: 16, bottom: 10),
        child: Text.rich(
          TextSpan(children: [
            TextSpan(text: '${tr('Selisih')}  '),
            TextSpan(
              text: '${net >= 0 ? '+' : '-'}${rupiah(net.abs())}',
              style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: net >= 0 ? Brand.income : Brand.expense),
            ),
          ]),
          style: theme.textTheme.titleSmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(left: 16, bottom: 12),
        child: _Legend([(inLabel, Brand.income), (outLabel, Brand.expense)]),
      ),
      SizedBox(
        height: 240,
        child: BarChart(
          BarChartData(
            maxY: peak * 1.15,
            minY: 0,
            alignment: BarChartAlignment.spaceAround,
            gridData: _grid(context),
            borderData: FlBorderData(show: false),
            titlesData: _titles(context, buckets),
            barTouchData: BarTouchData(
              touchTooltipData: BarTouchTooltipData(
                // Satu keterangan untuk kedua batang: masuk, keluar, dan selisihnya.
                getTooltipItem: (group, gi, rod, ri) {
                  if (ri != 0) return null;
                  final b = buckets[group.x];
                  final diff = b.cashIn - b.cashOut;
                  return BarTooltipItem(
                    '${b.title}\n$inLabel ${rupiah(b.cashIn)}\n'
                    '$outLabel ${rupiah(b.cashOut)}\n'
                    '${tr('Selisih')} ${diff >= 0 ? '+' : '-'}${rupiah(diff.abs())}',
                    const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 12),
                  );
                },
              ),
            ),
            barGroups: [
              for (var i = 0; i < buckets.length; i++)
                BarChartGroupData(
                  x: i,
                  barsSpace: dense ? 1 : 3,
                  barRods: [
                    BarChartRodData(
                      toY: buckets[i].cashIn.toDouble(),
                      color: shade(Brand.income, i),
                      width: dense ? 4 : 10,
                      borderRadius: BorderRadius.circular(3),
                    ),
                    BarChartRodData(
                      toY: buckets[i].cashOut.toDouble(),
                      color: shade(Brand.expense, i),
                      width: dense ? 4 : 10,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    ]);
  }
}

class _ProfitChart extends StatelessWidget {
  const _ProfitChart({required this.buckets, this.label = 'Keuntungan'});

  final List<_Bucket> buckets;
  final String label;

  @override
  Widget build(BuildContext context) {
    final maxV = buckets.fold<int>(0, (m, b) => b.profit > m ? b.profit : m);
    final minV = buckets.fold<int>(0, (m, b) => b.profit < m ? b.profit : m);
    final span = (maxV - minV) == 0 ? 1 : (maxV - minV);
    // Gradien garis mengikuti titik terendah-tertinggi garis itu sendiri: hijau di
    // atas nol, merah di bawah nol.
    final hi = buckets.map((b) => b.profit).reduce(math.max);
    final lo = buckets.map((b) => b.profit).reduce(math.min);
    final zero = hi <= 0
        ? 0.0
        : lo >= 0
            ? 1.0
            : hi / (hi - lo);
    final lineGradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: const [Brand.income, Brand.income, Brand.expense, Brand.expense],
      stops: [0, zero, zero, 1],
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(left: 16, bottom: 12),
        child: _Legend([(label, Brand.income), (tr('Rugi'), Brand.expense)]),
      ),
      SizedBox(
        height: 220,
        child: LineChart(
          LineChartData(
            minX: 0,
            maxX: (buckets.length - 1).toDouble().clamp(1, double.infinity),
            minY: minV < 0 ? minV - span * 0.1 : 0,
            maxY: maxV + span * 0.15,
            gridData: _grid(context),
            borderData: FlBorderData(show: false),
            titlesData: _titles(context, buckets),
            extraLinesData: ExtraLinesData(horizontalLines: [
              if (minV < 0)
                HorizontalLine(
                    y: 0,
                    color: Theme.of(context).colorScheme.outline,
                    strokeWidth: 1,
                    dashArray: [4, 4]),
            ]),
            lineTouchData: LineTouchData(
              touchTooltipData: LineTouchTooltipData(
                getTooltipItems: (spots) => [
                  for (final s in spots)
                    LineTooltipItem(
                      '${buckets[s.x.toInt()].title}\n'
                      '${s.y < 0 ? tr('Rugi') : label} ${rupiah(s.y.abs())}',
                      const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 12),
                    ),
                ],
              ),
            ),
            lineBarsData: [
              LineChartBarData(
                spots: [
                  for (var i = 0; i < buckets.length; i++)
                    FlSpot(i.toDouble(), buckets[i].profit.toDouble()),
                ],
                isCurved: true,
                curveSmoothness: 0.2,
                preventCurveOverShooting: true,
                gradient: lineGradient,
                barWidth: 3,
                dotData: FlDotData(
                  show: buckets.length <= 16,
                  getDotPainter: (spot, _, __, ___) => FlDotCirclePainter(
                    radius: 3,
                    color: spot.y < 0 ? Brand.expense : Brand.income,
                    strokeWidth: 0,
                  ),
                ),
                // Area hijau di atas nol, merah di bawah nol.
                belowBarData: BarAreaData(
                  show: true,
                  color: Brand.income.withValues(alpha: 0.14),
                  cutOffY: 0,
                  applyCutOffY: true,
                ),
                aboveBarData: BarAreaData(
                  show: minV < 0,
                  color: Brand.expense.withValues(alpha: 0.14),
                  cutOffY: 0,
                  applyCutOffY: true,
                ),
              ),
            ],
          ),
        ),
      ),
    ]);
  }
}
