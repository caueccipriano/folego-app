import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/account_item.dart';
import '../models/budget_overview_item.dart';
import '../models/category_item.dart';
import '../models/financial_space.dart';
import '../models/folego_snapshot.dart';
import '../models/sheet_sync_status.dart';
import '../models/sheet_reconciliation_audit.dart';
import '../models/monthly_money_summary.dart';
import '../models/spending_behavior.dart';
import '../models/projection_model.dart';
import '../models/onboarding_state.dart';
import '../models/recurring_item.dart';
import '../models/transaction_item.dart';
import '../models/transaction_page.dart';
import '../models/upcoming_events.dart';
import '../models/wallet_overview.dart';

class FolegoRepository {
  FolegoRepository(this._client);

  final SupabaseClient _client;


  /// Fetch one confirmed expense inside the selected space. This is used by
  /// transaction details, so the user does not need to open a monthly report
  /// just to read or change the expense behavior.
  Future<SpendingBehaviorEntry?> getSpendingBehaviorEntry({
    required String spaceId,
    required String eventId,
  }) async {
    final row = await _client
        .from('financial_events')
        .select(
          'id,description,amount,occurred_at,event_type,'
          'behavior_class,necessity_class,frequency_class',
        )
        .eq('space_id', spaceId)
        .eq('id', eventId)
        .eq('status', 'confirmed')
        .inFilter(
          'event_type',
          const ['expense', 'card_purchase', 'benefit_expense'],
        )
        .maybeSingle();
    return row == null ? null : SpendingBehaviorEntry.fromJson(row);
  }

  /// Confirmed expenses by purchase date, rather than card installment month.
  /// Excludes payment of the invoice, transfers and refunds to avoid counting
  /// them as additional purchases. A missing classification stays unknown.
  Future<List<SpendingBehaviorEntry>> getSpendingBehaviorEntries({
    required String spaceId,
    required DateTime periodMonth,
  }) async {
    const pageSize = 200;
    const maxRows = 12000;
    final start = DateTime(periodMonth.year, periodMonth.month);
    final end = DateTime(periodMonth.year, periodMonth.month + 1);
    final entries = <SpendingBehaviorEntry>[];

    for (var offset = 0; offset < maxRows; offset += pageSize) {
      final response = await _client
          .from('financial_events')
          .select(
            'id,description,amount,occurred_at,event_type,'
            'behavior_class,necessity_class,frequency_class',
          )
          .eq('space_id', spaceId)
          .eq('status', 'confirmed')
          .inFilter(
            'event_type',
            const ['expense', 'card_purchase', 'benefit_expense'],
          )
          .gte('occurred_at', start.toUtc().toIso8601String())
          .lt('occurred_at', end.toUtc().toIso8601String())
          .order('occurred_at', ascending: false)
          .order('id', ascending: false)
          .range(offset, offset + pageSize - 1);

      final rows = List<Map<String, dynamic>>.from(response);
      entries.addAll(rows.map(SpendingBehaviorEntry.fromJson));
      if (rows.length < pageSize) return entries;
    }
    // Never silently display an incomplete total.
    throw StateError('muitos lançamentos para resumir com segurança');
  }

  /// Confirmed income events in the exact SAME occurrence-date window as
  /// getSpendingBehaviorEntries. This is not a bank balance or future salary.
  /// Uses deterministic, complete pagination to avoid partial income totals.
  Future<double> getRegisteredIncomeForMonth({
    required String spaceId,
    required DateTime periodMonth,
  }) async {
    const pageSize = 200;
    const maxRows = 12000;
    final start = DateTime(periodMonth.year, periodMonth.month);
    final end = DateTime(periodMonth.year, periodMonth.month + 1);
    var sum = 0.0;

    for (var offset = 0; offset < maxRows; offset += pageSize) {
      final response = await _client
          .from('financial_events')
          .select('id,amount')
          .eq('space_id', spaceId)
          .eq('status', 'confirmed')
          .eq('event_type', 'income')
          .gte('occurred_at', start.toUtc().toIso8601String())
          .lt('occurred_at', end.toUtc().toIso8601String())
          .order('id', ascending: true)
          .range(offset, offset + pageSize - 1);
      final rows = List<Map<String, dynamic>>.from(response);
      for (final row in rows) {
        final raw = row['amount'];
        final amount = raw is num
            ? raw.toDouble()
            : double.tryParse(raw?.toString() ?? '');
        if (amount == null || !amount.isFinite || amount < 0) {
          throw const FormatException('Invalid registered income entry');
        }
        sum += amount;
      }
      if (rows.length < pageSize) return sum;
    }
    throw StateError('muitas receitas para totalizar com segurança');
  }

