import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../../core/network/api_client.dart';
import '../../core/state/ledger_refresh_notifier.dart';
import '../../core/utils/app_feedback.dart';
import '../../core/utils/currency_formatter.dart';

const _uuid = Uuid();
final _txDateFormat = DateFormat('dd/MM/yyyy HH:mm');

String transactionDescriptionHintForType(String type) => switch (type) {
      'expense' => 'Ej.: Compra semanal en súper, almuerzo, combustible',
      'income' => 'Ej.: Cobro de salario, pago de cliente',
      'transfer' => 'Ej.: Retiro de cajero, pago de tarjeta o traspaso a ahorro',
      'adjustment' => 'Ej.: Ajuste por arqueo de efectivo',
      'refund' => 'Ej.: Reembolso parcial de compra',
      _ => 'Ej.: Detalle breve del movimiento',
    };

String transactionHelperForOperationType(String type) => switch (type) {
      'expense' => 'Dinero que sale (compras, pagos, transferencias a otras personas o gastos con tarjeta).',
      'income' => 'Dinero que entra (salario, ventas, cobros).',
      'transfer' => 'Mueve dinero entre tus propias cuentas o paga tu tarjeta de crédito. No cuenta como gasto.',
      'adjustment' => 'Corrige manualmente el saldo de una cuenta (ej. arqueo de efectivo).',
      _ => '',
    };

Future<DateTime?> pickTransactionDateTime(BuildContext ctx, DateTime current) async {
  final pickedDate = await showDatePicker(
    context: ctx,
    initialDate: current,
    firstDate: DateTime(2000),
    lastDate: DateTime(2100),
  );
  if (pickedDate == null || !ctx.mounted) return null;

  final pickedTime = await showTimePicker(
    context: ctx,
    initialTime: TimeOfDay.fromDateTime(current),
  );
  final time = pickedTime ?? TimeOfDay.fromDateTime(current);
  return DateTime(
    pickedDate.year,
    pickedDate.month,
    pickedDate.day,
    time.hour,
    time.minute,
  );
}

