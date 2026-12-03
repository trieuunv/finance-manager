import {
  Body,
  Controller,
  Delete,
  Get,
  Param,
  ParseUUIDPipe,
  Patch,
  Post,
  Put,
  UseGuards,
} from '@nestjs/common';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { CurrentUser } from '../common/decorators/current-user.decorator';
import {
  CreateGroupDto,
  CreateGroupExpenseDto,
  CreateSharedWalletDto,
  EditGroupExpenseDto,
  GroupAmountDto,
  InviteMemberDto,
  MemberRoleDto,
  SettleGroupDto,
  SharedBudgetDto,
  TransferGroupDto,
} from './dto/group.dto';
import { GroupsService } from './groups.service';

@Controller('groups')
@UseGuards(JwtAuthGuard)
export class GroupsController {
  constructor(private readonly groups: GroupsService) {}

  @Get()
  list(@CurrentUser('id') userId: string) {
    return this.groups.list(userId);
  }

  @Post()
  create(@CurrentUser('id') userId: string, @Body() dto: CreateGroupDto) {
    return this.groups.create(userId, dto);
  }

  @Get('invitations')
  invitations(@CurrentUser('id') userId: string) {
    return this.groups.invitations(userId);
  }

  @Post('invitations/:id/accept')
  accept(
    @CurrentUser('id') userId: string,
    @Param('id', ParseUUIDPipe) id: string,
  ) {
    return this.groups.respond(userId, id, true);
  }

  @Delete('invitations/:id')
  decline(
    @CurrentUser('id') userId: string,
    @Param('id', ParseUUIDPipe) id: string,
  ) {
    return this.groups.respond(userId, id, false);
  }

  @Get(':groupId')
  detail(
    @CurrentUser('id') userId: string,
    @Param('groupId', ParseUUIDPipe) groupId: string,
  ) {
    return this.groups.detail(userId, groupId);
  }

  @Delete(':groupId')
  removeGroup(
    @CurrentUser('id') userId: string,
    @Param('groupId', ParseUUIDPipe) groupId: string,
  ) {
    return this.groups.remove(userId, groupId);
  }

  @Get(':groupId/invitations')
  pending(
    @CurrentUser('id') userId: string,
    @Param('groupId', ParseUUIDPipe) groupId: string,
  ) {
    return this.groups.pending(userId, groupId);
  }

  @Post(':groupId/invitations')
  invite(
    @CurrentUser('id') userId: string,
    @Param('groupId', ParseUUIDPipe) groupId: string,
    @Body() dto: InviteMemberDto,
  ) {
    return this.groups.invite(userId, groupId, dto);
  }

  @Delete(':groupId/invitations/:id')
  revoke(
    @CurrentUser('id') userId: string,
    @Param('groupId', ParseUUIDPipe) groupId: string,
    @Param('id', ParseUUIDPipe) id: string,
  ) {
    return this.groups.revokeInvite(userId, groupId, id);
  }

  @Patch(':groupId/members/:id')
  role(
    @CurrentUser('id') userId: string,
    @Param('groupId', ParseUUIDPipe) groupId: string,
    @Param('id', ParseUUIDPipe) id: string,
    @Body() dto: MemberRoleDto,
  ) {
    return this.groups.role(userId, groupId, id, dto.role);
  }

  @Delete(':groupId/members/:id')
  remove(
    @CurrentUser('id') userId: string,
    @Param('groupId', ParseUUIDPipe) groupId: string,
    @Param('id', ParseUUIDPipe) id: string,
  ) {
    return this.groups.removeMember(userId, groupId, id);
  }

  @Post(':groupId/leave')
  leave(
    @CurrentUser('id') userId: string,
    @Param('groupId', ParseUUIDPipe) groupId: string,
  ) {
    return this.groups.removeMember(userId, groupId);
  }

  @Post(':groupId/transfer-ownership')
  transfer(
    @CurrentUser('id') userId: string,
    @Param('groupId', ParseUUIDPipe) groupId: string,
    @Body() dto: TransferGroupDto,
  ) {
    return this.groups.transfer(userId, groupId, dto.memberId);
  }

  @Post(':groupId/wallets')
  wallet(
    @CurrentUser('id') userId: string,
    @Param('groupId', ParseUUIDPipe) groupId: string,
    @Body() dto: CreateSharedWalletDto,
  ) {
    return this.groups.createWallet(userId, groupId, dto);
  }

  @Post(':groupId/wallets/:id/contributions')
  contribute(
    @CurrentUser('id') userId: string,
    @Param('groupId', ParseUUIDPipe) groupId: string,
    @Param('id', ParseUUIDPipe) id: string,
    @Body() dto: GroupAmountDto,
  ) {
    return this.groups.contribute(userId, groupId, id, dto);
  }

  @Put(':groupId/budget')
  budget(
    @CurrentUser('id') userId: string,
    @Param('groupId', ParseUUIDPipe) groupId: string,
    @Body() dto: SharedBudgetDto,
  ) {
    return this.groups.budget(userId, groupId, dto);
  }

  @Post(':groupId/expenses')
  expense(
    @CurrentUser('id') userId: string,
    @Param('groupId', ParseUUIDPipe) groupId: string,
    @Body() dto: CreateGroupExpenseDto,
  ) {
    return this.groups.expense(userId, groupId, dto);
  }

  @Patch(':groupId/expenses/:id')
  editExpense(
    @CurrentUser('id') userId: string,
    @Param('groupId', ParseUUIDPipe) groupId: string,
    @Param('id', ParseUUIDPipe) id: string,
    @Body() dto: EditGroupExpenseDto,
  ) {
    return this.groups.editExpense(userId, groupId, id, dto);
  }

  @Post(':groupId/settlements')
  settle(
    @CurrentUser('id') userId: string,
    @Param('groupId', ParseUUIDPipe) groupId: string,
    @Body() dto: SettleGroupDto,
  ) {
    return this.groups.settle(userId, groupId, dto);
  }
}
