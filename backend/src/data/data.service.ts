import { ADMIN_LOCK } from '../common/security/admin-transaction';
import {
  BadRequestException,
  Inject,
  Injectable,
  UnauthorizedException,
} from '@nestjs/common';
import { createHash, timingSafeEqual } from 'node:crypto';
import { join } from 'node:path';
import * as bcrypt from 'bcrypt';
import ExcelJS from 'exceljs';
import { PrismaService } from '../prisma/prisma.service';
import type { AccountService } from '../auth/account.service';
import { groupBalances } from '../groups/group-ledger';

const json = (value: unknown) => JSON.parse(JSON.stringify(value));
const hash = (value: string) =>
  createHash('sha256').update(value).digest('hex');
const csvCell = (value: unknown, text = false) => {
  let s =
    value == null
      ? ''
      : value instanceof Date
        ? value.toISOString()
        : String(value);
  if (text && /^[\s]*[=+@\-\t\r]/.test(s)) s = `'${s}`;
  return `"${s.replace(/"/g, '""')}"`;
};

@Injectable()
export class DataService {
  constructor(
    private readonly prisma: PrismaService,
    @Inject('AppleIdentityVerifier') private readonly accounts: AccountService,
  ) {}

  async exportTransactions(userId: string, q: any) {
    const where: any = { userId };
    if (q.startDate || q.endDate)
      where.transactionDate = {
        ...(q.startDate ? { gte: new Date(q.startDate) } : {}),
        ...(q.endDate
          ? {
              lt: new Date(
                new Date(q.endDate).getTime() +
                  (String(q.endDate).length === 10 ? 86400000 : 0),
              ),
            }
          : {}),
      };
    if (q.walletId)
      where.OR = [
        { walletId: q.walletId },
        { destinationWalletId: q.walletId },
      ];
    if (q.categoryId) where.categoryId = q.categoryId;
    if (q.type) where.type = q.type;
    const rows = await this.prisma.transaction.findMany({
      where,
      include: { wallet: true, destinationWallet: true, category: true },
      orderBy: { transactionDate: 'asc' },
    });
    const head = [
      'date',
      'type',
      'amount',
      'currency',
      'destinationAmount',
      'destinationCurrency',
      'wallet',
      'category',
      'note',
    ];
    const lines = rows.map((r) =>
      [
        r.transactionDate.toISOString(),
        r.type,
        r.amount.toString(),
        r.wallet.currency,
        r.destinationAmount?.toString() ?? '',
        r.destinationWallet?.currency ?? '',
        r.wallet.name,
        r.category?.name ?? '',
        r.note ?? '',
      ]
        .map((v, i) => csvCell(v, [1, 6, 7, 8].includes(i)))
        .join(','),
    );
    if (q.format === 'xlsx') {
      const workbook = new ExcelJS.Workbook();
      const sheet = workbook.addWorksheet('Transactions');
      sheet.addRow(head);
      rows.forEach((r) =>
        sheet.addRow([
          r.transactionDate,
          r.type,
          Number(r.amount),
          r.wallet.currency,
          r.destinationAmount ? Number(r.destinationAmount) : '',
          r.destinationWallet?.currency ?? '',
          r.wallet.name,
          r.category?.name ?? '',
          r.note ?? '',
        ]),
      );
      sheet.getRow(1).font = { bold: true };
      sheet.columns.forEach((c) => (c.width = 20));
      return {
        filename: 'transactions.xlsx',
        contentType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        content: Buffer.from(await workbook.xlsx.writeBuffer()).toString(
          'base64',
        ),
        encoding: 'base64',
      };
    }
    if (q.format === 'pdf') {
      const PDFDocument = (await import('pdfkit')).default;
      const doc = new PDFDocument({ size: 'A4', margin: 36 });
      const chunks: Buffer[] = [];
      doc.on('data', (chunk: Buffer) => chunks.push(chunk));
      const done = new Promise<Buffer>((resolve, reject) => {
        doc.on('end', () => resolve(Buffer.concat(chunks)));
        doc.on('error', reject);
      });
      doc
        .font(join(process.cwd(), 'assets', 'fonts', 'Inter-Regular.woff'))
        .fontSize(16)
        .text('Finance Manager - Transaction export');
      doc.moveDown();
      doc.fontSize(8);
      for (const r of rows)
        doc.text(
          `${r.transactionDate.toISOString()} | ${r.type} | ${r.amount.toString()} ${r.wallet.currency}${r.destinationWallet ? ` -> ${r.destinationAmount?.toString() ?? r.amount.toString()} ${r.destinationWallet.currency}` : ''} | ${r.wallet.name}${r.destinationWallet ? ` -> ${r.destinationWallet.name}` : ''} | ${r.category?.name ?? ''} | ${r.note ?? ''}`,
        );
      doc.end();
      return {
        filename: 'transactions.pdf',
        contentType: 'application/pdf',
        content: (await done).toString('base64'),
        encoding: 'base64',
      };
    }
    return {
      filename: 'transactions.csv',
      contentType: 'text/csv; charset=utf-8',
      content: '\uFEFF' + [head.join(','), ...lines].join('\r\n'),
    };
  }