/// Abre el diálogo reutilizable para registrar una nueva operación financiera.
/// Retorna `true` si la operación fue registrada con éxito.
Future<bool> showCreateTransactionDialog({
  required BuildContext context,
  required ApiClient apiClient,
  LedgerRefreshNotifier? refreshNotifier,
  String initialType = 'expense',
}) async {
  var created = false;
  try {
    final results = await Future.wait([
      apiClient.get('/accounts'),
      apiClient.get('/categories'),
    ]);
    if (!context.mounted) return false;

    final accounts = List<Map<String, dynamic>>.from(results[0] as List)
        .where((a) => a['is_active'] == true)
        .toList();
    final categories = List<Map<String, dynamic>>.from(results[1] as List)
        .where((c) => c['is_active'] == true)
        .toList();

    if (accounts.isEmpty) {
      AppFeedback.showWarning(context, 'Primero crea una cuenta activa en la pestaña Cuentas.');
      return false;
    }

    String opType = initialType;
    String accountId = accounts.first['id'] as String;
    String? toAccountId = accounts.length > 1 ? accounts[1]['id'] as String : null;
    String? categoryId;
    DateTime occurredAt = DateTime.now();
    final amountController = TextEditingController();
    final descController = TextEditingController();
    String? dialogError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final matchingCategories = categories.where((c) => c['type'] == opType).toList();
          if ((opType == 'income' || opType == 'expense') &&
              (categoryId == null || !matchingCategories.any((c) => c['id'] == categoryId))) {
            categoryId = matchingCategories.isNotEmpty ? matchingCategories.first['id'] as String : null;
          }

          final sourceAccount = accounts.firstWhere(
            (a) => a['id'] == accountId,
            orElse: () => accounts.first,
          );
          final sourceCurrencyId = sourceAccount['currency_id'];
          final destinationAccounts = accounts
              .where((a) => a['id'] != accountId && a['currency_id'] == sourceCurrencyId)
              .toList();
          if (opType == 'transfer' &&
              (toAccountId == null || !destinationAccounts.any((a) => a['id'] == toAccountId))) {
            toAccountId = destinationAccounts.isNotEmpty ? destinationAccounts.first['id'] as String : null;
          }

          return AlertDialog(
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            title: const Text('Nueva operación'),
            content: SizedBox(
              width: double.maxFinite,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: opType,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Tipo'),
                        items: const [
                          DropdownMenuItem(value: 'expense', child: Text('Gasto', overflow: TextOverflow.ellipsis)),
                          DropdownMenuItem(value: 'income', child: Text('Ingreso', overflow: TextOverflow.ellipsis)),
                          DropdownMenuItem(
                            value: 'transfer',
                            child: Text('Transferencia entre mis cuentas', overflow: TextOverflow.ellipsis),
                          ),
                          DropdownMenuItem(value: 'adjustment', child: Text('Ajuste de saldo', overflow: TextOverflow.ellipsis)),
                        ],
                        onChanged: (v) => setDialogState(() {
                          opType = v ?? 'expense';
                          categoryId = null;
                          dialogError = null;
                        }),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        transactionHelperForOperationType(opType),
                        style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                              color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                            ),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: accountId,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: opType == 'transfer' ? 'Cuenta origen' : 'Cuenta',
                        ),
                        items: accounts
                            .map((a) => DropdownMenuItem(
                                  value: a['id'] as String,
                                  child: Text(a['name'] as String, overflow: TextOverflow.ellipsis),
                                ))
                            .toList(),
                        onChanged: (v) => setDialogState(() {
                          accountId = v!;
                          dialogError = null;
                        }),
                      ),
                      if (opType == 'transfer') ...[
                        const SizedBox(height: 12),
                        if (destinationAccounts.isEmpty)
                          Text(
                            'Necesitas otra cuenta activa en la misma moneda para transferir. Créala en la pestaña Cuentas.',
                            style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                                  color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                                ),
                          )
                        else
                          DropdownButtonFormField<String>(
                            key: ValueKey('create-dest-$accountId-$toAccountId'),
                            initialValue: toAccountId,
                            isExpanded: true,
                            decoration: const InputDecoration(labelText: 'Cuenta destino (propia)'),
                            items: destinationAccounts
                                .map((a) => DropdownMenuItem(
                                      value: a['id'] as String,
                                      child: Text(a['name'] as String, overflow: TextOverflow.ellipsis),
                                    ))
                                .toList(),
                            onChanged: (v) => setDialogState(() => toAccountId = v),
                          ),
                      ] else if (opType == 'income' || opType == 'expense') ...[
                        const SizedBox(height: 12),
                        if (matchingCategories.isEmpty)
                          const Text(
                            'No tienes categorías activas para este tipo. Créala primero en la pestaña Categorías.',
                          )
                        else
                          DropdownButtonFormField<String>(
                            initialValue: categoryId,
                            isExpanded: true,
                            decoration: const InputDecoration(labelText: 'Categoría'),
                            items: matchingCategories
                                .map((c) => DropdownMenuItem(
                                      value: c['id'] as String,
                                      child: Text(c['name'] as String, overflow: TextOverflow.ellipsis),
                                    ))
                                .toList(),
                            onChanged: (v) => setDialogState(() => categoryId = v),
                          ),
                      ],
                      const SizedBox(height: 12),
                      TextField(
                        controller: amountController,
                        keyboardType: opType == 'adjustment'
                            ? const TextInputType.numberWithOptions(decimal: true, signed: true)
                            : const TextInputType.numberWithOptions(decimal: true),
                        textInputAction: TextInputAction.done,
                        inputFormatters: [
                          ThousandsSeparatorInputFormatter(
                            allowNegative: opType == 'adjustment',
                            allowDecimal: true,
                          ),
                        ],
                        decoration: InputDecoration(
                          labelText: opType == 'adjustment' ? 'Importe (+ suma, - resta)' : 'Importe',
                          hintText: opType == 'adjustment' ? 'Ej.: 50.000 o -25.000' : 'Ej.: 150.000',
                        ),
                      ),
                      const SizedBox(height: 12),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.calendar_today_outlined),
                        title: const Text('Fecha y hora'),
                        subtitle: Text(_txDateFormat.format(occurredAt)),
                        onTap: () async {
                          final picked = await pickTransactionDateTime(ctx, occurredAt);
                          if (picked != null) setDialogState(() => occurredAt = picked);
                        },
                      ),
                      TextField(
                        controller: descController,
                        decoration: InputDecoration(
                          labelText: 'Descripción (opcional)',
                          hintText: transactionDescriptionHintForType(opType),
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
                  try {
                    final clientRequestId = _uuid.v4();
                    final occurredIso = occurredAt.toUtc().toIso8601String();
                    final amount = CurrencyFormatter.toApiDecimal(amountController.text);
                    final desc = descController.text.trim();

                    if (opType == 'transfer') {
                      if (toAccountId == null) {
                        setDialogState(
                          () => dialogError = 'Necesitas otra cuenta activa en la misma moneda para transferir.',
                        );
                        return;
                      }
                      await apiClient.post('/transactions/transfer', body: {
                        'client_request_id': clientRequestId,
                        'from_account_id': accountId,
                        'to_account_id': toAccountId,
                        'amount': amount,
                        'occurred_at': occurredIso,
                        if (desc.isNotEmpty) 'description': desc,
                      });
                    } else if (opType == 'adjustment') {
                      await apiClient.post('/transactions/adjustment', body: {
                        'client_request_id': clientRequestId,
                        'account_id': accountId,
                        'signed_amount': amount,
                        'occurred_at': occurredIso,
                        if (desc.isNotEmpty) 'description': desc,
                      });
                    } else {
                      await apiClient.post('/transactions/$opType', body: {
                        'client_request_id': clientRequestId,
                        'account_id': accountId,
                        'category_id': categoryId,
                        'amount': amount,
                        'occurred_at': occurredIso,
                        if (desc.isNotEmpty) 'description': desc,
                      });
                    }
                    created = true;
                    if (ctx.mounted) Navigator.pop(ctx);
                    refreshNotifier?.notifyDataChanged();
                    if (context.mounted) AppFeedback.showSuccess(context, 'Operación registrada.');
                  } catch (e) {
                    setDialogState(() => dialogError = AppFeedback.formatError(e));
                  }
                },
                child: const Text('Registrar'),
              ),
            ],
          );
        },
      ),
    );
  } catch (e) {
    if (context.mounted) {
      AppFeedback.showError(context, e);
    }
  }
  return created;
}
