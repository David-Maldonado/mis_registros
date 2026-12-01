import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../../core/network/api_client.dart';
import '../../core/state/ledger_refresh_notifier.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/app_feedback.dart';
import '../../core/utils/currency_formatter.dart';

class DebtsPage extends StatefulWidget {
  const DebtsPage({
    super.key,
    required this.apiClient,
    this.refreshNotifier,
  });

  final ApiClient apiClient;
  final LedgerRefreshNotifier? refreshNotifier;

  @override
  State<DebtsPage> createState() => _DebtsPageState();
}

class _DebtsPageState extends State<DebtsPage> {
  static const _uuid = Uuid();
  static final _dateFormat = DateFormat('dd/MM/yyyy');
  static final _dateTimeFormat = DateFormat('dd/MM/yyyy HH:mm');

  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _debts = const [];
  List<Map<String, dynamic>> _currencies = const [];

  @override
  void initState() {
    super.initState();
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
        widget.apiClient.get('/debts'),
        widget.apiClient.get('/currencies'),
      ]);
      if (!mounted) return;
      setState(() {
        _debts = List<Map<String, dynamic>>.from(results[0] as List);
        _currencies = List<Map<String, dynamic>>.from(results[1] as List);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = AppFeedback.formatError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _fmtAmount(Object? amount, Map<String, dynamic> debt) {
    final code = debt['currency_code'] as String? ?? 'PYG';
    final symbol = code == 'PYG' ? 'Gs.' : (debt['currency_symbol'] as String? ?? code);
    final decimals = (debt['currency_decimal_places'] as num?)?.toInt() ?? 0;
    return CurrencyFormatter.format(
      amount: amount ?? '0',
      symbol: symbol,
      decimalPlaces: decimals,
    );
  }

  Future<void> _showDebtFormDialog({Map<String, dynamic>? existing}) async {
    final isEditing = existing != null;
    if (!isEditing && _currencies.isEmpty) return;

    final decimals = (existing?['currency_decimal_places'] as num?)?.toInt() ?? 0;
    final nameController = TextEditingController(text: existing?['name'] as String? ?? '');
    final creditorController = TextEditingController(text: existing?['creditor'] as String? ?? '');
    final totalController = TextEditingController(
      text: isEditing
          ? CurrencyFormatter.format(
              amount: existing['total_amount'],
              symbol: '',
              decimalPlaces: decimals,
            )
          : '',
    );
    final installmentsController = TextEditingController(
      text: existing?['installments_count']?.toString() ?? '',
    );
    final notesController = TextEditingController(text: existing?['notes'] as String? ?? '');

    String selectedCurrencyId = existing?['currency_id'] as String? ??
        (_currencies.firstWhere(
          (c) => c['code'] == 'PYG',
          orElse: () => _currencies.first,
        )['id'] as String);
    DateTime? dueDate = existing?['due_date'] != null
        ? DateTime.tryParse(existing!['due_date'].toString())
        : null;
    String? dialogError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          title: Text(isEditing ? 'Editar deuda' : 'Nueva deuda'),
          content: SizedBox(
            width: double.maxFinite,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameController,
                      decoration: const InputDecoration(
                        labelText: 'Concepto / Nombre',
                        hintText: 'Ej.: Préstamo cooperativa, Cuota moto, Deuda con Juan',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: creditorController,
                      decoration: const InputDecoration(
                        labelText: 'Acreedor (opcional)',
                        hintText: 'Ej.: Banco Itaú, Cooperativa Universitaria, Juan',
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (!isEditing) ...[
                      DropdownButtonFormField<String>(
                        initialValue: selectedCurrencyId,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Moneda'),
                        items: _currencies
                            .map(
                              (c) => DropdownMenuItem(
                                value: c['id'] as String,
                                child: Text('${c['code']} (${c['symbol']})', overflow: TextOverflow.ellipsis),
                              ),
                            )
                            .toList(),
                        onChanged: (v) => setDialogState(() => selectedCurrencyId = v!),
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: totalController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [ThousandsSeparatorInputFormatter(allowDecimal: true)],
                      decoration: const InputDecoration(
                        labelText: 'Monto total de la deuda',
                        hintText: 'Ej.: 5.000.000',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: installmentsController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Cantidad de cuotas (opcional)',
                        hintText: 'Ej.: 12',
                      ),
                    ),
                    const SizedBox(height: 8),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.event_outlined),
                      title: const Text('Fecha de vencimiento (opcional)'),
                      subtitle: Text(dueDate == null ? 'Sin fecha definida' : _dateFormat.format(dueDate!)),
                      trailing: dueDate != null
                          ? IconButton(
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () => setDialogState(() => dueDate = null),
                            )
                          : null,
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: dueDate ?? DateTime.now(),
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) setDialogState(() => dueDate = picked);
                      },
                    ),
                    TextField(
                      controller: notesController,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Notas (opcional)',
                        hintText: 'Ej.: Cuota fija cada día 10',
                      ),
                    ),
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
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () async {
                final cleanName = nameController.text.trim();
                final apiTotal = CurrencyFormatter.toApiDecimal(totalController.text);
                final numericTotal = double.tryParse(apiTotal) ?? 0;
                final rawInst = installmentsController.text.trim();
                final installments = rawInst.isEmpty ? null : int.tryParse(rawInst);

                if (cleanName.isEmpty) {
                  setDialogState(() => dialogError = 'Ingresa un nombre para la deuda.');
                  return;
                }
                if (numericTotal <= 0) {
                  setDialogState(() => dialogError = 'Ingresa un monto total mayor a cero.');
                  return;
                }
                if (rawInst.isNotEmpty && (installments == null || installments < 1)) {
                  setDialogState(() => dialogError = 'La cantidad de cuotas debe ser un número entero mayor a 0.');
                  return;
                }

                final dueDateStr = dueDate == null
                    ? null
                    : DateFormat('yyyy-MM-dd').format(dueDate!);
                final creditor = creditorController.text.trim();
                final notes = notesController.text.trim();

                try {
                  if (isEditing) {
                    await widget.apiClient.patch('/debts/${existing['id']}', body: {
                      'name': cleanName,
                      'creditor': creditor.isEmpty ? null : creditor,
                      'total_amount': apiTotal,
                      'installments_count': installments,
                      'due_date': dueDateStr,
                      'notes': notes.isEmpty ? null : notes,
                    });
                  } else {
                    await widget.apiClient.post('/debts', body: {
                      'currency_id': selectedCurrencyId,
                      'name': cleanName,
                      if (creditor.isNotEmpty) 'creditor': creditor,
                      'total_amount': apiTotal,
                      'installments_count': ?installments,
                      'due_date': ?dueDateStr,
                      if (notes.isNotEmpty) 'notes': notes,
                    });
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                  widget.refreshNotifier?.notifyDataChanged();
                  await _loadData();
                  if (mounted) {
                    AppFeedback.showSuccess(
                      context,
                      isEditing ? 'Deuda actualizada.' : 'Deuda registrada.',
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

  Future<void> _showRegisterPaymentDialog(Map<String, dynamic> debt) async {
    try {
      final results = await Future.wait([
        widget.apiClient.get('/accounts'),
        widget.apiClient.get('/categories'),
      ]);
      if (!mounted) return;

      final debtCurrencyId = debt['currency_id'];
      final accounts = List<Map<String, dynamic>>.from(results[0] as List)
          .where((a) => a['is_active'] == true && a['currency_id'] == debtCurrencyId)
          .toList();
      final expenseCategories = List<Map<String, dynamic>>.from(results[1] as List)
          .where((c) => c['is_active'] == true && c['type'] == 'expense')
          .toList();

      final remaining = double.tryParse((debt['remaining_amount'] ?? '0').toString()) ?? 0;
      final total = double.tryParse((debt['total_amount'] ?? '0').toString()) ?? 0;
      final installments = (debt['installments_count'] as num?)?.toInt();
      final decimals = (debt['currency_decimal_places'] as num?)?.toInt() ?? 0;

      // Sugerir cuota aproximada si tiene cuotas, o saldo restante
      final suggested = (installments != null && installments > 0 && remaining > 0)
          ? (total / installments).clamp(0, remaining)
          : remaining;

      final amountController = TextEditingController(
        text: suggested > 0
            ? CurrencyFormatter.format(amount: suggested, symbol: '', decimalPlaces: decimals)
            : '',
      );
      final notesController = TextEditingController();

      bool deductFromAccount = accounts.isNotEmpty && expenseCategories.isNotEmpty;
      String? selectedAccountId = accounts.isNotEmpty ? accounts.first['id'] as String : null;
      String? selectedCategoryId =
          expenseCategories.isNotEmpty ? expenseCategories.first['id'] as String : null;
      DateTime paidAt = DateTime.now();
      String? dialogError;

      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            title: Text('Registrar pago — ${debt['name']}'),
            content: SizedBox(
              width: double.maxFinite,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: amountController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [ThousandsSeparatorInputFormatter(allowDecimal: true)],
                        decoration: InputDecoration(
                          labelText: 'Importe pagado',
                          hintText: 'Ej.: 450.000',
                          helperText: 'Saldo pendiente actual: ${_fmtAmount(remaining, debt)}',
                        ),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Descontar de una cuenta'),
                        subtitle: const Text(
                          'Registra también el gasto en tu cuenta y resumen mensual.',
                        ),
                        value: deductFromAccount,
                        onChanged: (accounts.isEmpty || expenseCategories.isEmpty)
                            ? null
                            : (v) => setDialogState(() => deductFromAccount = v),
                      ),
                      if (deductFromAccount) ...[
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String>(
                          initialValue: selectedAccountId,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Cuenta de pago'),
                          items: accounts
                              .map(
                                (a) => DropdownMenuItem(
                                  value: a['id'] as String,
                                  child: Text(a['name'] as String, overflow: TextOverflow.ellipsis),
                                ),
                              )
                              .toList(),
                          onChanged: (v) => setDialogState(() => selectedAccountId = v),
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          initialValue: selectedCategoryId,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Categoría de gasto'),
                          items: expenseCategories
                              .map(
                                (c) => DropdownMenuItem(
                                  value: c['id'] as String,
                                  child: Text(c['name'] as String, overflow: TextOverflow.ellipsis),
                                ),
                              )
                              .toList(),
                          onChanged: (v) => setDialogState(() => selectedCategoryId = v),
                        ),
                      ],
                      const SizedBox(height: 8),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.calendar_today_outlined),
                        title: const Text('Fecha del pago'),
                        subtitle: Text(_dateTimeFormat.format(paidAt)),
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: paidAt,
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100),
                          );
                          if (picked != null) {
                            setDialogState(
                              () => paidAt = DateTime(
                                picked.year,
                                picked.month,
                                picked.day,
                                paidAt.hour,
                                paidAt.minute,
                              ),
                            );
                          }
                        },
                      ),
                      TextField(
                        controller: notesController,
                        decoration: const InputDecoration(
                          labelText: 'Nota (opcional)',
                          hintText: 'Ej.: Cuota 3/12',
                        ),
                      ),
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
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
              FilledButton(
                onPressed: () async {
                  final apiAmount = CurrencyFormatter.toApiDecimal(amountController.text);
                  final numeric = double.tryParse(apiAmount) ?? 0;
                  if (numeric <= 0) {
                    setDialogState(() => dialogError = 'Ingresa un importe mayor a cero.');
                    return;
                  }
                  final notes = notesController.text.trim();
                  try {
                    await widget.apiClient.post('/debts/${debt['id']}/payments', body: {
                      'amount': apiAmount,
                      'paid_at': paidAt.toUtc().toIso8601String(),
                      if (notes.isNotEmpty) 'notes': notes,
                      if (deductFromAccount && selectedAccountId != null && selectedCategoryId != null) ...{
                        'account_id': selectedAccountId,
                        'category_id': selectedCategoryId,
                        'client_request_id': _uuid.v4(),
                      },
                    });
                    if (ctx.mounted) Navigator.pop(ctx);
                    widget.refreshNotifier?.notifyDataChanged();
                    await _loadData();
                    if (mounted) AppFeedback.showSuccess(context, 'Pago registrado correctamente.');
                  } catch (e) {
                    setDialogState(() => dialogError = AppFeedback.formatError(e));
                  }
                },
                child: const Text('Registrar pago'),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      if (mounted) AppFeedback.showError(context, e);
    }
  }

  Future<void> _showDebtDetail(Map<String, dynamic> debt) async {
    List<Map<String, dynamic>> payments = const [];
    try {
      final raw = await widget.apiClient.get('/debts/${debt['id']}/payments');
      payments = List<Map<String, dynamic>>.from(raw as List);
    } catch (_) {
      payments = const [];
    }
    if (!mounted) return;

    final isPaid = debt['status'] == 'paid';

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final colors = theme.extension<FinancialColors>()!;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        debt['name'] as String? ?? '',
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    Chip(
                      label: Text(isPaid ? 'Saldada' : 'Activa'),
                    ),
                  ],
                ),
                if ((debt['creditor'] as String?)?.isNotEmpty == true)
                  Text(
                    'Acreedor: ${debt['creditor']}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                const SizedBox(height: 12),
                Text(
                  'Pagado: ${_fmtAmount(debt['paid_amount'], debt)} de ${_fmtAmount(debt['total_amount'], debt)}',
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                Text(
                  'Pendiente: ${_fmtAmount(debt['remaining_amount'], debt)}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: isPaid ? colors.income : colors.expense,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if ((debt['notes'] as String?)?.isNotEmpty == true) ...[
                  const SizedBox(height: 8),
                  Text(debt['notes'] as String, style: theme.textTheme.bodySmall),
                ],
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (!isPaid)
                      FilledButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _showRegisterPaymentDialog(debt);
                        },
                        icon: const Icon(Icons.payments_outlined),
                        label: const Text('Registrar pago'),
                      ),
                    FilledButton.tonalIcon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _showDebtFormDialog(existing: debt);
                      },
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Editar'),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: theme.colorScheme.error),
                      onPressed: () async {
                        try {
                          await widget.apiClient.delete('/debts/${debt['id']}');
                          if (ctx.mounted) Navigator.pop(ctx);
                          widget.refreshNotifier?.notifyDataChanged();
                          await _loadData();
                          if (mounted) AppFeedback.showSuccess(context, 'Deuda eliminada.');
                        } catch (e) {
                          if (mounted) AppFeedback.showError(context, e);
                        }
                      },
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Eliminar'),
                    ),
                  ],
                ),
                const Divider(height: 28),
                Text(
                  'Historial de pagos (${payments.length})',
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                if (payments.isEmpty)
                  Text(
                    'Aún no registraste pagos para esta deuda.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  )
                else
                  ...payments.map((p) {
                    final parsed = DateTime.tryParse((p['paid_at'] ?? '').toString())?.toLocal();
                    final dateStr = parsed != null ? _dateTimeFormat.format(parsed) : '';
                    final hasTx = p['transaction_id'] != null;
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.check_circle_rounded,
                        color: colors.income,
                        size: 20,
                      ),
                      title: Text(
                        _fmtAmount(p['amount'], debt),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        [
                          if (dateStr.isNotEmpty) dateStr,
                          if ((p['notes'] as String?)?.isNotEmpty == true) p['notes'] as String,
                          if (hasTx) 'Descontado de cuenta',
                        ].join(' • '),
                      ),
                    );
                  }),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<FinancialColors>()!;

    final activeDebts = _debts.where((d) => d['status'] == 'active').toList();
    final paidDebts = _debts.where((d) => d['status'] == 'paid').toList();

    var totalPendingPyg = 0.0;
    for (final d in activeDebts) {
      if ((d['currency_code'] as String? ?? 'PYG') == 'PYG') {
        totalPendingPyg += double.tryParse((d['remaining_amount'] ?? '0').toString()) ?? 0;
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Deudas y pagos'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.tonalIcon(
              onPressed: () => _showDebtFormDialog(),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Nueva'),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadData,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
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
            else if (_debts.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      Icon(
                        Icons.request_quote_rounded,
                        size: 44,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'No tenés deudas registradas',
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Cargá préstamos, cuotas o deudas personales para llevar el control exacto de cuánto ya pagaste y cuánto te falta.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () => _showDebtFormDialog(),
                        icon: const Icon(Icons.add),
                        label: const Text('Registrar primera deuda'),
                      ),
                    ],
                  ),
                ),
              )
            else ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Pendiente total (PYG)',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          CurrencyFormatter.format(
                            amount: totalPendingPyg,
                            symbol: 'Gs.',
                            decimalPlaces: 0,
                          ),
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: totalPendingPyg > 0 ? colors.expense : colors.income,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${activeDebts.length} ${activeDebts.length == 1 ? 'activa' : 'activas'} • ${paidDebts.length} ${paidDebts.length == 1 ? 'saldada' : 'saldadas'}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              ..._debts.map((debt) {
                final isPaid = debt['status'] == 'paid';
                final pct = double.tryParse((debt['percentage'] ?? '0').toString()) ?? 0;
                final installments = (debt['installments_count'] as num?)?.toInt();
                final paymentsCount = (debt['payments_count'] as num?)?.toInt() ?? 0;
                final dueDate = debt['due_date'] != null
                    ? DateTime.tryParse(debt['due_date'].toString())
                    : null;
                final isOverdue = !isPaid &&
                    dueDate != null &&
                    dueDate.isBefore(DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day));

                final accent = isPaid ? colors.income : (isOverdue ? colors.expense : theme.colorScheme.primary);

                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _showDebtDetail(debt),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: accent.withValues(alpha: 0.12),
                                child: Icon(
                                  isPaid ? Icons.check_circle_rounded : Icons.request_quote_rounded,
                                  color: accent,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      debt['name'] as String? ?? '',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      [
                                        if ((debt['creditor'] as String?)?.isNotEmpty == true)
                                          debt['creditor'] as String,
                                        if (installments != null) '$paymentsCount/$installments cuotas',
                                        if (dueDate != null) 'Vence ${_dateFormat.format(dueDate)}',
                                      ].join(' • '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: isOverdue ? colors.expense : theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  isPaid ? 'Saldada' : '${pct.round()}%',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: accent,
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
                              value: (pct / 100.0).clamp(0.0, 1.0),
                              minHeight: 8,
                              color: accent,
                              backgroundColor: theme.colorScheme.surfaceContainerHighest,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  'Falta: ${_fmtAmount(debt['remaining_amount'], debt)}',
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: isPaid ? colors.income : null,
                                  ),
                                ),
                              ),
                              if (!isPaid)
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                  ),
                                  onPressed: () => _showRegisterPaymentDialog(debt),
                                  icon: const Icon(Icons.add_circle_outline, size: 16),
                                  label: const Text('Pagar'),
                                ),
                            ],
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