  /// Atomic behavior-only update. The server uses SELECT ... FOR UPDATE and
  /// compares the previous behavior under the row lock. If it has changed,
  /// fail closed rather than overwriting another device's decision.
  ///
  /// This RPC MUST be deployed on the target Supabase project before
  /// publishing the client; otherwise the app shows an error and writes nothing.
  Future<void> setSpendingBehavior({
    required String spaceId,
    required SpendingBehaviorEntry entry,
    required ExpenseBehavior behavior,
  }) async {
    if (entry.eventType != 'expense' &&
        entry.eventType != 'card_purchase' &&
        entry.eventType != 'benefit_expense') {
      throw StateError('este lançamento não permite classificação de gasto');
    }

    final expected = entry.behavior == ExpenseBehavior.unclassified
        ? null
        : entry.behavior.databaseValue;
    final next = behavior == ExpenseBehavior.unclassified
        ? null
        : behavior.databaseValue;

    try {
      await _client.rpc('set_event_behavior_class', params: {
        'p_space_id': spaceId,
        'p_event_id': entry.id,
        'p_expected_behavior_class': expected,
        'p_behavior_class': next,
      });
    } on PostgrestException catch (error) {
      if (error.message.contains('annotation_conflict')) {
        throw StateError('classificação alterada em outra sessão; recarregue');
      }
      rethrow;
    }
  }

  // ---------------------------------------------------------------------------
  // ESPAÇO / PERFIL
  // ---------------------------------------------------------------------------

  /// Reads only safe operational timestamps. Does not expose any integration
  /// secret or claim the spreadsheet is fully reconciled.
  Future<SheetSyncStatus> getSheetSyncStatus(String spaceId) async {
    final response = await _client.rpc(
      'get_folego_sheet_sync_status',
      params: {'p_space_id': spaceId},
    );
    return SheetSyncStatus.fromJson(Map<String, dynamic>.from(response as Map));
  }


  /// A bounded, read-only preview of sheet-linked records. The recent and
  /// pending queries are independent to avoid hiding old manual reviews.
  /// No sheet acknowledgment exists, so none of these rows is called "synced".
  Future<List<SheetAuditItem>> getSheetAuditItems(String spaceId) async {
    const columns = 'id,source,event_type,description,amount,occurred_at,'
        'category_id,metadata';
    final queries = await Future.wait<dynamic>([
      _client
          .from('financial_events')
          .select(columns)
          .eq('space_id', spaceId)
          // App-originated items are shown ONLY after a current-version ACK.
          .inFilter('source', const ['sheet-sync', 'app'])
          .eq('status', 'confirmed')
          .order('occurred_at', ascending: false)
          .limit(50),
      _client
          .from('financial_events')
          .select(columns)
          .eq('space_id', spaceId)
          .eq('source', 'sheet-sync')
          .eq('status', 'confirmed')
          .eq('metadata->>needs_classification', 'true')
          .order('occurred_at', ascending: false)
          .limit(100),
    ]);
    List<SheetAuditItem> parse(dynamic response) =>
        List<Map<String, dynamic>>.from(response as List)
            .map(SheetAuditItem.fromJson)
            .toList(growable: false);

    final recent = parse(queries[0]);
    final pending = parse(queries[1]);
    // Ask for acknowledgements BEFORE filtering app-originated events, or
    // genuine app→sheet receipts would be permanently invisible.
    final candidates = <String, SheetAuditItem>{};
    for (final event in recent.followedBy(pending)) {
      if (!event.hidden) candidates[event.id] = event;
    }
    if (candidates.isEmpty) return const [];

    // Member-scoped RPC exposes only current-version receipts and no tokens.
    // The sample is bounded to at most 50 recent + 100 pending IDs.
    final ackResponse = await _client.rpc(
      'get_folego_sheet_delivery_receipts',
      params: {
        'p_space_id': spaceId,
        'p_event_ids': candidates.keys.toList(growable: false),
      },
    );
    final ackDates = <String, DateTime>{};
    for (final raw in ackResponse as List<dynamic>) {
      final row = Map<String, dynamic>.from(raw as Map);
      final eventId = row['event_id'];
      final acknowledged = row['acknowledged_at'];
      if (eventId is! String || acknowledged is! String) continue;
      final parsed = DateTime.tryParse(acknowledged);
      if (parsed != null) ackDates[eventId] = parsed.toLocal();
    }
    Iterable<SheetAuditItem> withAcknowledgements(
      Iterable<SheetAuditItem> events,
    ) => events.map((event) {
      final date = ackDates[event.id];
      return date == null ? event : event.withSheetAppliedAt(date);
    });

    return mergeSheetAuditSamples(
      recent: withAcknowledgements(recent),
      pending: withAcknowledgements(pending),
    );
  }

