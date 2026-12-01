import {
  BadRequestException,
  Body,
  Controller,
  Delete,
  Get,
  Param,
  ParseUUIDPipe,
  Patch,
  Post,
  Query,
  UseGuards,
} from '@nestjs/common';
import { AuthenticatedUser } from '../auth/auth.types';
import { CurrentUser } from '../auth/current-user.decorator';
import { SupabaseAuthGuard } from '../auth/supabase-auth.guard';
import { throwIfSupabaseError } from '../common/supabase-error.util';
import { SupabaseService } from '../supabase/supabase.service';
import {
  CreateDebtDto,
  CreateDebtPaymentDto,
  ListDebtsQueryDto,
  UpdateDebtDto,
} from './dto/debt.dto';

@Controller('debts')
@UseGuards(SupabaseAuthGuard)
export class DebtsController {
  constructor(private readonly supabaseService: SupabaseService) {}

  @Get()
  async findAll(
    @CurrentUser() user: AuthenticatedUser,
    @Query() query: ListDebtsQueryDto,
  ) {
    const client = this.supabaseService.getUserClient(user.accessToken);
    const { data, error } = await client.rpc('get_debts_overview', {
      p_currency_code: query.currency_code ?? null,
    });

    throwIfSupabaseError(error);
    return data ?? [];
  }

  @Get(':id/payments')
  async findPayments(
    @CurrentUser() user: AuthenticatedUser,
    @Param('id', ParseUUIDPipe) id: string,
  ) {
    const client = this.supabaseService.getUserClient(user.accessToken);
    const { data, error } = await client
      .from('debt_payments')
      .select('id, debt_id, transaction_id, amount, paid_at, notes, created_at')
      .eq('debt_id', id)
      .order('paid_at', { ascending: false });

    throwIfSupabaseError(error);
    return data ?? [];
  }

  @Post()
  async create(
    @CurrentUser() user: AuthenticatedUser,
    @Body() dto: CreateDebtDto,
  ) {
    const numericTotal = Number(dto.total_amount);
    if (!Number.isFinite(numericTotal) || numericTotal <= 0) {
      throw new BadRequestException('El monto total de la deuda debe ser mayor a cero.');
    }

    const client = this.supabaseService.getUserClient(user.accessToken);
    const { data, error } = await client
      .from('debts')
      .insert({
        user_id: user.id,
        currency_id: dto.currency_id,
        name: dto.name.trim(),
        creditor: dto.creditor?.trim() || null,
        total_amount: dto.total_amount,
        installments_count: dto.installments_count ?? null,
        due_date: dto.due_date ?? null,
        notes: dto.notes?.trim() || null,
        status: 'active',
      })
      .select('*')
      .single();

    throwIfSupabaseError(error);
    return data;
  }

  @Patch(':id')
  async update(
    @CurrentUser() user: AuthenticatedUser,
    @Param('id', ParseUUIDPipe) id: string,
    @Body() dto: UpdateDebtDto,
  ) {
    const updates: Record<string, unknown> = {};
    if (dto.name !== undefined) updates.name = dto.name.trim();
    if (dto.creditor !== undefined) updates.creditor = dto.creditor?.trim() || null;
    if (dto.total_amount !== undefined) {
      const numericTotal = Number(dto.total_amount);
      if (!Number.isFinite(numericTotal) || numericTotal <= 0) {
        throw new BadRequestException('El monto total de la deuda debe ser mayor a cero.');
      }
      updates.total_amount = dto.total_amount;
    }
    if (dto.installments_count !== undefined) updates.installments_count = dto.installments_count;
    if (dto.due_date !== undefined) updates.due_date = dto.due_date;
    if (dto.notes !== undefined) updates.notes = dto.notes?.trim() || null;
    if (dto.status !== undefined) updates.status = dto.status;

    if (Object.keys(updates).length === 0) {
      throw new BadRequestException('Debes enviar al menos un campo para actualizar.');
    }

    const client = this.supabaseService.getUserClient(user.accessToken);
    const { data, error } = await client
      .from('debts')
      .update(updates)
      .eq('id', id)
      .select('*')
      .single();

    throwIfSupabaseError(error);
    return data;
  }

  @Delete(':id')
  async remove(
    @CurrentUser() user: AuthenticatedUser,
    @Param('id', ParseUUIDPipe) id: string,
  ) {
    const client = this.supabaseService.getUserClient(user.accessToken);
    const { error } = await client.from('debts').delete().eq('id', id);

    throwIfSupabaseError(error);
    return { deleted: true };
  }

  @Post(':id/payments')
  async addPayment(
    @CurrentUser() user: AuthenticatedUser,
    @Param('id', ParseUUIDPipe) debtId: string,
    @Body() dto: CreateDebtPaymentDto,
  ) {
    const numericAmount = Number(dto.amount);
    if (!Number.isFinite(numericAmount) || numericAmount <= 0) {
      throw new BadRequestException('El importe del pago debe ser mayor a cero.');
    }

    const client = this.supabaseService.getUserClient(user.accessToken);
    const paidAtIso = dto.paid_at ?? new Date().toISOString();
    let transactionId: string | null = null;

    // Si el usuario eligió descontar de una cuenta, registramos el gasto real en el ledger
    if (dto.account_id) {
      if (!dto.category_id || !dto.client_request_id) {
        throw new BadRequestException(
          'Para descontar de una cuenta debes indicar category_id y client_request_id.',
        );
      }

      const { data: debtRow, error: debtErr } = await client
        .from('debts')
        .select('name')
        .eq('id', debtId)
        .single();
      throwIfSupabaseError(debtErr);

      const debtName = (debtRow as { name?: string } | null)?.name ?? 'Deuda';
      const txDescription = dto.notes?.trim()
        ? `Pago deuda ${debtName}: ${dto.notes.trim()}`
        : `Pago deuda: ${debtName}`;

      const { data: txData, error: txErr } = await client.rpc('create_expense', {
        p_client_request_id: dto.client_request_id,
        p_account_id: dto.account_id,
        p_category_id: dto.category_id,
        p_amount: dto.amount,
        p_occurred_at: paidAtIso,
        p_description: txDescription,
      });
      throwIfSupabaseError(txErr);

      transactionId = (txData as { id?: string } | null)?.id ?? null;
    }

    const { data, error } = await client
      .from('debt_payments')
      .insert({
        user_id: user.id,
        debt_id: debtId,
        transaction_id: transactionId,
        amount: dto.amount,
        paid_at: paidAtIso,
        notes: dto.notes?.trim() || null,
      })
      .select('id, debt_id, transaction_id, amount, paid_at, notes, created_at')
      .single();

    throwIfSupabaseError(error);
    return data;
  }

  @Delete(':debtId/payments/:paymentId')
  async removePayment(
    @CurrentUser() user: AuthenticatedUser,
    @Param('debtId', ParseUUIDPipe) debtId: string,
    @Param('paymentId', ParseUUIDPipe) paymentId: string,
  ) {
    const client = this.supabaseService.getUserClient(user.accessToken);
    const { error } = await client
      .from('debt_payments')
      .delete()
      .eq('id', paymentId)
      .eq('debt_id', debtId);

    throwIfSupabaseError(error);
    return { deleted: true };
  }
}