  async backup(userId: string) {
    const user = await this.prisma.user.findUniqueOrThrow({
      where: { id: userId },
      select: {
        id: true,
        email: true,
        fullName: true,
        baseCurrency: true,
        avatarUrl: true,
        language: true,
        createdAt: true,
      },
    });
    const [
      wallets,
      categories,
      transactions,
      tags,
      budgets,
      savingsGoals,
      debtsLoans,
      recurringTransactions,
      splitBills,
      syncAuditLogs,
    ] = await Promise.all([
      this.prisma.wallet.findMany({ where: { userId } }),
      this.prisma.category.findMany({ where: { userId } }),
      this.prisma.transaction.findMany({
        where: { userId },
        include: { tags: true, receipts: true },
      }),
      this.prisma.tag.findMany({ where: { userId } }),
      this.prisma.budget.findMany({ where: { userId } }),
      this.prisma.savingsGoal.findMany({
        where: { userId },
        include: { contributions: true },
      }),
      this.prisma.debtLoan.findMany({
        where: { userId },
        include: { payments: true },
      }),
      this.prisma.recurringTransaction.findMany({
        where: { userId }, include: { executions: true },
      }),
      this.prisma.splitBill.findMany({
        where: { userId },
        include: { shares: true },
      }),
      this.prisma.syncAuditLog.findMany({ where: { userId } }),
    ]);
    const data = json({
      user,
      wallets,
      categories,
      transactions,
      tags,
      budgets,
      savingsGoals,
      debtsLoans,
      recurringTransactions,
      splitBills,
      syncAuditLogs,
    });
    return {
      format: 'finance-manager-backup',
      version: 1,
      createdAt: new Date().toISOString(),
      data,
      checksum: hash(JSON.stringify(data)),
    };
  }

