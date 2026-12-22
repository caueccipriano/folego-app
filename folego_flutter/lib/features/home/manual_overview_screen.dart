import 'dart:math';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/privacy/financial_privacy.dart';
import '../../core/realtime/realtime_invalidation.dart';
import '../../core/realtime/realtime_refresh_view.dart';
import '../../core/theme/app_color_tokens.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/budget_overview_item.dart';
import '../../data/models/financial_space.dart';
import '../../data/models/monthly_money_summary.dart';
import '../../data/models/transaction_filters.dart';
import '../../data/models/upcoming_events.dart';
import '../../data/models/wallet_overview.dart';
import '../../data/repositories/folego_repository.dart';
import '../transactions/transactions_screen.dart';
import '../transactions/statement_import_screen.dart';
import '../profile/category_management_screen.dart';
import 'financial_analytics_screen.dart';
import 'home_screen.dart';
import 'quick_register_sheet.dart';
import 'upcoming_events_screen.dart';

/// An overview for manual financial management. All figures come from the
/// existing authenticated financial-space RPCs, never from client estimates.
class ManualOverviewScreen extends StatefulWidget {
  const ManualOverviewScreen({
    super.key,
    required this.space,
    required this.repository,
    required this.onOpenWallet,
    required this.onOpenLimits,
  });

  final FinancialSpace space;
  final FolegoRepository repository;
  final ValueChanged<int> onOpenWallet;
  final VoidCallback onOpenLimits;

  @override
  State<ManualOverviewScreen> createState() => _ManualOverviewScreenState();
}

class _ManualOverviewScreenState extends State<ManualOverviewScreen> {
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  int _revision = 0;
  void _refresh() => setState(() => _revision++);
  void _move(int delta) => setState(() {
    _month = DateTime(_month.year, _month.month + delta);
  });

  Future<void> _register(String type) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => QuickRegisterSheet(
        space: widget.space,
        repository: widget.repository,
        initialType: type,
      ),
    );
    if (mounted && saved == true) _refresh();
  }

  Future<void> _transfer() async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => _ManualTransferSheet(
        space: widget.space,
        repository: widget.repository,
      ),
    );
    if (mounted && saved == true) _refresh();
  }

  Future<void> _transactions({Set<String>? types, String? category}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TransactionsScreen(
          repository: widget.repository,
          space: widget.space,
          initialFilters: TransactionFilters(
            startDate: _month,
            endDate: DateTime(_month.year, _month.month + 1, 0),
            eventTypes: types ?? const {},
            categoryId: category,
          ),
        ),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _reports() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FinancialAnalyticsScreen(
          repository: widget.repository,
          spaceId: widget.space.id,
        ),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _agenda() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UpcomingEventsScreen(
          repository: widget.repository,
          spaceId: widget.space.id,
        ),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _import() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StatementImportScreen(
          repository: widget.repository,
          spaceId: widget.space.id,
        ),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _manageCategories() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CategoryManagementScreen(
          repository: widget.repository,
          spaceId: widget.space.id,
        ),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _legacy() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Seu Fôlego hoje')),
          body: HomeScreen(space: widget.space, repository: widget.repository),
        ),
      ),
    );
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = FolegoColorTokens.of(context);
    return RealtimeRefreshView(
      domain: AppRealtimeDomain.home,
      identity: (widget.space.id, _month, _revision),
      builder: (key) => _OverviewData(
        key: key,
        widget: widget,
        month: _month,
        onMove: _move,
        onRefresh: _refresh,
        onRegister: _register,
        onTransfer: _transfer,
        onTransactions: _transactions,
        onReports: _reports,
        onAgenda: _agenda,
        onLegacy: _legacy,
        onImport: _import,
        onManageCategories: _manageCategories,
        background: tokens.fundo,
      ),
    );
  }
}

typedef _TransactionOpener =
    Future<void> Function({Set<String>? types, String? category});

