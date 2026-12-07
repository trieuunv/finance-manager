import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';
import 'load_error.dart';
import '../../core/services/amount_privacy.dart';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/services/storage_service.dart';
import '../../data/models/category_model.dart';
import '../../data/models/wallet_model.dart';
import '../../data/models/tag_model.dart';
import '../../data/services/category_api_service.dart';
import '../../data/services/wallet_api_service.dart';
import '../../data/services/transaction_api_service.dart';
import '../../data/services/tag_api_service.dart';
import 'tag_picker.dart';

IconData getCategoryIconData(String iconName) {
  switch (iconName) {
    case 'restaurant':
      return Icons.restaurant;
    case 'lunch_dining':
      return Icons.lunch_dining;
    case 'local_cafe':
      return Icons.local_cafe;
    case 'shopping_cart':
      return Icons.shopping_cart;
    case 'directions_car':
      return Icons.directions_car;
    case 'local_gas_station':
      return Icons.local_gas_station;
    case 'build':
      return Icons.build;
    case 'local_taxi':
      return Icons.local_taxi;
    case 'receipt_long':
      return Icons.receipt_long;
    case 'bolt':
      return Icons.bolt;
    case 'water_drop':
      return Icons.water_drop;
    case 'wifi':
      return Icons.wifi;
    case 'shopping_bag':
      return Icons.shopping_bag;
    case 'checkroom':
      return Icons.checkroom;
    case 'sports_esports':
      return Icons.sports_esports;
    case 'medical_services':
      return Icons.medical_services;
    case 'medication':
      return Icons.medication;
    case 'payments':
      return Icons.payments;
    case 'card_giftcard':
      return Icons.card_giftcard;
    case 'trending_up':
      return Icons.trending_up;
    default:
      return Icons.category;
  }
}

Color parseColor(String colorHex) {
  try {
    return Color(int.parse(colorHex.replaceFirst('#', '0xFF')));
  } catch (_) {
    return const Color(0xFF38BDF8);
  }
}

class AddTransactionModal extends StatefulWidget {
  final VoidCallback onTransactionAdded;

  const AddTransactionModal({super.key, required this.onTransactionAdded});

  @override
  State<AddTransactionModal> createState() => _AddTransactionModalState();
}

class _AddTransactionModalState extends State<AddTransactionModal> {
  String _transactionType = 'EXPENSE'; // EXPENSE, INCOME
  final TextEditingController _amountController = TextEditingController(
    text: '0',
  );
  final TextEditingController _noteController = TextEditingController();
  DateTime _selectedDate = DateTime.now();

  List<WalletModel> _wallets = [];
  List<CategoryModel> _categories = [];
  List<TagModel> _tags = [];
  Set<String> _selectedTagIds = {};
  WalletModel? _selectedWallet;
  CategoryModel? _selectedCategory;

  Object? _loadError;
  bool _isLoading = true;
  bool _isSaving = false;
  String _rawAmount = '0';

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final token = await StorageService.getToken();
      if (token == null) throw AppFailure(FailureKind.authentication);
      final walletRes = await WalletApiService.getWallets(token);
      final categoriesRes = await CategoryApiService.getCategories(token);
      List<TagModel> tags = [];
      try {
        tags = await TagApiService.getTags(token);
      } catch (_) {
        // Tag loading should not prevent recording an otherwise valid transaction.
      }