  async restore(userId: string, body: any) {
    if (
      !body ||
      body.format !== 'finance-manager-backup' ||
      body.version !== 1 ||
      !body.data ||
      !['merge', 'replace'].includes(body.strategy)
    )
      throw new BadRequestException(
        'Backup hoặc chiến lược khôi phục không hợp lệ',
      );
    const expected = hash(JSON.stringify(body.data));
    if (
      typeof body.checksum !== 'string' ||
      body.checksum.length !== expected.length ||
      !timingSafeEqual(Buffer.from(body.checksum), Buffer.from(expected))
    )
      throw new BadRequestException('Checksum backup không hợp lệ');
    const d = body.data;
    const keys = [
      'wallets',
      'categories',
      'tags',
      'transactions',
      'budgets',
      'savingsGoals',
      'debtsLoans',
      'recurringTransactions',
      'splitBills',
      'syncAuditLogs',
    ];
    for (const k of keys)
      if (!Array.isArray(d[k]))
        throw new BadRequestException(`Backup thiếu danh sách ${k}`);
    await this.prisma.$transaction(
      async (tx) => {
        const ownershipChecks: [string, any[]][] = [
          ['wallet', d.wallets],
          ['category', d.categories],
          ['tag', d.tags],
          ['transaction', d.transactions],
          ['budget', d.budgets],
          ['savingsGoal', d.savingsGoals],
          ['debtLoan', d.debtsLoans],
          ['recurringTransaction', d.recurringTransactions],
          ['splitBill', d.splitBills],
          ['syncAuditLog', d.syncAuditLogs],
        ];
        for (const [model, rows] of ownershipChecks) {
          const ids = rows.map((x: any) => x.id).filter(Boolean);
          if (!ids.length) continue;
          const collisions = await (tx as any)[model].findMany({
            where: { id: { in: ids }, userId: { not: userId } },
            select: { id: true },
            take: 1,
          });
          if (collisions.length)
            throw new BadRequestException(
              'Backup chứa ID thuộc tài khoản khác',
            );
        }
        const currentIds = async (model: string, where: any) =>
          (
            await (tx as any)[model].findMany({ where, select: { id: true } })
          ).map((x: any) => x.id as string);
        const allowed = async (model: string, uploaded: any[], where: any) =>
          new Set<string>([
            ...uploaded.map((x: any) => x.id).filter(Boolean),
            ...(body.strategy === 'merge'
              ? await currentIds(model, where)
              : []),
          ]);
        const wallets = await allowed('wallet', d.wallets, { userId });
        const categories = new Set<string>([
          ...(await allowed('category', d.categories, { userId })),
          ...(await currentIds('category', { userId: null })),
        ]);
        const tags = await allowed('tag', d.tags, { userId });
        const goals = await allowed('savingsGoal', d.savingsGoals, { userId });
        const debts = await allowed('debtLoan', d.debtsLoans, { userId });
        const recurring = await allowed('recurringTransaction', d.recurringTransactions, { userId });
        const bills = await allowed('splitBill', d.splitBills, { userId });
        const transactions = await allowed('transaction', d.transactions, {
          userId,
        });
        const ensureRefs = (
          values: string[],
          allowedIds: Set<string>,
          label: string,
        ) => {
          if (values.some((id) => id && !allowedIds.has(id)))
            throw new BadRequestException(
              `Backup tham chiếu ${label} không thuộc tài khoản`,
            );
        };
        ensureRefs(
          d.categories.map((x: any) => x.parentId).filter(Boolean),
          categories,
          'danh mục cha',
        );
        ensureRefs(
          d.transactions
            .flatMap((x: any) => [x.walletId, x.destinationWalletId])
            .filter(Boolean),
          wallets,
          'ví giao dịch',
        );
        ensureRefs(
          d.transactions.map((x: any) => x.categoryId).filter(Boolean),
          categories,
          'danh mục',
        );
        ensureRefs(
          d.transactions
            .flatMap((x: any) => x.tags ?? [])
            .map((x: any) => x.tagId),
          tags,
          'thẻ giao dịch',
        );
        ensureRefs(
          d.transactions
            .flatMap((x: any) => x.receipts ?? [])
            .map((x: any) => x.transactionId),
          transactions,
          'biên lai',
        );
        ensureRefs(
          d.budgets.map((x: any) => x.categoryId),
          categories,
          'danh mục ngân sách',
        );
        ensureRefs(
          d.savingsGoals
            .flatMap((x: any) => x.contributions ?? [])
            .map((x: any) => x.walletId),
          wallets,
          'ví đóng góp',
        );
        ensureRefs(
          d.debtsLoans.map((x: any) => x.initialWalletId).filter(Boolean),
          wallets,
          'ví giải ngân khoản nợ',
        );
        ensureRefs(
          d.debtsLoans
            .flatMap((x: any) => x.payments ?? [])
            .map((x: any) => x.walletId),
          wallets,
          'ví thanh toán nợ',
        );
        ensureRefs(
          d.recurringTransactions.map((x: any) => x.walletId),
          wallets,
          'ví định kỳ',
        );
        ensureRefs(
          d.recurringTransactions.map((x: any) => x.categoryId),
          categories,
          'danh mục định kỳ',
        );
        ensureRefs(
          d.splitBills.map((x: any) => x.walletId).filter(Boolean),
          wallets,
          'ví hóa đơn',
        );
        ensureRefs(
          d.savingsGoals
            .flatMap((x: any) => x.contributions ?? [])
            .map((x: any) => x.savingsGoalId),
          goals,
          'mục tiêu',
        );
        ensureRefs(
          d.debtsLoans
            .flatMap((x: any) => x.payments ?? [])
            .map((x: any) => x.debtLoanId),
          debts,
          'khoản nợ',
        );
        ensureRefs(
          d.splitBills
            .flatMap((x: any) => x.shares ?? [])
            .map((x: any) => x.splitBillId),
          bills,
          'hóa đơn chia',
        );
        const nestedChecks: [string, string[], any][] = [
          [
            'recurringExecution',
            d.recurringTransactions.flatMap((x: any) => x.executions ?? []).map((x: any) => x.id),
            { recurringTransaction: { userId: { not: userId } } },
          ],
          [
            'receiptAttachment',
            d.transactions
              .flatMap((x: any) => x.receipts ?? [])
              .map((x: any) => x.id),
            { transaction: { userId: { not: userId } } },
          ],
          [
            'savingsGoalContribution',
            d.savingsGoals
              .flatMap((x: any) => x.contributions ?? [])
              .map((x: any) => x.id),
            { savingsGoal: { userId: { not: userId } } },
          ],
          [
            'debtPayment',
            d.debtsLoans
              .flatMap((x: any) => x.payments ?? [])
              .map((x: any) => x.id),
            { debtLoan: { userId: { not: userId } } },
          ],
          [
            'splitShare',
            d.splitBills
              .flatMap((x: any) => x.shares ?? [])
              .map((x: any) => x.id),
            { splitBill: { userId: { not: userId } } },
          ],
        ];
        for (const [model, ids, scope] of nestedChecks)
          if (
            ids.length &&
            (
              await (tx as any)[model].findMany({
                where: { id: { in: ids }, ...scope },
                select: { id: true },
                take: 1,
              })
            ).length
          )
            throw new BadRequestException(
              'Backup chứa bản ghi con thuộc tài khoản khác',
            );
        if (body.strategy === 'replace')
          await this.deleteUserRecords(tx, userId);
        if (d.user)
          await tx.user.update({
            where: { id: userId },
            data: {
              fullName: d.user.fullName,
              baseCurrency: d.user.baseCurrency,
              avatarUrl: d.user.avatarUrl,
              language: d.user.language,
            },
          });
        // Restore parent rows before children; userId is always overwritten with the authenticated identity.
        for (const x of d.categories)
          await tx.category.upsert({
            where: { id: x.id },
            create: { ...x, userId, parentId: null },
            update: { ...x, userId, parentId: null },
          });
        for (const x of d.categories)
          if (x.parentId)
            await tx.category.update({
              where: { id: x.id },
              data: { parentId: x.parentId },
            });
        for (const x of d.wallets)
          await tx.wallet.upsert({
            where: { id: x.id },
            create: { ...x, userId },
            update: { ...x, userId },
          });
        for (const x of d.tags)
          await tx.tag.upsert({
            where: { id: x.id },
            create: { ...x, userId },
            update: { ...x, userId },
          });
        for (const x of d.savingsGoals) {
          const { contributions = [], ...p } = x;
          await tx.savingsGoal.upsert({
            where: { id: p.id },
            create: { ...p, userId },
            update: { ...p, userId },
          });
          for (const c of contributions)
            await tx.savingsGoalContribution.upsert({
              where: { id: c.id },
              create: c,
              update: c,
            });
        }
        for (const x of d.debtsLoans) {
          const { payments = [], ...p } = x;
          await tx.debtLoan.upsert({
            where: { id: p.id },
            create: { ...p, userId },
            update: { ...p, userId },
          });
          for (const c of payments)
            await tx.debtPayment.upsert({
              where: { id: c.id },
              create: c,
              update: c,
            });
        }
        for (const x of d.transactions) {
          const { tags: links = [], receipts = [], ...p } = x;
          await tx.transaction.upsert({
            where: { id: p.id },
            create: { ...p, userId },
            update: { ...p, userId },
          });
          for (const link of links)
            await tx.transactionTag.upsert({
              where: {
                transactionId_tagId: { transactionId: p.id, tagId: link.tagId },
              },
              create: link,
              update: {},
            });
          for (const receipt of receipts)
            await tx.receiptAttachment.upsert({
              where: { id: receipt.id },
              create: receipt,
              update: receipt,
            });
        }
        for (const x of d.budgets)
          await tx.budget.upsert({
            where: { id: x.id },
            create: { ...x, userId },
            update: { ...x, userId },
          });
        ensureRefs(d.recurringTransactions.flatMap((x: any) => x.executions ?? []).map((x: any) => x.recurringTransactionId), recurring, 'lịch thực thi');
        ensureRefs(d.recurringTransactions.flatMap((x: any) => x.executions ?? []).map((x: any) => x.transactionId).filter(Boolean), transactions, 'giao dịch định kỳ đã tạo');
        for (const x of d.recurringTransactions) {
          const { executions = [], ...record } = x;
          await tx.recurringTransaction.upsert({
            where: { id: record.id },
            create: { ...record, userId },
            update: { ...record, userId },
          });
          for (const execution of executions) {
            await tx.recurringExecution.upsert({
              where: { id: execution.id }, create: execution, update: execution,
            });
          }
        }
        for (const x of d.splitBills) {
          const { shares = [], ...p } = x;
          await tx.splitBill.upsert({
            where: { id: p.id },
            create: { ...p, userId },
            update: { ...p, userId },
          });
          for (const c of shares)
            await tx.splitShare.upsert({
              where: { id: c.id },
              create: c,
              update: c,
            });
        }
        for (const x of d.syncAuditLogs)
          await tx.syncAuditLog.upsert({
            where: { id: x.id },
            create: { ...x, userId },
            update: { ...x, userId },
          });
      },
      { timeout: 120000 },
    );
    return {
      message:
        body.strategy === 'replace'
          ? 'Đã thay thế dữ liệu tài khoản từ backup'
          : 'Đã hợp nhất backup (trùng ID được cập nhật)',
      strategy: body.strategy,
    };
  }

