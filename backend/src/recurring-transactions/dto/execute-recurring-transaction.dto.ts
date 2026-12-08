import { IsDateString, Matches, IsInt, IsUUID, Min } from 'class-validator';
export class ExecuteRecurringTransactionDto {
  @IsUUID('4') requestId: string;
  @IsDateString({ strict: true })
  @Matches(/(?:Z|[+-]\d{2}:\d{2})$/)
  scheduledFor: string;
  @IsInt() @Min(1) version: number;
}