      if (!mounted) return;
      setState(() {
        _wallets = walletRes.wallets;
        _categories = categoriesRes;
        _tags = tags;

        if (_wallets.isNotEmpty) {
          _selectedWallet = _wallets.first;
        }

        final filteredCats = _categories
            .where((c) => c.type == _transactionType)
            .toList();
        if (filteredCats.isNotEmpty) {
          _selectedCategory = filteredCats.first;
        }
        _isLoading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadError = e;
        });
      }
    }
  }

  void _onKeypadTap(String val) {
    setState(() {
      if (val == 'C') {
        _rawAmount = '0';
      } else if (val == '⌫') {
        if (_rawAmount.length > 1) {
          _rawAmount = _rawAmount.substring(0, _rawAmount.length - 1);
        } else {
          _rawAmount = '0';
        }
      } else {
        if (_rawAmount == '0') {
          _rawAmount = val;
        } else {
          if (_rawAmount.length < 12) {
            _rawAmount += val;
          }
        }
      }

      final number = double.tryParse(_rawAmount) ?? 0;
      final formatter = NumberFormat('#,##0.##', context.formatLocale);
      _amountController.text = formatter.format(number);
    });
  }

  Future<void> _handleSave() async {
    final amount = double.tryParse(_rawAmount) ?? 0;
    if (amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Vui lòng nhập số tiền hợp lệ (> 0)')),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    if (_selectedWallet == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Vui lòng chọn ví tài khoản')),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    if (_selectedCategory == null && _transactionType != 'TRANSFER') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Vui lòng chọn danh mục thu/chi')),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    final token = await StorageService.getToken();
    if (token == null) return;

    try {
      final result = await TransactionApiService.createTransaction(
        token: token,
        walletId: _selectedWallet!.id,
        categoryId: _selectedCategory?.id,
        amount: amount,
        type: _transactionType,
        transactionDate: _selectedDate,
        note: _noteController.text.trim(),
        tagIds: _selectedTagIds.toList(),
      );

      if (!mounted) return;
      Navigator.pop(context);

      widget.onTransactionAdded();

      // Alert SnackBar if budget warning is present
      if (result.budgetAlert.hasWarning) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.budgetAlert.message,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
            backgroundColor: result.budgetAlert.budgetPercentage >= 100
                ? Colors.redAccent
                : Colors.amber.shade800,
            duration: Duration(seconds: 5),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.tr('Thêm giao dịch mới thành công!')),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errorMessage(context, e)),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    AmountPrivacy.watch(context);
    final filteredCategories = _categories
        .where((c) => c.type == _transactionType && !c.isArchived)
        .expand(
          (category) => [
            category,
            ...category.subCategories.where((child) => !child.isArchived),
          ],
        )
        .toList();

    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: _loadError != null
          ? LoadError(error: _loadError!, onRetry: _loadData)
          : _isLoading
          ? Center(
              child: CircularProgressIndicator(
                color: Theme.of(context).colorScheme.primary,
              ),
            )
          : Column(
              children: [
                // Header Sheet
                Padding(
                  padding: EdgeInsets.all(16.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          context.tr('Thêm Giao Dịch Nhanh'),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.close,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),

                // Type Toggle Tabs
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    _buildTypeTab(
                      'EXPENSE',
                      context.tr('CHI TIÊU'),
                      Colors.redAccent,
                    ),
                    _buildTypeTab(
                      'INCOME',
                      context.tr('THU NHẬP'),
                      Colors.greenAccent,
                    ),
                  ],
                ),
                SizedBox(height: 16),

                // Amount Display Card
                Container(
                  width: double.infinity,
                  margin: EdgeInsets.symmetric(horizontal: 20),
                  padding: EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.primary
                          .withValues(alpha: 0.5),
                    ),
                  ),
                  child: Column(
                    children: [
                      Text(
                        context.tr('Số tiền'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontSize: 13,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        '${AmountPrivacy.hidden.value ? AmountPrivacy.mask : _amountController.text} ${_selectedWallet?.currency ?? ''}',
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                          color: _transactionType == 'EXPENSE'
                              ? Colors.redAccent
                              : Colors.greenAccent,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 12),

                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(horizontal: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Wallet Selector
                        Text(
                          context.tr('Chọn Ví Tài Khoản'),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        SizedBox(height: 8),
                        SizedBox(
                          height: 44,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _wallets.length,
                            separatorBuilder: (_, _) => SizedBox(width: 10),
                            itemBuilder: (context, index) {
                              final wallet = _wallets[index];
                              final isSelected =
                                  _selectedWallet?.id == wallet.id;
                              return ChoiceChip(
                                label: Text(
                                  '${wallet.name} (${AmountPrivacy.format(NumberFormat('#,##0.##', context.formatLocale), wallet.balance)})',
                                  style: TextStyle(
                                    color: isSelected
                                        ? Colors.black
                                        : Theme.of(context)
                                              .colorScheme
                                              .onSurface,
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  ),
                                ),
                                selected: isSelected,
                                selectedColor: Theme.of(context)
                                    .colorScheme
                                    .primary,
                                backgroundColor: Theme.of(context)
                                    .colorScheme
                                    .surfaceContainer,
                                onSelected: (val) {
                                  setState(() => _selectedWallet = wallet);
                                },
                              );
                            },
                          ),
                        ),
                        SizedBox(height: 16),

                        // Category Selector (Grid)
                        Text(
                          context.tr('Chọn Danh Mục'),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        SizedBox(height: 8),
                        GridView.builder(
                          shrinkWrap: true,
                          physics: NeverScrollableScrollPhysics(),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount:
                                    MediaQuery.sizeOf(context).width < 600 ||
                                        MediaQuery.textScalerOf(context)
                                                .scale(16) >
                                            22
                                    ? 2
                                    : 4,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 10,
                                childAspectRatio: 1.1,
                              ),
                          itemCount: filteredCategories.length,
                          itemBuilder: (context, index) {
                            final cat = filteredCategories[index];
                            final isSelected = _selectedCategory?.id == cat.id;
                            final catColor = parseColor(cat.color);

                            return InkWell(
                              onTap: () {
                                setState(() => _selectedCategory = cat);
                              },
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? catColor.withValues(alpha: 0.3)
                                      : Theme.of(context)
                                            .colorScheme
                                            .surfaceContainer,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isSelected
                                        ? catColor
                                        : Colors.transparent,
                                    width: 2,
                                  ),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    CircleAvatar(
                                      radius: 18,
                                      backgroundColor: catColor.withValues(
                                        alpha: 0.2,
                                      ),
                                      child: Icon(
                                        getCategoryIconData(cat.icon),
                                        color: catColor,
                                        size: 20,
                                      ),
                                    ),
                                    SizedBox(height: 4),
                                    Text(
                                      cat.parentId == null
                                          ? cat.name
                                          : '${_categories.firstWhere((parent) => parent.id == cat.parentId).name} · ${cat.name}',
                                      style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurface,
                                        fontSize: 11,
                                      ),
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                        SizedBox(height: 16),

                        // Note Input & Date Picker
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _noteController,
                                style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface,
                                ),
                                decoration: InputDecoration(
                                  labelText: context.tr('Ghi chú giao dịch'),
                                  labelStyle: TextStyle(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                                  prefixIcon: Icon(
                                    Icons.edit_note,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary,
                                  ),
                                  filled: true,
                                  fillColor: Theme.of(context)
                                      .colorScheme
                                      .surfaceContainer,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: BorderSide.none,
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(width: 10),
                            IconButton.filledTonal(
                              style: IconButton.styleFrom(
                                backgroundColor: Theme.of(context)
                                    .colorScheme
                                    .surfaceContainer,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              icon: Icon(
                                Icons.calendar_today,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              onPressed: () async {
                                final picked = await showDatePicker(
                                  context: context,
                                  initialDate: _selectedDate,
                                  firstDate: DateTime(2020),
                                  lastDate: DateTime(2030),
                                );
                                if (picked != null) {
                                  setState(() => _selectedDate = picked);
                                }
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          context.tr('Nhãn'),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        TagPicker(
                          tags: _tags,
                          selectedIds: _selectedTagIds,
                          onChanged: (ids) =>
                              setState(() => _selectedTagIds = ids),
                        ),
                        SizedBox(height: 16),

                        // Fast Calculator Keypad Grid
                        GridView.count(
                          shrinkWrap: true,
                          physics: NeverScrollableScrollPhysics(),
                          crossAxisCount: 3,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                          childAspectRatio:
                              MediaQuery.textScalerOf(context).scale(16) > 22
                              ? 1.5
                              : 2.2,
                          children:
                              [
                                    '1',
                                    '2',
                                    '3',
                                    '4',
                                    '5',
                                    '6',
                                    '7',
                                    '8',
                                    '9',
                                    'C',
                                    '0',
                                    '⌫',
                                  ]
                                  .map(
                                    (key) => ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Theme.of(context)
                                            .colorScheme
                                            .surfaceContainer,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                      onPressed: () => _onKeypadTap(key),
                                      child: Text(
                                        key,
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                          color: key == 'C'
                                              ? Colors.redAccent
                                              : key == '⌫'
                                              ? Colors.amberAccent
                                              : Theme.of(context)
                                                    .colorScheme
                                                    .onSurface,
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                        ),
                        SizedBox(height: 16),
                      ],
                    ),
                  ),
                ),

                // Save Action Button
                Padding(
                  padding: EdgeInsets.all(16.0),
                  child: SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Theme.of(context)
                            .colorScheme
                            .primaryContainer,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      onPressed: _isSaving ? null : _handleSave,
                      child: _isSaving
                          ? CircularProgressIndicator(
                              color: Theme.of(context).colorScheme.onSurface,
                            )
                          : Text(
                              context.tr('LƯU GIAO DỊCH'),
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildTypeTab(String type, String title, Color activeColor) {
    final isSelected = _transactionType == type;

    return InkWell(
      onTap: () {
        setState(() {
          _transactionType = type;
          final filtered = _categories.where((c) => c.type == type).toList();
          _selectedCategory = filtered.isNotEmpty ? filtered.first : null;
        });
      },
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 24, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected
              ? activeColor.withValues(alpha: 0.2)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected
                ? activeColor
                : Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        child: Text(
          title,
          style: TextStyle(
            color: isSelected
                ? activeColor
                : Theme.of(context).colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}