  Future<FinancialSpace> getPrimarySpace() async {
    final response = await _client
        .from('financial_spaces')
        .select('id,name')
        // Archived spaces retain history but never become the active ledger.
        .not('name', 'like', 'Arquivo Fôlego — %')
        .order('created_at')
        .limit(1);

    final rows = List<Map<String, dynamic>>.from(response);

    if (rows.isEmpty) {
      throw StateError('Nenhum espaço financeiro foi encontrado.');
    }

    return FinancialSpace.fromJson(rows.first);
  }

  Future<String> getProfileName() async {
    final userId = _client.auth.currentUser?.id;

    if (userId == null) {
      return 'Você';
    }

    final response = await _client
        .from('profiles')
        .select('full_name')
        .eq('id', userId)
        .limit(1);

    final rows = List<Map<String, dynamic>>.from(response);

    final fullName = rows.isEmpty ? null : rows.first['full_name'] as String?;

    if (fullName == null || fullName.trim().isEmpty) {
      return 'Você';
    }

    return fullName.trim().split(RegExp(r'\s+')).first;
  }

  // ---------------------------------------------------------------------------
  // AGENDA FINANCEIRA
  // ---------------------------------------------------------------------------

  Future<List<UpcomingEvent>> getUpcomingEvents(
    String spaceId, {
    DateTime? from,
    int days = 30,
  }) async {
    final now = from ?? DateTime.now();

    final startDate = DateTime(now.year, now.month, now.day);

    final endDate = startDate.add(Duration(days: days - 1));

    final response = await _client.rpc(
      'get_upcoming_events',
      params: {
        'p_space_id': spaceId,
        'p_from': _date(startDate),
        'p_until': _date(endDate),
      },
    );

    final rows = response as List<dynamic>;

    return rows
        .map(
          (row) =>
              UpcomingEvent.fromJson(Map<String, dynamic>.from(row as Map)),
        )
        .toList();
  }

  // ---------------------------------------------------------------------------
  // TRANSAÇÕES
  // ---------------------------------------------------------------------------

  Future<List<TransactionItem>> getTransactions(String spaceId) async {
    var transactions = <TransactionItem>[];
    TransactionCursor? cursor;

    while (true) {
      final page = await getTransactionsPage(spaceId, cursor: cursor);

      transactions = mergeTransactionPages(
        existing: transactions,
        incoming: page.items,
      );

      if (!page.hasMore || page.nextCursor == null) {
        break;
      }

      cursor = page.nextCursor;
    }

    return transactions;
  }

  Future<TransactionPage> getTransactionsPage(
    String spaceId, {
    TransactionCursor? cursor,
    int pageSize = transactionPageSize,
  }) async {
    if (pageSize <= 0) {
      throw ArgumentError.value(pageSize, 'pageSize', 'Deve ser maior que zero.');
    }

    var query = _client
        .from('financial_events')
        .select('''
        id,
        event_type,
        description,
        amount,
        occurred_at,
        competence_date,
        category_id,
        status,
        source,
        category:categories(
          id,
          name,
          color_hex,
          parent_id
        ),
        financial_impacts(
          dimension,
          account_id,
          account:accounts(
            id,
            name
          )
        )
        ''')
        .eq('space_id', spaceId)
        .neq('status', 'ignored')
        .neq('status', 'cancelled');

    if (cursor != null) {
      final occurredAt = cursor.occurredAt.toUtc().toIso8601String();

      query = query.or(
        'occurred_at.lt.$occurredAt,and(occurred_at.eq.$occurredAt,id.lt.${cursor.id})',
      );
    }

    final response = await query
        .order('occurred_at', ascending: false)
        .order('id', ascending: false)
        .limit(pageSize + 1);

    final rows = List<Map<String, dynamic>>.from(response);
    final fetched = rows.map(TransactionItem.fromJson).toList();

    return TransactionPage.fromFetched(fetched, pageSize: pageSize);
  }

  Future<void> updateSimpleTransaction({
    required String spaceId,
    required String eventId,
    required String accountId,
    required num amount,
    required String description,
    required String? categoryId,
    required DateTime occurredAt,
  }) async {
    await _client.rpc(
      'update_simple_transaction',
      params: {
        'p_space_id': spaceId,
        'p_event_id': eventId,
        'p_account_id': accountId,
        'p_amount': amount,
        'p_description': description.trim(),
        'p_category_id': categoryId,
        'p_occurred_at': occurredAt.toIso8601String(),
        'p_competence_date': _date(occurredAt),
      },
    );
  }

  // ---------------------------------------------------------------------------
  // RECORRÊNCIAS
  // ---------------------------------------------------------------------------

