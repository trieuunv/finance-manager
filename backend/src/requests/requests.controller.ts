import {
  Body,
  Controller,
  Get,
  Header,
  Param,
  Post,
  Query,
  UseGuards,
} from '@nestjs/common';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import {
  CurrentUser,
  type AuthUser,
} from '../common/decorators/current-user.decorator';
import { CreateRequestDto, RequestsQueryDto } from './dto/request.dto';
import { RequestsService } from './requests.service';

@Controller('requests')
@UseGuards(JwtAuthGuard)
export class RequestsController {
  constructor(private readonly requests: RequestsService) {}
  @Post()
  @Header('Cache-Control', 'no-store')
  create(@CurrentUser() actor: AuthUser, @Body() dto: CreateRequestDto) {
    return this.requests.create(actor, dto);
  }
  @Get()
  @Header('Cache-Control', 'no-store')
  list(@CurrentUser() actor: AuthUser, @Query() query: RequestsQueryDto) {
    return this.requests.list(actor, query);
  }
  @Get(':id')
  @Header('Cache-Control', 'no-store')
  detail(@CurrentUser() actor: AuthUser, @Param('id') id: string) {
    return this.requests.detail(actor, id);
  }
}
