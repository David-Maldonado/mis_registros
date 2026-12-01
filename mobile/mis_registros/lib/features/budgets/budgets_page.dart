import 'package:flutter/material.dart';
import '../../core/network/api_client.dart';
import '../../core/state/ledger_refresh_notifier.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/app_feedback.dart';
import '../../core/utils/category_icon_resolver.dart';
import '../../core/utils/currency_formatter.dart';

class BudgetsPage extends StatefulWidget {
  const BudgetsPage({
    super.key,
    required this.apiClient,
    required this.initialYear,
    required this.initialMonth,
    this.refreshNotifier,
  });

  final ApiClient apiClient;
  final int initialYear;
  final int initialMonth;
  final LedgerRefreshNotifier? refreshNotifier;

  @override
  State<BudgetsPage> createState() => _BudgetsPageState();
}

class _BudgetsPageState extends State<BudgetsPage> {
  static const _monthNames = [
    'Enero',
    'Febrero',
    'Marzo',
    'Abril',
    'Mayo',
    'Junio',
    'Julio',
    'Agosto',
    'Septiembre',
    'Octubre',
    'Noviembre',
    'Diciembre',
  ];

  late int _year;
  late int _month;
  bool _loading = true;
  String? _error;

  List<Map<String, dynamic>> _budgets = const [];
  List<Map<String, dynamic>> _expenseCategories = const [];
  Map<String, dynamic>? _pygCurrency;

  @override
  void initState() {
    super.initState();
    _year = widget.initialYear;
    _month = widget.initialMonth;
    widget.refreshNotifier?.addListener(_onExternalChange);
    _loadData();
  }

  @override
  void dispose() {
    widget.refreshNotifier?.removeListener(_onExternalChange);
    super.dispose();
  }

  void _onExternalChange() {
    if (mounted) _loadData();
  }

