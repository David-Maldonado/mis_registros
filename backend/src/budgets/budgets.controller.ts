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
  BudgetStatusQueryDto,
  CreateBudgetDto,
  UpdateBudgetDto,
} from './dto/budget.dto';

@Controller('budgets')
@UseGuards(SupabaseAuthGuard)
export class BudgetsController {
  constructor(private readonly supabaseService: SupabaseService) {}

  @Get('status')
  async getMonthlyStatus(
    @CurrentUser() user: AuthenticatedUser,
    @Query() query: BudgetStatusQueryDto,
  ) {
    const client = this.supabaseService.getUserClient(user.accessToken);
    const { data, error } = await client.rpc('get_monthly_budget_status', {
      p_year: query.year,
      p_month: query.month,
      p_currency_code: query.currency_code ?? 'PYG',
    });

    throwIfSupabaseError(error);
    return data ?? [];
  }

  @Post()
  async create(
    @CurrentUser() user: AuthenticatedUser,
    @Body() dto: CreateBudgetDto,
  ) {
    const numericLimit = Number(dto.monthly_limit);
    if (!Number.isFinite(numericLimit) || numericLimit <= 0) {
      throw new BadRequestException('El límite mensual debe ser mayor a cero.');
    }

    const client = this.supabaseService.getUserClient(user.accessToken);
    const { data, error } = await client
      .from('budgets')
      .insert({
        user_id: user.id,
        category_id: dto.category_id,
        currency_id: dto.currency_id,
        monthly_limit: dto.monthly_limit,
        is_active: true,
      })
      .select('id, category_id, currency_id, monthly_limit, is_active, created_at, updated_at')
      .single();

    throwIfSupabaseError(error);
    return data;
  }

  @Patch(':id')
  async update(
    @CurrentUser() user: AuthenticatedUser,
    @Param('id', ParseUUIDPipe) id: string,
    @Body() dto: UpdateBudgetDto,
  ) {
    const updates: Record<string, unknown> = {};
    if (dto.monthly_limit !== undefined) {
      const numericLimit = Number(dto.monthly_limit);
      if (!Number.isFinite(numericLimit) || numericLimit <= 0) {
        throw new BadRequestException('El límite mensual debe ser mayor a cero.');
      }
      updates.monthly_limit = dto.monthly_limit;
    }
    if (dto.is_active !== undefined) {
      updates.is_active = dto.is_active;
    }

    if (Object.keys(updates).length === 0) {
      throw new BadRequestException('Debes enviar al menos un campo para actualizar.');
    }

    const client = this.supabaseService.getUserClient(user.accessToken);
    const { data, error } = await client
      .from('budgets')
      .update(updates)
      .eq('id', id)
      .select('id, category_id, currency_id, monthly_limit, is_active, created_at, updated_at')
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
    const { error } = await client.from('budgets').delete().eq('id', id);

    throwIfSupabaseError(error);
    return { deleted: true };
  }
}