  Future<List<RecurringItem>> listRecurringItems(String spaceId) async {
    final response = await _client
        .from('recurring_items')
        .select('''
          id,
          space_id,
          name,
          item_type,
          amount,
          frequency,
          day_of_month,
          weekday,
          month_of_year,
          category_id,
          account_id,
          card_id,
          starts_on,
          ends_on,
          certainty,
          active,
          monthly_days,
          monthly_last_day,
          category:categories(
            id,
            name,
            parent_id
          ),
          account:accounts(
            id,
            name
          )
          ''')
        .eq('space_id', spaceId)
        .order('active', ascending: false)
        .order('name', ascending: true);

    final rows = List<Map<String, dynamic>>.from(response);

    return rows.map(RecurringItem.fromJson).toList();
  }

  Future<String> createRecurringItem({
    required String spaceId,
    required String name,
    required String itemType,
    required num amount,
    required String frequency,
    String? accountId,
    String? cardId,
    String? categoryId,
    int? dayOfMonth,
    List<int>? monthlyDays,
    bool monthlyLastDay = false,
    int? weekday,
    int? monthOfYear,
    required DateTime startsOn,
    DateTime? endsOn,
    String certainty = 'confirmed',
  }) async {
    final normalizedMonthlyDays = _normalizeMonthlyDays(
      monthlyDays,
      fallbackDay: frequency == 'monthly' ? dayOfMonth : null,
    );

    _validateRecurring(
      name: name,
      itemType: itemType,
      amount: amount,
      frequency: frequency,
      accountId: accountId,
      cardId: cardId,
      dayOfMonth: dayOfMonth,
      monthlyDays: normalizedMonthlyDays,
      monthlyLastDay: monthlyLastDay,
      weekday: weekday,
      monthOfYear: monthOfYear,
      startsOn: startsOn,
      endsOn: endsOn,
    );

    final response = await _client
        .from('recurring_items')
        .insert({
          'space_id': spaceId,
          'name': name.trim(),
          'item_type': itemType,
          'amount': amount,
          'frequency': frequency,
          'category_id': categoryId,
          'account_id': accountId,
          'card_id': cardId,
          'day_of_month': frequency == 'monthly'
              ? (normalizedMonthlyDays.isEmpty
                    ? null
                    : normalizedMonthlyDays.first)
              : dayOfMonth,
          'monthly_days': frequency == 'monthly'
              ? normalizedMonthlyDays
              : <int>[],
          'monthly_last_day': frequency == 'monthly' ? monthlyLastDay : false,
          'weekday': weekday,
          'month_of_year': monthOfYear,
          'starts_on': _date(startsOn),
          'ends_on': endsOn == null ? null : _date(endsOn),
          'certainty': certainty,
          'active': true,
        })
        .select('id')
        .single();

    return response['id'] as String;
  }

  Future<void> updateRecurringItem({
    required String spaceId,
    required String itemId,
    required String name,
    required String itemType,
    required num amount,
    required String frequency,
    String? accountId,
    String? cardId,
    String? categoryId,
    int? dayOfMonth,
    List<int>? monthlyDays,
    bool monthlyLastDay = false,
    int? weekday,
    int? monthOfYear,
    required DateTime startsOn,
    DateTime? endsOn,
    String certainty = 'confirmed',
    required bool active,
  }) async {
    final normalizedMonthlyDays = _normalizeMonthlyDays(
      monthlyDays,
      fallbackDay: frequency == 'monthly' ? dayOfMonth : null,
    );

    _validateRecurring(
      name: name,
      itemType: itemType,
      amount: amount,
      frequency: frequency,
      accountId: accountId,
      cardId: cardId,
      dayOfMonth: dayOfMonth,
      monthlyDays: normalizedMonthlyDays,
      monthlyLastDay: monthlyLastDay,
      weekday: weekday,
      monthOfYear: monthOfYear,
      startsOn: startsOn,
      endsOn: endsOn,
    );

    await _client
        .from('recurring_items')
        .update({
          'name': name.trim(),
          'item_type': itemType,
          'amount': amount,
          'frequency': frequency,
          'category_id': categoryId,
          'account_id': accountId,
          'card_id': cardId,
          'day_of_month': frequency == 'monthly'
              ? (normalizedMonthlyDays.isEmpty
                    ? null
                    : normalizedMonthlyDays.first)
              : dayOfMonth,
          'monthly_days': frequency == 'monthly'
              ? normalizedMonthlyDays
              : <int>[],
          'monthly_last_day': frequency == 'monthly' ? monthlyLastDay : false,
          'weekday': weekday,
          'month_of_year': monthOfYear,
          'starts_on': _date(startsOn),
          'ends_on': endsOn == null ? null : _date(endsOn),
          'certainty': certainty,
          'active': active,
        })
        .eq('space_id', spaceId)
        .eq('id', itemId);
  }

