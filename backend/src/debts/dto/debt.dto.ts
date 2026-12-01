import { Type } from 'class-transformer';
import {
  IsDateString,
  IsIn,
  IsInt,
  IsNotEmpty,
  IsNumberString,
  IsOptional,
  IsString,
  IsUUID,
  MaxLength,
  Min,
} from 'class-validator';

export class ListDebtsQueryDto {
  @IsOptional()
  @IsString()
  currency_code?: string;
}

export class CreateDebtDto {
  @IsUUID()
  currency_id!: string;

  @IsString()
  @IsNotEmpty()
  @MaxLength(120)
  name!: string;

  @IsOptional()
  @IsString()
  @MaxLength(120)
  creditor?: string;

  @IsNumberString()
  total_amount!: string;

  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  installments_count?: number;

  @IsOptional()
  @IsDateString()
  due_date?: string;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  notes?: string;
}

export class UpdateDebtDto {
  @IsOptional()
  @IsString()
  @IsNotEmpty()
  @MaxLength(120)
  name?: string;

  @IsOptional()
  @IsString()
  @MaxLength(120)
  creditor?: string | null;

  @IsOptional()
  @IsNumberString()
  total_amount?: string;

  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  installments_count?: number | null;

  @IsOptional()
  @IsDateString()
  due_date?: string | null;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  notes?: string | null;

  @IsOptional()
  @IsIn(['active', 'paid', 'cancelled'])
  status?: 'active' | 'paid' | 'cancelled';
}

export class CreateDebtPaymentDto {
  @IsNumberString()
  amount!: string;

  @IsOptional()
  @IsDateString()
  paid_at?: string;

  @IsOptional()
  @IsString()
  @MaxLength(300)
  notes?: string;

  // Opcional: si el usuario quiere descontar el pago de una cuenta real
  @IsOptional()
  @IsUUID()
  account_id?: string;

  @IsOptional()
  @IsUUID()
  category_id?: string;

  @IsOptional()
  @IsUUID()
  client_request_id?: string;
}
