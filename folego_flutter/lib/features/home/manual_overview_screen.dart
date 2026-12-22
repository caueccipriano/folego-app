import 'dart:math';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/privacy/financial_privacy.dart';
import '../../core/realtime/realtime_invalidation.dart';
import '../../core/realtime/realtime_refresh_view.dart';
import '../../core/theme/app_color_tokens.dart';
import '../../core/preferences/app_preferences.dart';
import '../../core/theme/category_visuals.dart';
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
import 'quick_register_sheet.dart';

/// An overview for manual financial management. All figures come from the
/// existing authenticated financial-space RPCs, never from client estimates.
class ManualOverviewScreen extends StatefulWidget {
  const ManualOverviewScreen({
    super.key,
    required this.space,
    required this.repository,
    required this.onOpenWallet,
    required this.onOpenLimits,
    required this.onOpenReports,
    required this.onOpenAgenda,
  });

  final FinancialSpace space;
  final FolegoRepository repository;
  final ValueChanged<int> onOpenWallet;
  final VoidCallback onOpenLimits;
  final VoidCallback onOpenReports;
  final VoidCallback onOpenAgenda;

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
        manualOnly: true,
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
          manualOnly: true,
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
        onReports: widget.onOpenReports,
        onAgenda: widget.onOpenAgenda,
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
  final VoidCallback onReports, onAgenda, onImport, onManageCategories;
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w500,
                fontSize: 17,
              ),
            ),
            if (subtitle != null)
              Text(
                subtitle,
                style: TextStyle(fontSize: 12, color: t.textoSecundario),
              ),
            const SizedBox(height: 12),
            child,
            if (action != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: onAction, child: Text(action)),
              ),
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
    Widget amount(String label, num value, IconData icon, Color accent) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(label, style: const TextStyle(fontSize: 13)),
                ),
                const SizedBox(width: 5),
                Icon(icon, color: accent, size: 19),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  Formatters.money(value),
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: t.textoPrincipal,
                  ),
                ),
              ),
            ),
          ],
        );
    Widget action(String label, IconData icon, Color color, VoidCallback fn) =>
        Tooltip(
          message: label,
          child: OutlinedButton(
            onPressed: fn,
            style: OutlinedButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
              side: BorderSide(color: t.borda),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
        );
    final controls = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        action(
          'Nova despesa',
          Icons.remove_circle_outline,
          t.estourado,
          () => widget.onRegister('expense'),
        ),
        action(
          'Nova receita',
          Icons.add_circle_outline,
          t.marca,
          () => widget.onRegister('income'),
        ),
        action(
          'Nova transferência',
          Icons.swap_horiz,
          t.textoPrincipal,
          widget.onTransfer,
        ),
        action(
          'Importar extrato',
          Icons.file_upload_outlined,
          t.marca,
          widget.onImport,
        ),
      ],
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
      decoration: BoxDecoration(
        color: t.superficie,
        borderRadius: BorderRadius.circular(26),
      ),
      child: _future(
        _money,
        (money) => LayoutBuilder(
          builder: (context, constraints) {
            final metrics = Row(
              children: [
                action(
                  FinancialPrivacy.hidden.value
                      ? 'Mostrar saldos'
                      : 'Ocultar saldos',
                  FinancialPrivacy.hidden.value
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  t.textoPrincipal,
                  FinancialPrivacy.toggle,
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: amount(
                    'Receita mensal',
                    money.realIncome,
                    Icons.call_received,
                    t.marca,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: amount(
                    'Despesa mensal',
                    money.competenceExpenses,
                    Icons.call_made,
                    t.estourado,
                  ),
                ),
              ],
            );
            return constraints.maxWidth >= 720
                ? Row(
                    children: [
                      Expanded(child: metrics),
                      const SizedBox(width: 24),
                      controls,
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [metrics, const SizedBox(height: 18), controls],
                  );
          },
        ),
      ),
    );
  }

  Widget _accounts() => _panel(
    'Minhas contas',
    _future(
      _wallet,
      (wallet) => Column(
        children: [
          _amountRow('Saldo geral', wallet.summary.availableCash),
          const Divider(),
          if (wallet.paymentAccounts.isEmpty)
            const Text('Cadastre sua primeira conta para começar.'),
          for (final account in wallet.paymentAccounts.where(
            (a) => a.availableForSpending,
          ))
            _amountRow(
              account.name,
              account.balance,
              detail: 'Conta manual',
              onTap: () => widget.widget.onOpenWallet(0),
            ),
        ],
      ),
    ),
    action: 'Gerenciar contas',
    onAction: () => widget.widget.onOpenWallet(0),
  );

  Widget _cards() => _panel(
    'Meus cartões',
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
    action: 'Gerenciar cartões',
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

  Widget _categoryBadge(BudgetOverviewItem item) {
    final visual = CategoryVisuals.resolve(
      brightness: Theme.of(context).brightness,
      category: item.categoryName,
      colorHex: item.colorHex,
    );
    return CircleAvatar(
      radius: 16,
      backgroundColor: visual.color,
      child: Icon(visual.icon, size: 18, color: Colors.white),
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
              Row(
                children: [
                  _categoryBadge(item),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _amountRow(item.categoryName, item.actualAmount),
                  ),
                ],
              ),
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

  Widget _bills({required bool income}) => _panel(
    income ? 'Receitas a receber' : 'Despesas a pagar',
    _future(_upcoming, (events) {
      final pending =
          events.where((e) => e.isPending && e.isIncome == income).toList()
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
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: t.superficieAlta,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 12,
                            runSpacing: 2,
                            children: [
                              Text(
                                'Visão geral',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: t.textoPrincipal,
                                ),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Mês anterior',
                                    icon: const Icon(Icons.chevron_left),
                                    onPressed: () => widget.onMove(-1),
                                  ),
                                  Flexible(
                                    child: Text(
                                      DateFormat(
                                        'MMMM yyyy',
                                        'pt_BR',
                                      ).format(widget.month),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Próximo mês',
                                    icon: const Icon(Icons.chevron_right),
                                    onPressed: () => widget.onMove(1),
                                  ),
                                ],
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Switch(
                                    value:
                                        Theme.of(context).brightness ==
                                        Brightness.dark,
                                    onChanged: (_) =>
                                        AppPreferences.setThemeMode(
                                          Theme.of(context).brightness ==
                                                  Brightness.dark
                                              ? ThemeMode.light
                                              : ThemeMode.dark,
                                        ),
                                  ),
                                  const SizedBox(width: 5),
                                  const Text('Modo escuro'),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        _monthSummary(),
                        const SizedBox(height: 20),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final columns = constraints.maxWidth >= 680 ? 2 : 1;
                            final width =
                                (constraints.maxWidth - (columns - 1) * 20) /
                                columns;
                            return Wrap(
                              spacing: 20,
                              runSpacing: 20,
                              children: [
                                for (final panel in [
                                  _accounts(),
                                  _cards(),
                                  _bills(income: false),
                                  _categoriesPanel(),
                                  _bills(income: true),
                                  _budget(),
                                ])
                                  SizedBox(width: width, child: panel),
                              ],
                            );
                          },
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