  private async deleteUserRecords(tx: any, userId: string) {
    // Restrictive child references must be removed before their wallets.
    await tx.debtPayment.deleteMany({ where: { debtLoan: { userId } } });
    await tx.savingsGoalContribution.deleteMany({
      where: { savingsGoal: { userId } },
    });
    await tx.splitBill.deleteMany({ where: { userId } });
    await tx.recurringTransaction.deleteMany({ where: { userId } });
    await tx.budget.deleteMany({ where: { userId } });
    await tx.transaction.deleteMany({ where: { userId } });
    await tx.debtLoan.deleteMany({ where: { userId } });
    await tx.savingsGoal.deleteMany({ where: { userId } });
    await tx.syncAuditLog.deleteMany({ where: { userId } });
    await tx.tag.deleteMany({ where: { userId } });
    await tx.category.deleteMany({ where: { userId } });
    await tx.wallet.deleteMany({ where: { userId } });
  }

  async previewCsv(userId: string, body: any) {
    if (
      !body ||
      typeof body.csv !== 'string' ||
      typeof body.walletId !== 'string'
    )
      throw new BadRequestException('Cần cung cấp tệp CSV và ví nhận');
    const wallet = await this.prisma.wallet.findFirst({
      where: { id: body.walletId, userId },
    });
    if (!wallet) throw new BadRequestException('Ví không thuộc tài khoản này');
    const parsed = this.parseCsv(String(body.csv ?? ''));
    if (parsed.length < 2)
      throw new BadRequestException(
        'CSV cần có dòng tiêu đề và ít nhất một giao dịch',
      );
    const headers = parsed[0];
    const mapping = body.mapping ?? {};
    const categories = await this.prisma.category.findMany({
      where: { userId },
      select: { id: true, name: true, type: true },
    });
    const rows = parsed.slice(1).map((cells, i) => {
      const value = (key: string) => {
        const n = mapping[key];
        return n == null
          ? ''
          : (cells[typeof n === 'number' ? n : headers.indexOf(n)] ?? '');
      };
      const rawDate = value('date').trim();
      let date: Date;
      if (body.dateFormat === 'DMY' || body.dateFormat === 'MDY') {
        const parts = rawDate.split(/[./-]/).map(Number);
        if (parts.length === 3) {
          const [year, month, day] =
            body.dateFormat === 'DMY'
              ? [parts[2], parts[1], parts[0]]
              : [parts[2], parts[0], parts[1]];
          date = new Date(year, month - 1, day);
          if (
            date.getFullYear() !== year ||
            date.getMonth() !== month - 1 ||
            date.getDate() !== day
          )
            date = new Date(Number.NaN);
        } else date = new Date(rawDate);
      } else date = new Date(rawDate);
      const rawAmount = value('amount').trim().replace(/\s/g, '');
      const amount =
        body.decimalSeparator === ','
          ? Number(rawAmount.replace(/\./g, '').replace(',', '.'))
          : Number(rawAmount.replace(/,/g, ''));
      const typeText = value('type').trim().toUpperCase();
      const type = ['INCOME', 'CREDIT', 'THU', 'DEPOSIT'].includes(typeText)
        ? 'INCOME'
        : ['EXPENSE', 'DEBIT', 'CHI', 'WITHDRAWAL'].includes(typeText) ||
            !typeText
          ? 'EXPENSE'
          : null;
      const categoryName = value('category').trim();
      const category = categoryName
        ? categories.find(
            (c) => c.name.toLowerCase() === categoryName.toLowerCase(),
          )
        : null;
      const error = !Number.isFinite(date.getTime())
        ? 'Ngày không hợp lệ'
        : !Number.isFinite(amount) || amount <= 0
          ? 'Số tiền không hợp lệ'
          : !type
            ? 'Loại giao dịch không được hỗ trợ'
            : categoryName && !category
              ? 'Không tìm thấy danh mục thuộc tài khoản'
              : category && category.type !== type
                ? 'Danh mục không khớp loại giao dịch'
                : null;
      return {
        line: i + 2,
        date,
        amount: Math.abs(amount),
        type: type ?? 'EXPENSE',
        note: value('note'),
        categoryId: category?.id ?? null,
        error,
      };
    });
    return {
      headers,
      preview: rows.slice(0, 100),
      validCount: rows.filter((r) => !r.error).length,
      errorCount: rows.filter((r) => r.error).length,
      rows,
    };
  }

