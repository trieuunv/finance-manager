import {
  BadRequestException,
  ConflictException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { Prisma } from '@prisma/client';
import { PrismaService } from '../prisma/prisma.service';
import { AuthUser } from '../common/decorators/current-user.decorator';
import {
  adminTransaction,
  auditAdmin,
} from '../common/security/admin-transaction';
import { Permission } from '../common/security/permissions';
import {
  CreateRequestDto,
  RequestsQueryDto,
  UpdateRequestDto,
} from './dto/request.dto';

const summarySelect = {
  id: true,
  userId: true,
  type: true,
  subject: true,
  status: true,
  assignedToId: true,
  version: true,
  createdAt: true,
  updatedAt: true,
  closedAt: true,
} as const;
const detailSelect = {
  ...summarySelect,
  description: true,
  response: true,
} as const;
const terminal = (status: string) => ['RESOLVED', 'REJECTED'].includes(status);

@Injectable()
export class RequestsService {
  constructor(private readonly prisma: PrismaService) {}

  async create(actor: AuthUser, dto: CreateRequestDto) {
    return this.prisma.$transaction(async (tx) => {
      // Serialize intake per account so retries and open-request limits cannot race.
      await tx.$executeRaw`SELECT pg_advisory_xact_lock(hashtext(${`requests:${actor.id}`}))`;
      const existing = await tx.serviceRequest.findUnique({
        where: {
          userId_clientRequestId: {
            userId: actor.id,
            clientRequestId: dto.clientRequestId,
          },
        },
        select: detailSelect,
      });
      if (existing) {
        if (
          existing.type !== dto.type ||
          existing.subject !== dto.subject ||
          existing.description !== dto.description
        )
          throw new ConflictException(
            'Mã yêu cầu đã được dùng với nội dung khác',
          );
        return { success: true, data: existing };
      }
      if (dto.type !== 'SUPPORT' && !actor.emailVerified)
        throw new BadRequestException(
          'Xác minh email trước khi gửi yêu cầu dữ liệu cá nhân',
        );
      const open = await tx.serviceRequest.count({
        where: { userId: actor.id, status: { in: ['OPEN', 'IN_PROGRESS'] } },
      });
      if (open >= 10)
        throw new BadRequestException('Bạn đã có 10 yêu cầu đang chờ xử lý');
      const data = await tx.serviceRequest.create({
        data: { ...dto, userId: actor.id },
        select: detailSelect,
      });
      return { success: true, data };
    });
  }

  async list(actor: AuthUser, query: RequestsQueryDto, admin = false) {
    const where: Prisma.ServiceRequestWhereInput = {
      ...(!admin ? { userId: actor.id } : {}),
      ...(query.type ? { type: query.type } : {}),
      ...(query.status ? { status: query.status } : {}),
      ...(admin && query.assignment
        ? { assignedToId: query.assignment === 'mine' ? actor.id : null }
        : {}),
      ...(query.search
        ? {
            OR: [
              { subject: { contains: query.search, mode: 'insensitive' } },
              { id: query.search },
              ...(admin ? [{ userId: query.search }] : []),
            ],
          }
        : {}),
    };
    const [total, data] = await this.prisma.$transaction(
      [
        this.prisma.serviceRequest.count({ where }),
        this.prisma.serviceRequest.findMany({
          where,
          select: summarySelect,
          orderBy: [{ createdAt: 'desc' }, { id: 'desc' }],
          skip: (query.page - 1) * query.limit,
          take: query.limit,
        }),
      ],
      { isolationLevel: 'RepeatableRead' },
    );
    return {
      success: true,
      data,
      meta: {
        total,
        page: query.page,
        limit: query.limit,
        totalPages: Math.ceil(total / query.limit),
      },
    };
  }

  async detail(actor: AuthUser, id: string, admin = false) {
    const data = await this.prisma.serviceRequest.findFirst({
      where: { id, ...(!admin ? { userId: actor.id } : {}) },
      select: detailSelect,
    });
    if (!data) throw new NotFoundException('Không tìm thấy yêu cầu');
    return { success: true, data };
  }

  async update(actor: AuthUser, id: string, dto: UpdateRequestDto) {
    return adminTransaction(
      this.prisma,
      actor,
      Permission.RequestsManage,
      async (tx) => {
        const before = await tx.serviceRequest.findUnique({
          where: { id },
          select: detailSelect,
        });
        if (!before) throw new NotFoundException('Không tìm thấy yêu cầu');
        if (before.version !== dto.expectedVersion)
          throw new ConflictException(
            'Yêu cầu đã thay đổi. Tải lại dữ liệu trước khi tiếp tục.',
          );
        if (terminal(before.status) && dto.status !== 'IN_PROGRESS')
          throw new BadRequestException(
            'Mở lại yêu cầu trước khi cập nhật phản hồi',
          );
        if (terminal(dto.status) && !dto.response)
          throw new BadRequestException(
            'Nhập phản hồi cho người gửi trước khi đóng yêu cầu',
          );
        const assignedToId =
          dto.takeOwnership || (!before.assignedToId && dto.status !== 'OPEN')
            ? actor.id
            : before.assignedToId;
        const response = dto.response ?? before.response;
        if (
          before.status === dto.status &&
          before.assignedToId === assignedToId &&
          before.response === response
        )
          return { success: true, data: before };
        const updated = await tx.serviceRequest.updateMany({
          where: { id, version: dto.expectedVersion },
          data: {
            status: dto.status,
            response,
            assignedToId,
            closedAt: terminal(dto.status) ? new Date() : null,
            version: { increment: 1 },
          },
        });
        if (updated.count !== 1)
          throw new ConflictException(
            'Yêu cầu đã thay đổi. Tải lại dữ liệu trước khi tiếp tục.',
          );
        // Free-text request/response bodies stay out of permanent audit history.
        await auditAdmin(
          tx,
          actor,
          'SERVICE_REQUEST_UPDATED',
          'SERVICE_REQUEST',
          id,
          dto.reason,
          {
            status: before.status,
            assignedToId: before.assignedToId,
            version: before.version,
          },
          {
            status: dto.status,
            assignedToId,
            version: before.version + 1,
            responseUpdated: dto.response !== undefined,
          },
        );
        const data = await tx.serviceRequest.findUnique({
          where: { id },
          select: detailSelect,
        });
        return { success: true, data };
      },
    );
  }
}