  Future<void> _loadData() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.apiClient.get(
          '/budgets/status',
          query: {'year': '$_year', 'month': '$_month', 'currency_code': 'PYG'},
        ),
        widget.apiClient.get('/categories'),
        widget.apiClient.get('/currencies'),
      ]);
      if (!mounted) return;

      final budgets = List<Map<String, dynamic>>.from(results[0] as List);
      final categories = List<Map<String, dynamic>>.from(results[1] as List)
          .where((c) => c['type'] == 'expense' && c['is_active'] == true)
          .toList();
      final currencies = List<Map<String, dynamic>>.from(results[2] as List);
      final pyg = currencies.cast<Map<String, dynamic>?>().firstWhere(
            (c) => c?['code'] == 'PYG',
            orElse: () => currencies.isNotEmpty ? currencies.first : null,
          );

      setState(() {
        _budgets = budgets;
        _expenseCategories = categories;
        _pygCurrency = pyg;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = AppFeedback.formatError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _fmtPyg(Object? value) {
    return CurrencyFormatter.format(
      amount: value ?? '0',
      symbol: 'Gs.',
      decimalPlaces: 0,
    );
  }

  void _changeMonth(int delta) {
    final target = DateTime(_year, _month + delta, 1);
    setState(() {
      _year = target.year;
      _month = target.month;
    });
    _loadData();
  }

  Future<void> _showBudgetDialog({Map<String, dynamic>? existing}) async {
    final isEditing = existing != null;

    if (!isEditing) {
      if (_pygCurrency == null) {
        AppFeedback.showError(context, 'No se encontró la moneda PYG.');
        return;
      }
      final usedCategoryIds = _budgets.map((b) => b['category_id']).toSet();
      final availableCategories = _expenseCategories
          .where((c) => !usedCategoryIds.contains(c['id']))
          .toList();

      if (availableCategories.isEmpty) {
        AppFeedback.showInfo(
          context,
          'Todas tus categorías de gasto ya tienen presupuesto. Toca una para editarla o crea una nueva categoría.',
        );
        return;
      }

      await _openBudgetModal(
        isEditing: false,
        availableCategories: availableCategories,
      );
      return;
    }

    await _openBudgetModal(
      isEditing: true,
      existing: existing,
      availableCategories: const [],
    );
  }

  Future<void> _openBudgetModal({
    required bool isEditing,
    Map<String, dynamic>? existing,
    required List<Map<String, dynamic>> availableCategories,
  }) async {
    String? selectedCategoryId =
        isEditing ? existing!['category_id'] as String : availableCategories.first['id'] as String;
    final limitController = TextEditingController(
      text: isEditing
          ? CurrencyFormatter.format(
              amount: existing!['monthly_limit'],
              symbol: '',
              decimalPlaces: 0,
            )
          : '',
    );
    bool isActive = existing?['is_active'] as bool? ?? true;
    String? dialogError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          title: Text(isEditing ? 'Editar presupuesto' : 'Nuevo presupuesto'),
          content: SizedBox(
            width: double.maxFinite,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (isEditing)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          backgroundColor: Theme.of(ctx).colorScheme.primary.withValues(alpha: 0.12),
                          child: Icon(
                            CategoryIconResolver.resolve(
                              existing!['category_name'] as String? ?? '',
                              type: 'expense',
                            ),
                            color: Theme.of(ctx).colorScheme.primary,
                            size: 20,
                          ),
                        ),
                        title: Text(
                          existing['category_name'] as String? ?? '',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: const Text('Aplica automáticamente cada mes'),
                      )
                    else
                      DropdownButtonFormField<String>(
                        initialValue: selectedCategoryId,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Categoría de gasto'),
                        items: availableCategories
                            .map(
                              (c) => DropdownMenuItem(
                                value: c['id'] as String,
                                child: Text(c['name'] as String, overflow: TextOverflow.ellipsis),
                              ),
                            )
                            .toList(),
                        onChanged: (v) => setDialogState(() => selectedCategoryId = v),
                      ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: limitController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      textInputAction: TextInputAction.done,
                      inputFormatters: [ThousandsSeparatorInputFormatter(allowDecimal: true)],
                      decoration: const InputDecoration(
                        labelText: 'Límite mensual (Gs.)',
                        hintText: 'Ej.: 1.500.000',
                        helperText: 'Te avisaremos al llegar al 80% y si superas el tope.',
                        helperMaxLines: 2,
                      ),
                    ),
                    if (isEditing) ...[
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Presupuesto activo'),
                        value: isActive,
                        onChanged: (v) => setDialogState(() => isActive = v),
                      ),
                    ],
                    if (dialogError != null) ...[
                      const SizedBox(height: 10),
                      Text(dialogError!, style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
                    ],
                  ],
                ),
              ),
            ),
          ),
          actions: [
            if (isEditing)
              TextButton(
                style: TextButton.styleFrom(foregroundColor: Theme.of(ctx).colorScheme.error),
                onPressed: () async {
                  try {
                    await widget.apiClient.delete('/budgets/${existing!['budget_id']}');
                    if (ctx.mounted) Navigator.pop(ctx);
                    widget.refreshNotifier?.notifyDataChanged();
                    await _loadData();
                    if (mounted) AppFeedback.showSuccess(context, 'Presupuesto eliminado.');
                  } catch (e) {
                    setDialogState(() => dialogError = AppFeedback.formatError(e));
                  }
                },
                child: const Text('Eliminar'),
              ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () async {
                final apiAmount = CurrencyFormatter.toApiDecimal(limitController.text);
                final numeric = double.tryParse(apiAmount) ?? 0;
                if (numeric <= 0) {
                  setDialogState(() => dialogError = 'Ingresa un límite mensual mayor a cero.');
                  return;
                }
                try {
                  if (isEditing) {
                    await widget.apiClient.patch('/budgets/${existing!['budget_id']}', body: {
                      'monthly_limit': apiAmount,
                      'is_active': isActive,
                    });
                  } else {
                    await widget.apiClient.post('/budgets', body: {
                      'category_id': selectedCategoryId,
                      'currency_id': _pygCurrency!['id'],
                      'monthly_limit': apiAmount,
                    });
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                  widget.refreshNotifier?.notifyDataChanged();
                  await _loadData();
                  if (mounted) {
                    AppFeedback.showSuccess(
                      context,
                      isEditing ? 'Presupuesto actualizado.' : 'Presupuesto creado.',
                    );
                  }
                } catch (e) {
                  setDialogState(() => dialogError = AppFeedback.formatError(e));
                }
              },
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<FinancialColors>()!;

    final activeBudgets = _budgets.where((b) => b['is_active'] == true).toList();
    var totalLimit = 0.0;
    var totalSpent = 0.0;
    for (final b in activeBudgets) {
      totalLimit += double.tryParse((b['monthly_limit'] ?? '0').toString()) ?? 0;
      totalSpent += double.tryParse((b['spent_amount'] ?? '0').toString()) ?? 0;
    }
    final totalPct = totalLimit > 0 ? (totalSpent / totalLimit) : 0.0;
    final totalColor = totalPct >= 1.0
        ? colors.expense
        : (totalPct >= 0.8 ? colors.warning : colors.income);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Presupuestos'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.tonalIcon(
              onPressed: () => _showBudgetDialog(),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Nuevo'),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadData,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Selector de mes
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left_rounded),
                  onPressed: () => _changeMonth(-1),
                ),
                Text(
                  '${_monthNames[_month - 1]} $_year',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right_rounded),
                  onPressed: () => _changeMonth(1),
                ),
              ],
            ),
            const SizedBox(height: 8),

            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                      const SizedBox(height: 8),
                      OutlinedButton(onPressed: _loadData, child: const Text('Reintentar')),
                    ],
                  ),
                ),
              )
            else if (_budgets.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      Icon(
                        Icons.track_changes_rounded,
                        size: 44,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Todavía no definiste presupuestos',
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Poné un tope mensual a tus categorías de gasto (ej. Supermercado o Combustible) para ver tu avance en tiempo real.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () => _showBudgetDialog(),
                        icon: const Icon(Icons.add),
                        label: const Text('Crear primer presupuesto'),
                      ),
                    ],
                  ),
                ),
              )
            else ...[
              if (activeBudgets.isNotEmpty) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Resumen presupuestado',
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${(totalPct * 100).round()}%',
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: totalColor,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '${_fmtPyg(totalSpent)} / ${_fmtPyg(totalLimit)}',
                            style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: totalPct.clamp(0.0, 1.0),
                            minHeight: 10,
                            color: totalColor,
                            backgroundColor: theme.colorScheme.surfaceContainerHighest,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],

              ..._budgets.map((b) {
                final isActive = b['is_active'] == true;
                final status = b['status'] as String? ?? 'ok';
                final pctNum = double.tryParse((b['percentage'] ?? '0').toString()) ?? 0;
                final remaining = double.tryParse((b['remaining_amount'] ?? '0').toString()) ?? 0;
                final catName = b['category_name'] as String? ?? 'Categoría';

                final statusColor = !isActive
                    ? colors.voided
                    : switch (status) {
                        'exceeded' => colors.expense,
                        'warning' => colors.warning,
                        _ => colors.income,
                      };

                final statusLabel = !isActive
                    ? 'Pausado'
                    : switch (status) {
                        'exceeded' => 'Excedido por ${_fmtPyg(remaining.abs())}',
                        'warning' => 'Quedan ${_fmtPyg(remaining)} (alerta)',
                        _ => 'Quedan ${_fmtPyg(remaining)}',
                      };

                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _showBudgetDialog(existing: b),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: statusColor.withValues(alpha: 0.12),
                                child: Icon(
                                  CategoryIconResolver.resolve(catName, type: 'expense'),
                                  color: statusColor,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      catName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w700,
                                        color: isActive ? null : colors.voided,
                                      ),
                                    ),
                                    Text(
                                      '${_fmtPyg(b['spent_amount'])} de ${_fmtPyg(b['monthly_limit'])}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: statusColor.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '${pctNum.round()}%',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: statusColor,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: (pctNum / 100.0).clamp(0.0, 1.0),
                              minHeight: 8,
                              color: statusColor,
                              backgroundColor: theme.colorScheme.surfaceContainerHighest,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            statusLabel,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: statusColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }
}