  private parseCsv(csv: string): string[][] {
    const out: string[][] = [];
    let row: string[] = [],
      cell = '',
      quoted = false;
    for (let i = 0; i < csv.length; i++) {
      const c = csv[i];
      if (quoted) {
        if (c === '"' && csv[i + 1] === '"') {
          cell += '"';
          i++;
        } else if (c === '"') quoted = false;
        else cell += c;
      } else if (c === '"') quoted = true;
      else if (c === ',') {
        row.push(cell);
        cell = '';
      } else if (c === '\n') {
        row.push(cell);
        out.push(row);
        row = [];
        cell = '';
      } else if (c !== '\r') cell += c;
    }
    if (cell || row.length) {
      row.push(cell);
      out.push(row);
    }
    return out.map((r) => r.map((c) => c.replace(/^\uFEFF/, '')));
  }

  async importCsv(userId: string, body: any) {
    const p = await this.previewCsv(userId, body);
    const wallet = await this.prisma.wallet.findFirstOrThrow({
      where: { id: body.walletId, userId },
    });
    if (p.errorCount)
      throw new BadRequestException({
        message: 'CSV có dòng lỗi; không có dữ liệu nào được nhập',
        rows: p.rows.filter((r: any) => r.error),
      });
    const approved = p.rows as any[];
    const fp = (r: any) =>
      hash(
        [
          body.walletId,
          r.date.toISOString(),
          r.type,
          r.amount.toFixed(2),
          r.note.trim(),
        ].join('|'),
      );
    const seen = new Set<string>();
    const newRows = approved.filter((r) => {
      const f = fp(r);
      if (seen.has(f)) return false;
      seen.add(f);
      return true;
    });
    let imported = 0,
      duplicates = 0;
    await this.prisma.$transaction(
      async (tx) => {
        // Fingerprints use a stable transaction uniqueness scope. Existing records are detected against this account's rows.
        const existing = await tx.transaction.findMany({
          where: { userId, walletId: body.walletId },
          select: {
            transactionDate: true,
            type: true,
            amount: true,
            note: true,
          },
        });
        const keys = new Set(
          existing.map((r) =>
            hash(
              [
                body.walletId,
                r.transactionDate.toISOString(),
                r.type,
                Number(r.amount).toFixed(2),
                (r.note ?? '').trim(),
              ].join('|'),
            ),
          ),
        );
        let delta = 0;
        for (const r of newRows) {
          const key = fp(r);
          if (keys.has(key)) {
            duplicates++;
            continue;
          }
          keys.add(key);
          await tx.transaction.create({
            data: {
              userId,
              walletId: body.walletId,
              categoryId: r.categoryId,
              amount: r.amount,
              type: r.type,
              transactionDate: r.date,
              note: r.note || null,
            },
          });
          delta += r.type === 'INCOME' ? r.amount : -r.amount;
          imported++;
        }
        const current = await tx.wallet.findUniqueOrThrow({
          where: { id: body.walletId },
        });
        if (Number(current.balance) + delta < 0)
          throw new BadRequestException(
            'Số dư ví không đủ; không có dữ liệu nào được nhập',
          );
        await tx.wallet.update({
          where: { id: body.walletId },
          data: { balance: { increment: delta } },
        });
      },
      { isolationLevel: 'Serializable', timeout: 60000 },
    );
    const existing = await this.prisma.transaction.count({
      where: { userId, walletId: body.walletId },
    });
    return {
      message: 'Đã nhập CSV',
      rowsValidated: approved.length,
      imported,
      duplicates,
      recordsInWallet: existing,
    };
  }

