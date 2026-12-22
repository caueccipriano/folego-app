import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/privacy/financial_privacy.dart';
import '../../core/theme/app_color_tokens.dart';
import '../../core/theme/category_visuals.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/budget_overview_item.dart';
import '../../data/models/monthly_money_summary.dart';
import '../../data/models/category_tag.dart';
import '../../data/models/transaction_item.dart';
import '../../data/repositories/folego_repository.dart';
import '../../data/repositories/folego_repository_categories.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ManualReportsScreen extends StatefulWidget {
  const ManualReportsScreen({
    super.key,
    required this.repository,
    required this.spaceId,
  });
  final FolegoRepository repository;
  final String spaceId;
  @override
  State<ManualReportsScreen> createState() => _ManualReportsScreenState();
}

class _ManualReportsScreenState extends State<ManualReportsScreen> {
  late DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  int tab = 0;
  Future<List<BudgetOverviewItem>>? categories;
  Future<MonthlyMoneySummary>? summary;
  Future<List<TransactionItem>>? events;
  Future<List<_ReportLine>>? tags;
  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    categories = null;
    summary = null;
    events = null;
    tags = null;
  }

  void _move(int n) => setState(() {
    month = DateTime(month.year, month.month + n);
    _load();
  });
  bool _inMonth(TransactionItem e) =>
      e.status == 'confirmed' &&
      e.occurredAt.year == month.year &&
      e.occurredAt.month == month.month;
  Future<List<_ReportLine>> _tagRows() async {
    final target = month;
    final color = FolegoColorTokens.of(context).marca;
    final all =
        (await (events ??= widget.repository.getTransactions(widget.spaceId)))
            .where(
              (e) =>
                  e.status == 'confirmed' &&
                  e.occurredAt.year == target.year &&
                  e.occurredAt.month == target.month,
            )
            .where((e) => e.isIncome || e.isExpense)
            .toList();
    final tagList = await widget.repository.listCategoryTags(widget.spaceId);
    final names = <String, CategoryTag>{for (final tag in tagList) tag.id: tag};
    final total = <String, double>{};
    final byId = {for (final e in all) e.id: e};
    final ids = byId.keys.toList();
    for (var offset = 0; offset < ids.length; offset += 80) {
      final rows = await Supabase.instance.client
          .from('financial_event_tags')
          .select('event_id,tag_id')
          .eq('space_id', widget.spaceId)
          .inFilter('event_id', ids.skip(offset).take(80).toList());
      for (final row in rows) {
        final key = row['tag_id'] as String;
        final event = byId[row['event_id']];
        if (event == null || !names.containsKey(key)) continue;
        total.update(
          key,
          (v) => v + event.amount.abs(),
          ifAbsent: () => event.amount.abs(),
        );
      }
    }
    return total.entries
        .map(
          (e) => _ReportLine(
            names[e.key]!.name,
            e.value,
            color,
            Icons.label_outline,
          ),
        )
        .toList()
      ..sort((a, b) => b.amount.compareTo(a.amount));
  }

  Widget _async<T>(Future<T> f, Widget Function(T) builder) => FutureBuilder<T>(
    future: f,
    builder: (context, s) {
      if (s.hasError)
        return Center(
          child: TextButton(
            onPressed: () => setState(_load),
            child: const Text('Não carregou. Tentar novamente'),
          ),
        );
      if (!s.hasData) return const Center(child: CircularProgressIndicator());
      return builder(s.data as T);
    },
  );
  Widget _breakdown(List<_ReportLine> rows) {
    final t = FolegoColorTokens.of(context);
    if (rows.isEmpty)
      return const Center(child: Text('Nenhum lançamento no período.'));
    final sum = rows.fold<double>(0, (a, b) => a + b.amount);
    final list = Column(
      children: [
        for (final r in rows) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: r.color,
                  child: Icon(r.icon, size: 18, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    r.label,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      Formatters.money(r.amount),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (!FinancialPrivacy.hidden.value && sum > 0)
                      Text(
                        '${(100 * r.amount / sum).toStringAsFixed(1).replaceAll('.', ',')}%',
                        style: TextStyle(
                          color: t.textoSecundario,
                          fontSize: 11,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          Divider(height: 1, color: t.borda),
        ],
      ],
    );
    final doughnut = FinancialPrivacy.hidden.value
        ? const SizedBox.shrink()
        : SizedBox(
            width: 240,
            height: 240,
            child: CustomPaint(painter: _Donut(rows)),
          );
    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: c.maxWidth > 650
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: list),
                  const SizedBox(width: 48),
                  doughnut,
                ],
              )
            : Column(children: [doughnut, const SizedBox(height: 20), list]),
      ),
    );
  }

  Widget _body() {
    final t = FolegoColorTokens.of(context);
    switch (tab) {
      case 0:
        return _async(
          categories ??= widget.repository.getBudgetOverview(
            spaceId: widget.spaceId,
            periodMonth: month,
          ),
          (all) {
            final rows = all.where((e) => e.isParent && e.actualAmount > 0).map(
              (e) {
                final v = CategoryVisuals.resolve(
                  brightness: Theme.of(context).brightness,
                  category: e.categoryName,
                  colorHex: e.colorHex,
                );
                return _ReportLine(
                  e.categoryName,
                  e.actualAmount,
                  v.color,
                  v.icon,
                );
              },
            ).toList()..sort((a, b) => b.amount.compareTo(a.amount));
            return _breakdown(rows);
          },
        );
      case 1:
        return _async(
          summary ??= widget.repository.getMonthlyMoneySummary(
            spaceId: widget.spaceId,
            periodMonth: month,
          ),
          (s) => _breakdown([
            _ReportLine(
              'Entradas',
              s.realIncome.abs(),
              t.marca,
              Icons.call_received,
            ),
            _ReportLine(
              'Saídas',
              s.competenceExpenses.abs(),
              t.estourado,
              Icons.call_made,
            ),
          ]),
        );
      case 2:
        return _async(
          events ??= widget.repository.getTransactions(widget.spaceId),
          (all) {
            final amounts = <String, double>{};
            for (final e in all.where(_inMonth)) {
              if (!e.isExpense) continue;
              final name = e.accountName ?? 'Sem conta';
              amounts.update(
                name,
                (v) => v + e.amount.abs(),
                ifAbsent: () => e.amount.abs(),
              );
            }
            return _breakdown(
              amounts.entries
                  .map(
                    (e) => _ReportLine(
                      e.key,
                      e.value,
                      t.marca,
                      Icons.account_balance_outlined,
                    ),
                  )
                  .toList()
                ..sort((a, b) => b.amount.compareTo(a.amount)),
            );
          },
        );
      default:
        return _async(tags ??= _tagRows(), _breakdown);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = FolegoColorTokens.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Material(
        color: t.superficie,
        borderRadius: BorderRadius.circular(25),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 5,
                children: [
                  const Text(
                    'Relatórios',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Mês anterior',
                        onPressed: () => _move(-1),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Flexible(
                        child: Text(
                          DateFormat('MMMM yyyy', 'pt_BR').format(month),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Próximo mês',
                        onPressed: () => _move(1),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: t.borda),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (i, label) in [
                    'Categorias',
                    'Entradas x Saídas',
                    'Contas',
                    'Tags',
                  ].indexed)
                    TextButton(
                      onPressed: () => setState(() {
                        tab = i;
                      }),
                      style: TextButton.styleFrom(
                        foregroundColor: i == tab ? t.marca : t.textoSecundario,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 15,
                        ),
                      ),
                      child: Text(
                        label,
                        style: TextStyle(
                          decoration: i == tab
                              ? TextDecoration.underline
                              : TextDecoration.none,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Divider(height: 1, color: t.borda),
            Expanded(
              child: ValueListenableBuilder<bool>(
                valueListenable: FinancialPrivacy.hidden,
                builder: (context, hidden, _) => _body(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReportLine {
  const _ReportLine(this.label, this.amount, this.color, this.icon);
  final String label;
  final double amount;
  final Color color;
  final IconData icon;
}

class _Donut extends CustomPainter {
  const _Donut(this.rows);
  final List<_ReportLine> rows;
  @override
  void paint(Canvas canvas, Size size) {
    final sum = rows.fold<double>(0, (a, b) => a + b.amount);
    if (sum <= 0) return;
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: math.min(size.width, size.height) * .37,
    );
    var angle = -math.pi / 2;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.min(size.width, size.height) * .21;
    for (final row in rows) {
      final sweep = 2 * math.pi * row.amount / sum;
      paint.color = row.color;
      canvas.drawArc(
        rect,
        angle + .014,
        math.max(0.0, sweep - .028),
        false,
        paint,
      );
      angle += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _Donut oldDelegate) => oldDelegate.rows != rows;
}
