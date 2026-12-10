import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend_app/data/models/category_model.dart';
import 'package:frontend_app/data/models/transaction_model.dart';
import 'package:frontend_app/data/models/wallet_model.dart';
import 'package:frontend_app/presentation/screens/transaction_details_screen.dart';

void main() {
  final wallet = WalletModel(
    id: 'wallet-1',
    userId: 'user-1',
    name: 'Everyday',
    type: 'CASH',
    balance: 500,
    currency: 'USD',
    isExcludedFromTotal: false,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );
  final category = CategoryModel(
    id: 'category-1',
    userId: 'user-1',
    name: 'Food',
    icon: 'restaurant',
    color: '#2196F3',
    type: 'EXPENSE',
    isDefault: false,
  );
  final transaction = TransactionModel(
    id: 'transaction-1',
    userId: 'user-1',
    walletId: wallet.id,
    categoryId: category.id,
    amount: 25.5,
    type: 'EXPENSE',
    transactionDate: DateTime.utc(2026, 12, 5),
    note: 'Lunch',
    wallet: wallet,
    category: category,
  );

  testWidgets('transaction details open the complete edit workflow', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: const [Locale('en'), Locale('vi')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: TransactionDetailsScreen(
          transaction: transaction,
          wallets: [wallet],
          categories: [category],
        ),
      ),
    );

    expect(find.text('Transaction details'), findsOneWidget);
    expect(find.text('Food'), findsOneWidget);
    expect(find.text('Lunch'), findsOneWidget);
    await tester.tap(find.text('Edit transaction'));
    await tester.pumpAndSettle();

    expect(find.text('Save changes'), findsOneWidget);
    expect(find.text('Transaction date'), findsOneWidget);
    expect(find.text('Everyday (USD)'), findsOneWidget);
    expect(find.text('Food'), findsOneWidget);
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Income').last);
    await tester.pumpAndSettle();
    expect(find.text('Income'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('linked transactions explain why direct editing is unavailable', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: const [Locale('en'), Locale('vi')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: TransactionDetailsScreen(
          transaction: TransactionModel(
            id: 'linked-transaction',
            userId: 'user-1',
            walletId: wallet.id,
            amount: 25,
            type: 'EXPENSE',
            transactionDate: DateTime.utc(2026, 12, 5),
            wallet: wallet,
            isLinkedToManagedRecord: true,
          ),
          wallets: [wallet],
          categories: [category],
        ),
      ),
    );

    expect(find.text('Linked transaction'), findsOneWidget);
    expect(find.text('Edit transaction'), findsNothing);
    expect(find.text('Delete transaction'), findsNothing);
  });
}