  Future<void> setRecurringActive({
    required String spaceId,
    required String itemId,
    required bool active,
  }) async {
    await _client
        .from('recurring_items')
        .update({'active': active})
        .eq('id', itemId)
        .eq('space_id', spaceId);
  }

  Future<void> deleteRecurringItem({
    required String spaceId,
    required String itemId,
  }) async {
    await _client
        .from('recurring_items')
        .delete()
        .eq('id', itemId)
        .eq('space_id', spaceId);
  }

  Future<String> realizeRecurring({
    required String spaceId,
    required String itemId,
    required DateTime dueDate,
    num? amount,
  }) async {
    final params = <String, dynamic>{
      'p_space_id': spaceId,
      'p_item_id': itemId,
      'p_due_date': _date(dueDate),
    };

    if (amount != null) {
      params['p_amount'] = amount;
    }

    final data = await _client.rpc('realize_recurring', params: params);

    return data as String;
  }

  void _validateRecurring({
    required String name,
    required String itemType,
    required num amount,
    required String frequency,
    required String? accountId,
    required String? cardId,
    required int? dayOfMonth,
    required List<int> monthlyDays,
    required bool monthlyLastDay,
    required int? weekday,
    required int? monthOfYear,
    required DateTime startsOn,
    required DateTime? endsOn,
  }) {
    if (name.trim().isEmpty) {
      throw ArgumentError('Informe o nome da recorrência.');
    }

    if (itemType != 'expense' && itemType != 'income') {
      throw ArgumentError('Tipo de recorrência inválido.');
    }

    if (amount <= 0) {
      throw ArgumentError('O valor deve ser maior que zero.');
    }

    if (accountId == null && cardId == null) {
      throw ArgumentError('Selecione uma conta ou cartão.');
    }

    const validFrequencies = {'weekly', 'biweekly', 'monthly', 'yearly'};

    if (!validFrequencies.contains(frequency)) {
      throw ArgumentError('Frequência inválida.');
    }

    if (endsOn != null && endsOn.isBefore(startsOn)) {
      throw ArgumentError('A data final não pode ser anterior à inicial.');
    }

    if (frequency == 'weekly' || frequency == 'biweekly') {
      if (weekday == null || weekday < 0 || weekday > 6) {
        throw ArgumentError('Selecione um dia da semana.');
      }
    }

    if (frequency == 'monthly') {
      if (monthlyDays.isEmpty && !monthlyLastDay) {
        throw ArgumentError('Selecione pelo menos um dia do mês.');
      }

      for (final day in monthlyDays) {
        if (day < 1 || day > 31) {
          throw ArgumentError('O dia do mês deve estar entre 1 e 31.');
        }
      }
    }

    if (frequency == 'yearly') {
      if (dayOfMonth == null || dayOfMonth < 1 || dayOfMonth > 31) {
        throw ArgumentError('Informe um dia válido.');
      }

      if (monthOfYear == null || monthOfYear < 1 || monthOfYear > 12) {
        throw ArgumentError('Informe um mês válido.');
      }
    }
  }

  List<int> _normalizeMonthlyDays(List<int>? days, {int? fallbackDay}) {
    final normalized = <int>{
      ...?days,
      if ((days == null || days.isEmpty) && fallbackDay != null) fallbackDay,
    }.where((day) => day >= 1 && day <= 31).toList()..sort();

    return normalized;
  }

  // ---------------------------------------------------------------------------
  // HOME / ONBOARDING
  // ---------------------------------------------------------------------------

  Future<OnboardingState> getOnboardingState(String spaceId) async {
    final data = await _client.rpc(
      'get_onboarding_state',
      params: {'p_space_id': spaceId},
    );

    return OnboardingState.fromJson(_firstMap(data));
  }

  Future<FolegoSnapshot> getSnapshot(
    String spaceId, {
    DateTime? asOfDate,
  }) async {
    final params = <String, dynamic>{'p_space_id': spaceId};

    if (asOfDate != null) {
      params['p_as_of_date'] = _date(asOfDate);
    }

    final data = await _client.rpc('get_folego_snapshot', params: params);

    return FolegoSnapshot.fromJson(_firstMap(data));
  }


  Future<MonthlyMoneySummary> getMonthlyMoneySummary({
    required String spaceId,
    DateTime? periodMonth,
  }) async {
    final reference = periodMonth ?? DateTime.now();
    final month = DateTime(reference.year, reference.month);

    final data = await _client.rpc(
      'get_monthly_money_summary',
      params: {
        'p_space_id': spaceId,
        'p_period_month': _date(month),
      },
    );

    return MonthlyMoneySummary.fromJson(_firstMap(data));
  }