class _OverviewData extends StatefulWidget {
  const _OverviewData({
    super.key,
    required this.widget,
    required this.month,
    required this.onMove,
    required this.onRefresh,
    required this.onRegister,
    required this.onTransfer,
    required this.onTransactions,
    required this.onReports,
    required this.onAgenda,
    required this.onLegacy,
    required this.onImport,
    required this.onManageCategories,
    required this.background,
  });
  final ManualOverviewScreen widget;
  final DateTime month;
  final ValueChanged<int> onMove;
  final VoidCallback onRefresh;
  final ValueChanged<String> onRegister;
  final VoidCallback onTransfer;
  final _TransactionOpener onTransactions;
  final VoidCallback onReports,
      onAgenda,
      onLegacy,
      onImport,
      onManageCategories;
  final Color background;
  @override
  State<_OverviewData> createState() => _OverviewDataState();
}

class _OverviewDataState extends State<_OverviewData> {
  late final Future<MonthlyMoneySummary> _money;
  late final Future<WalletOverview> _wallet;
  late final Future<List<BudgetOverviewItem>> _categories;
  late final Future<List<UpcomingEvent>> _upcoming;

  @override
  void initState() {
    super.initState();
    final repo = widget.widget.repository;
    final id = widget.widget.space.id;
    _money = repo.getMonthlyMoneySummary(
      spaceId: id,
      periodMonth: widget.month,
    );
    _wallet = repo.getWalletOverview(spaceId: id);
    _categories = repo.getBudgetOverview(
      spaceId: id,
      periodMonth: widget.month,
    );
    _upcoming = repo.getUpcomingEvents(id, days: 30);
  }

