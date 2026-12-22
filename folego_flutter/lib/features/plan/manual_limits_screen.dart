import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/theme/app_color_tokens.dart';
import '../../core/theme/category_visuals.dart';
import '../../core/privacy/financial_privacy.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/budget_overview_item.dart';
import '../../data/repositories/folego_repository.dart';
import '../../data/repositories/folego_repository_budget.dart';

/// Only monthly category limits, not the legacy planning intelligence.
class ManualLimitsScreen extends StatefulWidget {
  const ManualLimitsScreen({
    super.key,
    required this.repository,
    required this.spaceId,
  });
  final FolegoRepository repository;
  final String spaceId;
  @override
  State<ManualLimitsScreen> createState() => _ManualLimitsScreenState();
}

class _ManualLimitsScreenState extends State<ManualLimitsScreen> {
  late DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  late Future<List<BudgetOverviewItem>> data = _load();
  Future<List<BudgetOverviewItem>> _load() => widget.repository
      .getBudgetOverview(spaceId: widget.spaceId, periodMonth: month);
  void _move(int n) => setState(() {
    month = DateTime(month.year, month.month + n);
    data = _load();
  });
  void _refresh() => setState(() => data = _load());

  Future<void> _edit(BudgetOverviewItem item) async {
    final targetMonth = month;
    final c = TextEditingController(
      text: item.hasBudget
          ? item.plannedAmount.toStringAsFixed(2).replaceAll('.', ',')
          : '',
    );
    final value = await showDialog<double>(
      context: context,
      builder: (ctx) {
        String? error;
        return StatefulBuilder(
          builder: (context, update) => AlertDialog(
            title: Text('Limite: ${item.categoryName}'),
            content: TextField(
              controller: c,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Limite mensal',
                prefixText: 'R\$ ',
                helperText: 'Zero para remover',
                errorText: error,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () {
                  final raw = c.text.trim();
                  final parsed = double.tryParse(
                    raw.contains(',')
                        ? raw.replaceAll('.', '').replaceAll(',', '.')
                        : raw,
                  );
                  if (parsed == null || !parsed.isFinite || parsed < 0) {
                    update(() => error = 'Informe um valor válido.');
                    return;
                  }
                  Navigator.pop(ctx, parsed);
                },
                child: const Text('Salvar'),
              ),
            ],
          ),
        );
      },
    );
    c.dispose();
    if (value == null || !mounted) return;
    try {
      await widget.repository.setBudgetLimit(
        spaceId: widget.spaceId,
        periodMonth: targetMonth,
        categoryId: item.categoryId,
        plannedAmount: value,
        scope: BudgetLimitScope.month,
      );
      if (mounted) _refresh();
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível salvar o limite.')),
        );
    }
  }

  Color _progress(double ratio, FolegoColorTokens t) => ratio > 1
      ? t.estourado
      : ratio >= .85
      ? t.apertado
      : t.marca;
  Widget _bar(double a, double b, {double height = 17}) {
    final t = FolegoColorTokens.of(context);
    final ratio = b > 0 ? a / b : 0.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: LinearProgressIndicator(
        minHeight: height,
        value: FinancialPrivacy.hidden.value
            ? 0
            : ratio.clamp(0.0, 1.0).toDouble(),
        backgroundColor: t.superficieAlta,
        color: _progress(ratio, t),
      ),
    );
  }

  Widget _row(BudgetOverviewItem item, {bool child = false}) {
    final t = FolegoColorTokens.of(context);
    final v = CategoryVisuals.resolve(
      brightness: Theme.of(context).brightness,
      category: item.categoryName,
      colorHex: item.colorHex,
    );
    return Padding(
      padding: EdgeInsets.only(
        left: child ? 34 : 0,
        bottom: child ? 17 : 9,
        top: child ? 0 : 22,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (!child)
            CircleAvatar(
              radius: 15,
              backgroundColor: v.color,
              child: Icon(v.icon, color: Colors.white, size: 17),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 5,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Text(
                            item.categoryName,
                            style: TextStyle(
                              color: item.hasBudget
                                  ? t.textoPrincipal
                                  : t.textoSecundario,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          if (item.hasBudget)
                            Text(
                              '${Formatters.money(item.actualAmount)} de ${Formatters.money(item.plannedAmount)}',
                              style: TextStyle(
                                color: t.textoSecundario,
                                fontSize: 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: item.hasBudget
                          ? 'Editar limite'
                          : 'Definir limite',
                      onPressed: () => _edit(item),
                      icon: Icon(
                        item.hasBudget ? Icons.edit_outlined : Icons.add,
                        color: t.textoSecundario,
                        size: 17,
                      ),
                    ),
                  ],
                ),
                _bar(item.actualAmount, item.plannedAmount),
              ],
            ),
          ),
        ],
      ),
    );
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
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
              child: Wrap(
                runSpacing: 5,
                spacing: 18,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'Limite de gastos',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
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
            Expanded(
              child: ValueListenableBuilder<bool>(
                valueListenable: FinancialPrivacy.hidden,
                builder: (context, hidden, _) =>
                    FutureBuilder<List<BudgetOverviewItem>>(
                      future: data,
                      builder: (context, s) {
                        if (s.hasError)
                          return Center(
                            child: TextButton(
                              onPressed: _refresh,
                              child: const Text(
                                'Não carregou. Tentar novamente',
                              ),
                            ),
                          );
                        if (!s.hasData)
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        final all = s.data!.where((x) => !x.isPending).toList();
                        final parents = all.where((x) => x.isParent).toList()
                          ..sort(
                            (a, b) => a.categoryName.compareTo(b.categoryName),
                          );
                        final funded = parents
                            .where((x) => x.hasBudget)
                            .toList();
                        final budget = funded.fold<double>(
                          0,
                          (a, b) => a + b.plannedAmount,
                        );
                        final spent = funded.fold<double>(
                          0,
                          (a, b) => a + b.actualAmount,
                        );
                        return ListView(
                          padding: const EdgeInsets.fromLTRB(26, 30, 26, 40),
                          children: [
                            Center(
                              child: Column(
                                children: [
                                  Text(
                                    'despesas',
                                    style: TextStyle(
                                      color: t.estourado,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    '${Formatters.money(spent)} de ${Formatters.money(budget)}',
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 18),
                            _bar(spent, budget, height: 42),
                            const SizedBox(height: 18),
                            for (final parent in parents) ...[
                              _row(parent),
                              for (final sub in all.where(
                                (x) => x.parentId == parent.categoryId,
                              ))
                                _row(sub, child: true),
                            ],
                          ],
                        );
                      },
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
