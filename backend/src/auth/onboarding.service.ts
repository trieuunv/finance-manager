import {
  ConflictException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { profileSelect } from './account.service';
import { OnboardingDto } from './dto/onboarding.dto';

@Injectable()
export class OnboardingService {
  constructor(private readonly prisma: PrismaService) {}

  complete(userId: string, dto?: OnboardingDto) {
    return this.prisma.$transaction(async (tx) => {
      // Serialize setup and retries, including concurrent requests from other devices.
      await tx.$queryRaw`SELECT id FROM users WHERE id = ${userId} FOR UPDATE`;
      const user = await tx.user.findUnique({
        where: { id: userId },
        select: profileSelect,
      });
      if (!user) throw new NotFoundException();
      if (user.onboardingCompleted) return user;
      if (dto) {
        const wallets = await tx.wallet.findMany({
          where: { userId },
          orderBy: { createdAt: 'asc' },
        });
        if (
          wallets.length > 1 ||
          (wallets[0] &&
            (Number(wallets[0].balance) !== 0 ||
              (await tx.transaction.count({ where: { userId } })) > 0))
        ) {
          throw new ConflictException(
            'Ví đã có dữ liệu. Bỏ qua hướng dẫn để giữ nguyên số dư.',
          );
        }
        if (wallets[0]) {
          // Wallet locks serialize with other first-wallet setup calls.
          await tx.$queryRaw`SELECT id FROM wallets WHERE id = ${wallets[0].id} FOR UPDATE`;
          const wallet = await tx.wallet.findUniqueOrThrow({
            where: { id: wallets[0].id },
          });
          if (
            Number(wallet.balance) !== 0 ||
            (await tx.transaction.count({ where: { userId } })) > 0
          ) {
            throw new ConflictException(
              'Ví đã có dữ liệu. Bỏ qua hướng dẫn để giữ nguyên số dư.',
            );
          }
          await tx.wallet.update({
            where: { id: wallet.id },
            data: {
              name: dto.walletName,
              currency: dto.baseCurrency,
              balance: dto.openingBalance,
            },
          });
        } else {
          await tx.wallet.create({
            data: {
              userId,
              name: dto.walletName,
              currency: dto.baseCurrency,
              balance: dto.openingBalance,
              type: 'CASH',
            },
          });
        }
      }
      return tx.user.update({
        where: { id: userId },
        data: {
          onboardingCompleted: true,
          ...(dto ? { baseCurrency: dto.baseCurrency } : {}),
        },
        select: profileSelect,
      });
    });
  }
}