  Widget _panel(
    String title,
    Widget child, {
    String? subtitle,
    String? action,
    VoidCallback? onAction,
  }) {
    final t = FolegoColorTokens.of(context);
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: t.superficie,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: t.borda),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (action != null)
                  TextButton(onPressed: onAction, child: Text(action)),
              ],
            ),
            if (subtitle != null)
              Text(
                subtitle,
                style: TextStyle(fontSize: 12, color: t.textoSecundario),
              ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }

  Widget _future<T>(Future<T> future, Widget Function(T) build) =>
      FutureBuilder<T>(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.hasError)
            return TextButton.icon(
              onPressed: widget.onRefresh,
              icon: const Icon(Icons.refresh),
              label: const Text('Não carregou. Tentar novamente'),
            );
          if (!snapshot.hasData)
            return const SizedBox(
              height: 100,
              child: Center(child: CircularProgressIndicator()),
            );
          return build(snapshot.data as T);
        },
      );

  Widget _amountRow(
    String label,
    num amount, {
    Color? color,
    String? detail,
    VoidCallback? onTap,
  }) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                if (detail != null)
                  Text(detail, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            Formatters.money(amount),
            style: TextStyle(fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    ),
  );

  Widget _monthSummary() {
    final t = FolegoColorTokens.of(context);
    return _panel(
      'Seu mês',
      _future(_money, (money) {
        final hidden = FinancialPrivacy.hidden.value;
        final base = money.realIncome.abs() + money.competenceExpenses.abs();
        final hero = Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: t.marcaHero,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'RESULTADO DO MÊS',
                style: TextStyle(
                  color: t.marcaHeroSobre,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FittedBox(
                  alignment: Alignment.centerLeft,
                  fit: BoxFit.scaleDown,
                  child: Text(
                    Formatters.money(money.economicResult),
                    style: TextStyle(
                      fontSize: 40,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -2,
                      color: t.marcaHeroSobre,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  height: 6,
                  child: hidden || base == 0
                      ? ColoredBox(
                          color: t.marcaHeroSobre.withValues(alpha: .25),
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (money.realIncome != 0)
                              Expanded(
                                flex: (1000 * money.realIncome.abs() / base)
                                    .round()
                                    .clamp(1, 1000)
                                    .toInt(),
                                child: ColoredBox(color: t.marcaHeroSobre),
                              ),
                            if (money.competenceExpenses != 0)
                              Expanded(
                                flex:
                                    (1000 *
                                            money.competenceExpenses.abs() /
                                            base)
                                        .round()
                                        .clamp(1, 1000)
                                        .toInt(),
                                child: ColoredBox(
                                  color: t.marcaHeroSobre.withValues(
                                    alpha: .32,
                                  ),
                                ),
                              ),
                          ],
                        ),
                ),
              ),
              const SizedBox(height: 9),
              Text(
                'Receitas menos despesas do período',
                style: TextStyle(
                  fontSize: 12,
                  color: t.marcaHeroSobre.withValues(alpha: .88),
                ),
              ),
            ],
          ),
        );
        final details = Column(
          children: [
            _amountRow(
              'Receitas',
              money.realIncome,
              color: t.folga,
              onTap: () => widget.onTransactions(types: const {'income'}),
            ),
            _amountRow(
              'Despesas por competência',
              money.competenceExpenses,
              color: t.estourado,
            ),
            const Divider(),
            _amountRow('Entradas no caixa', money.cashInflow),
            _amountRow('Saídas do caixa', money.cashOutflow),
            Text(
              'Faturas pagas e transferências não contam novamente como despesas.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        );
        return LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 580) {
              return Column(
                children: [hero, const SizedBox(height: 14), details],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 5, child: hero),
                const SizedBox(width: 24),
                Expanded(flex: 6, child: details),
              ],
            );
          },
        );
      }),
      action: 'Lançamentos',
      onAction: () => widget.onTransactions(),
    );
  }

  Widget _accounts() => _panel(
    'Contas',
    _future(
      _wallet,
      (wallet) => Column(
        children: [
          _amountRow('Saldo em dinheiro', wallet.summary.totalCash),
          if (wallet.summary.totalBenefit != 0)
            _amountRow('Saldo de benefícios', wallet.summary.totalBenefit),
          const Divider(),
          if (wallet.accounts.isEmpty)
            const Text('Cadastre sua primeira conta para começar.'),
          for (final account in wallet.accounts)
            _amountRow(
              account.name,
              account.balance,
              detail: account.isBenefit ? 'Benefício' : account.institution,
              onTap: () => widget.widget.onOpenWallet(0),
            ),
        ],
      ),
    ),
    subtitle: 'Saldos atuais informados no Fôlego',
    action: 'Gerenciar',
    onAction: () => widget.widget.onOpenWallet(0),
  );

  Widget _cards() => _panel(
    'Cartões de crédito',
    _future(
      _wallet,
      (wallet) => Column(
        children: [
          _amountRow('Total das faturas', wallet.summary.totalCardInvoice),
          const Divider(),
          if (wallet.cards.isEmpty) const Text('Nenhum cartão cadastrado.'),
          for (final card in wallet.cards) ...[
            _amountRow(
              card.name,
              card.invoiceBalance,
              detail: card.invoiceDueDate == null
                  ? 'Vencimento: dia ${card.dueDay}'
                  : 'Vence ${Formatters.fullDate.format(card.invoiceDueDate!)}',
              onTap: () => widget.widget.onOpenWallet(1),
            ),
            if (card.availableLimit != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Limite disponível: ${Formatters.money(card.availableLimit)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ],
      ),
    ),
    subtitle: 'Faturas atuais, não o mês do filtro',
    action: 'Gerenciar',
    onAction: () => widget.widget.onOpenWallet(1),
  );

  Widget _budget() {
    final t = FolegoColorTokens.of(context);
    return _panel(
      'Limites de gastos',
      _future(_categories, (all) {
        final list =
            all
                .where(
                  (item) => item.isParent && item.hasBudget && !item.isPending,
                )
                .toList()
              ..sort((a, b) => b.usageRatio.compareTo(a.usageRatio));
        if (list.isEmpty) return const Text('Defina um limite por categoria.');
        return Column(
          children: [
            for (final item in list.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: 15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.categoryName,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 7),
                    LinearProgressIndicator(
                      value: FinancialPrivacy.hidden.value
                          ? 0
                          : item.usageRatio.clamp(0.0, 1.0).toDouble(),
                      minHeight: 7,
                      borderRadius: BorderRadius.circular(5),
                      color: item.isOverBudget ? t.estourado : t.marca,
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${Formatters.money(item.actualAmount)} / ${Formatters.money(item.plannedAmount)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
          ],
        );
      }),
      action: 'Limites',
      onAction: widget.widget.onOpenLimits,
    );
  }

  Widget _categoriesPanel() {
    final t = FolegoColorTokens.of(context);
    return _panel(
      'Maiores gastos',
      _future(_categories, (all) {
        final list =
            all.where((item) => item.isParent && item.actualAmount > 0).toList()
              ..sort((a, b) => b.actualAmount.compareTo(a.actualAmount));
        if (list.isEmpty)
          return const Text('Sem gastos categorizados neste mês.');
        final total = list.fold<double>(
          0,
          (sum, item) => sum + item.actualAmount,
        );
        return Column(
          children: [
            for (final item in list.take(6)) ...[
              _amountRow(item.categoryName, item.actualAmount),
              LinearProgressIndicator(
                value: FinancialPrivacy.hidden.value
                    ? 0
                    : item.actualAmount / total,
                minHeight: 5,
                borderRadius: BorderRadius.circular(5),
                color: t.marca,
              ),
              const SizedBox(height: 9),
            ],
          ],
        );
      }),
      subtitle: 'Despesas por competência, sem dupla contagem',
      action: 'Relatórios',
      onAction: widget.onReports,
    );
  }

  Widget _bills() => _panel(
    'Contas a pagar e receber',
    _future(_upcoming, (events) {
      final pending = events.where((e) => e.isPending).toList()
        ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
      if (pending.isEmpty)
        return const Text('Não há vencimentos previstos nos próximos 30 dias.');
      return Column(
        children: [
          for (final event in pending.take(6))
            _amountRow(
              event.name,
              event.amount,
              detail:
                  '${Formatters.shortDate.format(event.dueDate)} · ${event.isIncome ? 'A receber' : 'A pagar'}',
              onTap: widget.onAgenda,
            ),
        ],
      );
    }),
    subtitle: 'Próximos 30 dias a partir de hoje',
    action: 'Agenda',
    onAction: widget.onAgenda,
  );

  @override
  Widget build(BuildContext context) {
    final t = FolegoColorTokens.of(context);
    return ColoredBox(
      color: widget.background,
      child: SafeArea(
        child: ValueListenableBuilder<bool>(
          valueListenable: FinancialPrivacy.hidden,
          builder: (context, hidden, _) => RefreshIndicator(
            onRefresh: () async => widget.onRefresh(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 32),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1140),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Visão geral',
                                style: Theme.of(context).textTheme.headlineSmall
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                            ),
                            IconButton(
                              tooltip: hidden
                                  ? 'Mostrar valores'
                                  : 'Ocultar valores',
                              onPressed: FinancialPrivacy.toggle,
                              icon: Icon(
                                hidden
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Atualizar dados',
                              onPressed: widget.onRefresh,
                              icon: const Icon(Icons.refresh_rounded),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(
                          'Seu dinheiro, mês a mês.',
                          style: TextStyle(color: t.textoSecundario),
                        ),
                        const SizedBox(height: 14),
                        Container(
                          decoration: BoxDecoration(
                            color: t.superficie,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: t.borda),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Mês anterior',
                                icon: const Icon(Icons.chevron_left),
                                onPressed: () => widget.onMove(-1),
                              ),
                              Text(
                                DateFormat(
                                  'MMMM yyyy',
                                  'pt_BR',
                                ).format(widget.month),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Próximo mês',
                                icon: const Icon(Icons.chevron_right),
                                onPressed: () => widget.onMove(1),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                              ),
                              onPressed: () => widget.onRegister('expense'),
                              icon: const Icon(Icons.add),
                              label: const Text('Nova despesa'),
                            ),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                              ),
                              onPressed: () => widget.onRegister('income'),
                              icon: const Icon(Icons.add),
                              label: const Text('Nova receita'),
                            ),
                            TextButton.icon(
                              onPressed: widget.onTransfer,
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 10,
                                ),
                              ),
                              icon: const Icon(Icons.swap_horiz_rounded),
                              label: const Text('Transferência'),
                            ),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 10,
                                ),
                              ),
                              onPressed: widget.onReports,
                              icon: const Icon(Icons.bar_chart_rounded),
                              label: const Text('Relatórios'),
                            ),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 10,
                                ),
                              ),
                              onPressed: widget.widget.onOpenLimits,
                              icon: const Icon(Icons.tune),
                              label: const Text('Limites'),
                            ),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 10,
                                ),
                              ),
                              onPressed: widget.onManageCategories,
                              icon: const Icon(Icons.category_outlined),
                              label: const Text('Categorias'),
                            ),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 10,
                                ),
                              ),
                              onPressed: widget.onImport,
                              icon: const Icon(Icons.file_upload_outlined),
                              label: const Text('Importar extrato'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        _monthSummary(),
                        const SizedBox(height: 14),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final columns = constraints.maxWidth >= 680 ? 2 : 1;
                            final width =
                                (constraints.maxWidth - (columns - 1) * 12) /
                                columns;
                            return Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                for (final panel in [
                                  _accounts(),
                                  _cards(),
                                  _bills(),
                                  _categoriesPanel(),
                                  _budget(),
                                ])
                                  SizedBox(width: width, child: panel),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        TextButton.icon(
                          onPressed: widget.onLegacy,
                          icon: const Icon(Icons.insights_outlined),
                          label: const Text('Abrir painel original Fôlego'),
                        ),
                      ],
                    ),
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