  async deleteAccount(userId: string, body: any) {
    if (!body || typeof body.confirmEmail !== 'string')
      throw new BadRequestException('Cần nhập email xác nhận');
    const user = await this.prisma.user.findUniqueOrThrow({
      where: { id: userId },
    });
    if (user.role === 'ADMIN' || user.role === 'SUPER_ADMIN') {
      throw new BadRequestException('Cần chuyển tài khoản quản trị về USER trước khi xóa tài khoản');
    }
    if (body.confirmEmail?.trim().toLowerCase() !== user.email.toLowerCase())
      throw new BadRequestException('Email xác nhận không khớp');
    if (user.password && body.currentPassword) {
      if (!(await bcrypt.compare(body.currentPassword, user.password)))
        throw new UnauthorizedException('Mật khẩu hiện tại không chính xác');
    } else if (body.identityToken && body.nonce) {
      await this.accounts.verifyDeletionIdentity(userId, {
        identityToken: body.identityToken,
        nonce: body.nonce,
      });
    } else if (body.googleIdToken) {
      await this.accounts.verifyGoogleDeletionIdentity(userId, {
        idToken: body.googleIdToken,
      });
    } else {
      throw new UnauthorizedException(
        'Cần xác minh lại bằng mật khẩu hoặc tài khoản Google/Apple đã liên kết',
      );
    }
    await this.prisma.$transaction(async (tx) => {
      await tx.$executeRaw`SELECT pg_advisory_xact_lock(hashtext(${ADMIN_LOCK}))`;
      // Recheck under the same lock as role grants to prevent deletion racing promotion.
      const current = await tx.user.findUniqueOrThrow({ where: { id: userId }, select: { role: true } });
      if (current.role !== 'USER') {
        throw new BadRequestException('Administrative accounts must be demoted before account deletion');
      }
      const memberships = await tx.groupMember.findMany({
        where: { userId },
        orderBy: { groupId: 'asc' },
      });
      for (const membership of memberships) {
        await tx.$queryRaw`SELECT id FROM family_groups WHERE id = ${membership.groupId} FOR UPDATE`;
        const group = await tx.familyGroup.findUniqueOrThrow({
          where: { id: membership.groupId },
          include: {
            members: true,
            expenses: { include: { shares: true } },
            settlements: true,
          },
        });
        if (group.ownerId === userId)
          throw new BadRequestException(
            'Cần chuyển quyền sở hữu hoặc xóa nhóm trước khi xóa tài khoản',
          );
        const balances = groupBalances(
          group.members.map((m) => m.id),
          group.expenses,
          group.settlements,
        );
        if (!balances.get(membership.id)!.isZero())
          throw new BadRequestException(
            'Cần quyết toán công nợ nhóm trước khi xóa tài khoản',
          );
        await tx.groupMember.update({
          where: { id: membership.id },
          data: {
            name: 'Thành viên đã xóa',
            removedAt: new Date(),
            role: 'MEMBER',
          },
        });
        await tx.groupActivity.updateMany({
          where: { actorMemberId: membership.id },
          data: { actorName: 'Thành viên đã xóa' },
        });
      }
      await tx.groupInvitation.deleteMany({
        where: { email: { equals: user.email, mode: 'insensitive' } },
      });
      await this.deleteUserRecords(tx, userId);
      await tx.user.delete({ where: { id: userId } });
    });
    return {
      message: 'Tài khoản và dữ liệu trên máy chủ đã bị xóa',
      deleted: true,
      clientMustClearLocalData: true,
    };
  }
}