  Future<ProjectionResult> getProjection({
    required String spaceId,
    int horizonMonths = 12,
    List<ProjectionAdjustment> adjustments = const [],
    Set<String> disabledVariableIncomeKeys = const {},
  }) async {
    final data = await _client.rpc(
      'get_projection',
      params: {
        'p_space_id': spaceId,
        'p_horizon_months': horizonMonths,
        'p_adjustments': adjustments.map((item) => item.toJson()).toList(),
        'p_disabled_variable_income_keys':
            disabledVariableIncomeKeys.toList(growable: false),
      },
    );

    return ProjectionResult.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  Future<List<String>> addProjectionPlanningItems({
    required String spaceId,
    required List<ProjectionAdjustment> items,
  }) async {
    if (items.isEmpty) {
      throw ArgumentError('Adicione pelo menos um item ao planejamento.');
    }

    final data = await _client.rpc(
      'add_projection_planning_items',
      params: {
        'p_space_id': spaceId,
        'p_items': items.map((item) => item.toJson()).toList(),
      },
    );

    if (data is! List) return const [];
    return data.map((value) => value.toString()).toList(growable: false);
  }

  // ---------------------------------------------------------------------------
  // CONTAS
  // ---------------------------------------------------------------------------

  Future<List<AccountItem>> listAccounts(String spaceId) async {
    final response = await _client
        .from('accounts')
        .select('id,name')
        .eq('space_id', spaceId)
        .eq('active', true)
        .order('name', ascending: true);

    return List<Map<String, dynamic>>.from(
      response,
    ).map(AccountItem.fromJson).toList();
  }

  // ---------------------------------------------------------------------------
  // CATEGORIAS
  // ---------------------------------------------------------------------------

  Future<List<CategoryItem>> _listCategoryCatalog(
    String spaceId,
    String kind,
  ) async {
    final response = await _client.rpc(
      'get_category_catalog',
      params: {
        'p_space_id': spaceId,
        'p_kind': kind,
      },
    );

    return List<Map<String, dynamic>>.from(response as List)
        .map(CategoryItem.fromJson)
        .toList();
  }

  /// Taxonomia econômica ativa de despesas: categorias + subcategorias.
  Future<List<CategoryItem>> listExpenseCategories(String spaceId) {
    return _listCategoryCatalog(spaceId, 'expense');
  }

  Future<List<CategoryItem>> listExpenseParentCategories(String spaceId) async {
    final categories = await listExpenseCategories(spaceId);
    return categories.where((category) => category.isParent).toList();
  }

  Future<List<CategoryItem>> listExpenseSubcategories({
    required String spaceId,
    required String parentId,
  }) async {
    final categories = await listExpenseCategories(spaceId);
    return categories
        .where((category) => category.parentId == parentId)
        .toList();
  }

  /// Receitas econômicas ativas. O grupo interno Receitas nunca é selecionável.
  Future<List<CategoryItem>> listIncomeCategories(String spaceId) {
    return _listCategoryCatalog(spaceId, 'income');
  }

  /// Compatibilidade: para a UI, cada folha de receita é uma escolha final.
  Future<List<CategoryItem>> listIncomeParentCategories(String spaceId) {
    return listIncomeCategories(spaceId);
  }

  Future<List<CategoryItem>> listIncomeSubcategories({
    required String spaceId,
    required String parentId,
  }) async {
    final categories = await listIncomeCategories(spaceId);
    return categories.where((category) => category.parentId == parentId).toList();
  }

  // ---------------------------------------------------------------------------
  // ONBOARDING
  // ---------------------------------------------------------------------------

  Future<String> createOnboardingAccount({
    required String spaceId,
    required String name,
    required num openingBalance,
    required DateTime balanceDate,
    String? institution,
    String type = 'checking',
    bool availableForSpending = true,
  }) async {
    final data = await _client.rpc(
      'onboarding_create_account',
      params: {
        'p_space_id': spaceId,
        'p_name': name,
        'p_opening_balance': openingBalance,
        'p_balance_date': _date(balanceDate),
        'p_institution': institution,
        'p_type': type,
        'p_available_for_spending': availableForSpending,
      },
    );

    return data as String;
  }

  Future<String> configureIncome({
    required String spaceId,
    required String name,
    required num amount,
    required int dayOfMonth,
    required String accountId,
    required DateTime startsOn,
    String? categoryId,
  }) async {
    final data = await _client.rpc(
      'onboarding_configure_income',
      params: {
        'p_space_id': spaceId,
        'p_name': name,
        'p_amount': amount,
        'p_day_of_month': dayOfMonth,
        'p_account_id': accountId,
        'p_starts_on': _date(startsOn),
        'p_category_id': categoryId,
      },
    );

    return data as String;
  }

  Future<String> configureRecurringExpense({
    required String spaceId,
    required String name,
    required num amount,
    required int dayOfMonth,
    required String categoryId,
    required String accountId,
    required DateTime startsOn,
    String certainty = 'confirmed',
  }) async {
    final data = await _client.rpc(
      'onboarding_configure_recurring_expense',
      params: {
        'p_space_id': spaceId,
        'p_name': name,
        'p_amount': amount,
        'p_day_of_month': dayOfMonth,
        'p_category_id': categoryId,
        'p_account_id': accountId,
        'p_starts_on': _date(startsOn),
        'p_certainty': certainty,
      },
    );

    return data as String;
  }

  // ---------------------------------------------------------------------------
  // CARTEIRA
  // ---------------------------------------------------------------------------

  Future<WalletOverview> getWalletOverview({required String spaceId}) async {
    final data = await _client.rpc(
      'get_wallet_overview',
      params: {'p_space_id': spaceId},
    );

    return WalletOverview.fromJson(Map<String, dynamic>.from(data as Map));
  }


  Future<CardInvoiceSemantics> getCardInvoiceSemantics({
    required String spaceId,
    required String cardId,
  }) async {
    final data = await _client.rpc(
      'get_card_invoice_semantics',
      params: {
        'p_space_id': spaceId,
        'p_card_id': cardId,
      },
    );

    return CardInvoiceSemantics.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  Future<String> createCard({
    required String spaceId,
    required String name,
    required int closingDay,
    required int dueDay,
    required String paymentAccountId,
    String? issuer,
    String? brand,
    String? lastFour,
    num? personalLimit,
    num? issuerLimit,
    num currentInvoiceBalance = 0,
    DateTime? currentInvoiceDueDate,
  }) async {
    final data = await _client.rpc(
      'onboarding_create_card',
      params: {
        'p_space_id': spaceId,
        'p_name': name,
        'p_closing_day': closingDay,
        'p_due_day': dueDay,
        'p_payment_account_id': paymentAccountId,
        'p_issuer': issuer,
        'p_brand': brand,
        'p_last_four': lastFour,
        'p_personal_limit': personalLimit,
        'p_issuer_limit': issuerLimit,
        'p_current_invoice_balance': currentInvoiceBalance,
        'p_current_invoice_due_date': currentInvoiceDueDate == null
            ? null
            : _date(currentInvoiceDueDate),
      },
    );

    return data as String;
  }

  // ---------------------------------------------------------------------------
  // PLANEJAMENTO / ORÇAMENTO
  // ---------------------------------------------------------------------------

  Future<List<BudgetOverviewItem>> getBudgetOverview({
    required String spaceId,
    required DateTime periodMonth,
  }) async {
    final month = DateTime(periodMonth.year, periodMonth.month);

    final data = await _client.rpc(
      'get_budget_overview',
      params: {'p_space_id': spaceId, 'p_period_month': _date(month)},
    );

    final rows = data as List<dynamic>;

    return rows
        .map(
          (row) => BudgetOverviewItem.fromJson(
            Map<String, dynamic>.from(row as Map),
          ),
        )
        .toList();
  }

  Future<String> setBudgetItem({
    required String spaceId,
    required DateTime periodMonth,
    required String categoryId,
    required num plannedAmount,
    num warningThreshold = 0.70,
    num criticalThreshold = 0.90,
  }) async {
    final month = DateTime(periodMonth.year, periodMonth.month);

    final data = await _client.rpc(
      'onboarding_set_budget_item',
      params: {
        'p_space_id': spaceId,
        'p_period_month': _date(month),
        'p_category_id': categoryId,
        'p_planned_amount': plannedAmount,
        'p_warning_threshold': warningThreshold,
        'p_critical_threshold': criticalThreshold,
      },
    );

    return data as String;
  }

  Future<bool> completeOnboarding(String spaceId) async {
    final data = await _client.rpc(
      'onboarding_complete',
      params: {'p_space_id': spaceId},
    );

    return data as bool;
  }

  // ---------------------------------------------------------------------------
  // REGISTRO RÁPIDO
  // ---------------------------------------------------------------------------

  Future<String> registerExpense({
    required String spaceId,
    required String accountId,
    required num amount,
    required String description,
    String? categoryId,
    DateTime? occurredAt,
  }) async {
    final at = occurredAt ?? DateTime.now();

    final data = await _client.rpc(
      'register_expense',
      params: {
        'p_space_id': spaceId,
        'p_account_id': accountId,
        'p_amount': amount,
        'p_description': description,
        'p_category_id': categoryId,
        'p_occurred_at': at.toIso8601String(),
        'p_competence_date': _date(at),
        'p_source': 'app',
        'p_external_id': null,
      },
    );

    return data as String;
  }

  Future<String> registerIncome({
    required String spaceId,
    required String accountId,
    required num amount,
    required String description,
    String? categoryId,
    DateTime? occurredAt,
  }) async {
    final at = occurredAt ?? DateTime.now();

    final data = await _client.rpc(
      'register_income',
      params: {
        'p_space_id': spaceId,
        'p_account_id': accountId,
        'p_amount': amount,
        'p_description': description,
        'p_category_id': categoryId,
        'p_occurred_at': at.toIso8601String(),
        'p_competence_date': _date(at),
        'p_source': 'app',
        'p_external_id': null,
      },
    );

    return data as String;
  }

  /// Transfer between two different non-benefit accounts without recording
  /// revenue or expense. A caller-generated idempotency token guards retries.
  Future<String> registerTransfer({
    required String spaceId,
    required String fromAccountId,
    required String toAccountId,
    required num amount,
    required String description,
    required DateTime occurredAt,
    required String externalId,
  }) async {
    if (fromAccountId == toAccountId || !amount.isFinite || amount <= 0) {
      throw ArgumentError('Informe duas contas diferentes e um valor positivo.');
    }
    final data = await _client.rpc('register_transfer', params: {
      'p_space_id': spaceId,
      'p_from_account_id': fromAccountId,
      'p_to_account_id': toAccountId,
      'p_amount': amount,
      'p_description': description,
      'p_occurred_at': occurredAt.toIso8601String(),
      'p_source': 'manual',
      'p_external_id': externalId,
    });
    return data as String;
  }

  // ---------------------------------------------------------------------------
  // AUTENTICAÇÃO
  // ---------------------------------------------------------------------------

  Future<void> signOut() async {
    await _client.auth.signOut();
  }

  // ---------------------------------------------------------------------------
  // HELPERS
  // ---------------------------------------------------------------------------

  Map<String, dynamic> _firstMap(dynamic data) {
    if (data is List && data.isNotEmpty) {
      return Map<String, dynamic>.from(data.first as Map);
    }

    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }

    throw StateError('Resposta inesperada do Supabase.');
  }

  String _date(DateTime date) {
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }
  String? get commentsUserId => _client.auth.currentUser?.id;
  Stream<String?> get commentsSessionChanges =>
      _client.auth.onAuthStateChange.map((_) => commentsUserId).distinct();

  Future<Map<String, dynamic>?> getFinancialNote({required String spaceId,
      required String targetType, required String targetId}) async {
    if (commentsUserId == null) throw StateError('Sessão encerrada.');
    return await _client.from('financial_notes').select('id,content,revision')
      .eq('space_id', spaceId).eq('target_type', targetType)
      .eq('target_id', targetId).maybeSingle();
  }

  Future<Map<String, dynamic>> saveFinancialNote({required String spaceId,
      required String targetType, required String targetId, required String content,
      required int revision, required String userId}) async {
    if (commentsUserId != userId) throw StateError('Sessão alterada. Reabra o comentário.');
    final text = content.trim();
    if (text.isEmpty || text.length > 4000) {
      throw StateError('Escreva entre 1 e 4000 caracteres.');
    }
    try {
      if (revision == 0) {
        return await _client.from('financial_notes').insert({
          'space_id': spaceId, 'target_type': targetType, 'target_id': targetId,
          'content': text, 'last_source': 'app',
        }).select('id,content,revision').single();
      }
      final result = await _client.from('financial_notes').update({
        'content': text, 'last_source': 'app',
      }).eq('space_id', spaceId).eq('target_type', targetType)
        .eq('target_id', targetId).eq('revision', revision)
        .select('id,content,revision').maybeSingle();
      if (result == null) throw StateError('O comentário mudou. Recarregue a versão atual antes de salvar. Seu texto foi preservado.');
      return result;
    } on PostgrestException catch (error) {
      if (error.code == '23505') throw StateError('O comentário foi criado em outro lugar. Recarregue antes de salvar.');
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> listInvoiceNoteTargets({required String spaceId,
      required String cardId}) async {
    if (commentsUserId == null) throw StateError('Sessão encerrada.');
    return List<Map<String, dynamic>>.from(await _client
      .from('card_invoice_reconciliations').select('id,reference_month')
      .eq('space_id', spaceId).eq('card_id', cardId)
      .order('reference_month', ascending: false));
  }

}