class _ManualTransferSheet extends StatefulWidget {
  const _ManualTransferSheet({required this.space, required this.repository});
  final FinancialSpace space;
  final FolegoRepository repository;
  @override
  State<_ManualTransferSheet> createState() => _ManualTransferSheetState();
}

class _ManualTransferSheetState extends State<_ManualTransferSheet> {
  final _amount = TextEditingController();
  final _description = TextEditingController();
  late Future<WalletOverview> _wallet;
  String? _from, _to, _error;
  DateTime _date = DateTime.now();
  bool _saving = false;
  // A retry after an unknown network result must not duplicate the transfer.
  final _id =
      'folego-transfer-${List.generate(16, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';

  @override
  void initState() {
    super.initState();
    _wallet = widget.repository.getWalletOverview(spaceId: widget.space.id);
  }

  Future<void> _save() async {
    if (_saving) return;
    final amount = Formatters.parseMoney(_amount.text);
    if (_from == null ||
        _to == null ||
        _from == _to ||
        !amount.isFinite ||
        amount <= 0) {
      setState(
        () => _error = 'Escolha contas diferentes e informe um valor positivo.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.registerTransfer(
        spaceId: widget.space.id,
        fromAccountId: _from!,
        toAccountId: _to!,
        amount: amount,
        description: _description.text.trim().isEmpty
            ? 'Transferência entre contas'
            : _description.text.trim(),
        occurredAt: _date,
        externalId: _id,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _error =
              'Não foi possível confirmar. Confira seus lançamentos ou tente novamente.';
        });
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      20,
      20,
      MediaQuery.viewInsetsOf(context).bottom + 20,
    ),
    child: SingleChildScrollView(
      child: FutureBuilder<WalletOverview>(
        future: _wallet,
        builder: (context, snapshot) {
          if (snapshot.hasError)
            return TextButton(
              onPressed: () => setState(
                () => _wallet = widget.repository.getWalletOverview(
                  spaceId: widget.space.id,
                ),
              ),
              child: const Text('Contas indisponíveis. Tentar de novo'),
            );
          if (!snapshot.hasData)
            return const SizedBox(
              height: 90,
              child: Center(child: CircularProgressIndicator()),
            );
          final accounts = snapshot.data!.paymentAccounts;
          if (accounts.length < 2)
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Cadastre pelo menos duas contas para fazer uma transferência.',
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Fechar'),
                ),
              ],
            );
          List<DropdownMenuItem<String>> choices(String? other) => [
            for (final account in accounts)
              if (account.id != other)
                DropdownMenuItem(
                  value: account.id,
                  child: Text(account.name, overflow: TextOverflow.ellipsis),
                ),
          ];
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Nova transferência',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 5),
              const Text(
                'Movimente dinheiro entre suas contas, sem gerar receita ou despesa.',
              ),
              const SizedBox(height: 18),
              DropdownButtonFormField<String>(
                initialValue: _from,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'De qual conta?'),
                items: choices(_to),
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _from = value),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _to,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Para qual conta?',
                ),
                items: choices(_from),
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _to = value),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _amount,
                enabled: !_saving,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'Valor (R\$)'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _description,
                enabled: !_saving,
                decoration: const InputDecoration(
                  labelText: 'Descrição (opcional)',
                ),
              ),
              TextButton.icon(
                icon: const Icon(Icons.calendar_month_outlined),
                label: Text(Formatters.fullDate.format(_date)),
                onPressed: _saving
                    ? null
                    : () async {
                        final selected = await showDatePicker(
                          context: context,
                          initialDate: _date,
                          firstDate: DateTime(1990),
                          lastDate: DateTime.now(),
                        );
                        if (selected != null && mounted)
                          setState(() => _date = selected);
                      },
              ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'Salvando…' : 'Salvar transferência'),
              ),
            ],
          );
        },
      ),
    ),
  );
}
