import { Type } from 'class-transformer';
import {
  IsBoolean,
  IsInt,
  IsNumberString,
  IsOptional,
  IsString,
  IsUUID,
  Max,
  Min,
} from 'class-validator';

export class BudgetStatusQueryDto {
  @Type(() => Number)
  @IsInt()
  @Min(1970)
  @Max(2100)
  year!: number;

  @Type(() => Number)
  @IsInt()
  @Min(1)
  @Max(12)
  month!: number;

  @IsOptional()
  @IsString()
  currency_code?: string;
}

export class CreateBudgetDto {
  @IsUUID()
  category_id!: string;

  @IsUUID()
  currency_id!: string;

  @IsNumberString()
  monthly_limit!: string;
}

export class UpdateBudgetDto {
  @IsOptional()
  @IsNumberString()
  monthly_limit?: string;

  @IsOptional()
  @IsBoolean()
  is_active?: boolean;
}
