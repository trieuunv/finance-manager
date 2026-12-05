import '../widgets/adaptive_row.dart';
import '../../core/services/app_preferences.dart';
import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';
import '../../core/services/finance_changes.dart';
import '../widgets/load_error.dart';
import '../../core/services/amount_privacy.dart';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/services/storage_service.dart';
import '../../data/models/report_summary_model.dart';
import '../../data/services/report_api_service.dart';
import '../widgets/add_transaction_modal.dart';

class ReportsTab extends StatefulWidget {
  const ReportsTab({super.key});

  @override
  State<ReportsTab> createState() => _ReportsTabState();
}

class _ReportsTabState extends State<ReportsTab>
    with FinanceRefresh<ReportsTab> {
  Object? _loadError;
  int _loadGeneration = 0;
  @override
  Future<void> refreshFinance() => _loadReport();
  bool _isLoading = true;
  int _selectedMonth = DateTime.now().month;
  int _selectedYear = DateTime.now().year;
  int _touchedIndex = -1;

  ReportSummaryModel? _summary;

  @override
  void initState() {
    super.initState();
    _loadReport();
  }

  Future<void> _loadReport() async {
    final generation = ++_loadGeneration;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final token = await StorageService.getToken();
      if (token == null) throw AppFailure(FailureKind.authentication);
      final summary = await ReportApiService.getSummary(
        token: token,
        month: _selectedMonth,
        year: _selectedYear,
      );

      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _summary = summary;
        _isLoading = false;
      });
    } catch (e) {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _isLoading = false;
          _loadError = e;
        });
      }
    }
  }

  List<PieChartSectionData> _buildPieSections() {
    if (_summary == null || _summary!.categoryBreakdown.isEmpty) {
      return [];
    }

    return List.generate(_summary!.categoryBreakdown.length, (i) {
      final item = _summary!.categoryBreakdown[i];
      final isTouched = i == _touchedIndex;
      final radius = isTouched ? 55.0 : 45.0;
      final fontSize = isTouched ? 16.0 : 12.0;

      return PieChartSectionData(
        color: parseColor(item.categoryColor),
        value: item.totalAmount,
        title: '${item.percentage}%',
        radius: radius,
        titleStyle: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    AmountPrivacy.watch(context);
    if (_loadError != null) {
      return LoadError(error: _loadError!, onRetry: _loadReport);
    }
    final currencyFormatter = NumberFormat.simpleCurrency(
      locale: context.formatLocale,
      name: _summary?.currency ?? AppPreferences.shared.baseCurrency,
    );

    return RefreshIndicator(
      onRefresh: _loadReport,
      color: Theme.of(context).colorScheme.primary,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
      child: Column(
        children: [
          // Month Selector Header
          Container(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            color: Theme.of(context).colorScheme.surfaceContainer,
            child: AdaptiveRow(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  icon: Icon(
                    Icons.arrow_back_ios,
                    color: Theme.of(context).colorScheme.onSurface,
                    size: 18,
                  ),
                  onPressed: () {
                    setState(() {
                      if (_selectedMonth == 1) {
                        _selectedMonth = 12;
                        _selectedYear--;
                      } else {
                        _selectedMonth--;
                      }
                    });
                    _loadReport();
                  },
                ),
                Text(
                  context.tr('Báo Cáo Tháng {0} / {1}', [
                    _selectedMonth,
                    _selectedYear,
                  ]),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                IconButton(
                  icon: Icon(
                    Icons.arrow_forward_ios,
                    color: Theme.of(context).colorScheme.onSurface,
                    size: 18,
                  ),
                  onPressed: () {
                    setState(() {
                      if (_selectedMonth == 12) {
                        _selectedMonth = 1;
                        _selectedYear++;
                      } else {
                        _selectedMonth++;
                      }
                    });
                    _loadReport();
                  },
                ),
              ],
            ),
          ),

          Expanded(
            child: _isLoading
                ? Center(
                    child: CircularProgressIndicator(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  )
                : _summary == null
                ? Center(
                    child: Text(
                      context.tr('Không có dữ liệu báo cáo'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : SingleChildScrollView(
                    physics: AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!_summary!.isComplete) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Theme.of(context)
                                  .colorScheme
                                  .errorContainer,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              context.tr(
                                'Báo cáo chưa đầy đủ do thiếu tỷ giá: {0}',
                                [_summary!.missingRates.join(', ')],
                              ),
                              style: TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onErrorContainer,
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        if (_summary!.isComplete) ...[
                          // Summary Cards Overview
                          AdaptiveRow(
                            children: [
                              _buildSummaryTile(
                                context.tr('Tổng Thu'),
                                _summary!.totalIncome,
                                Colors.greenAccent,
                                currencyFormatter,
                              ),
                              SizedBox(width: 8),
                              _buildSummaryTile(
                                context.tr('Tổng Chi'),
                                _summary!.totalExpense,
                                Colors.redAccent,
                                currencyFormatter,
                              ),
                              SizedBox(width: 8),
                              _buildSummaryTile(
                                context.tr('Thặng Dư'),
                                _summary!.netSavings,
                                Theme.of(context).colorScheme.primary,
                                currencyFormatter,
                              ),
                            ],
                          ),
                          SizedBox(height: 24),

                          // Donut Chart Header
                          Text(
                            context.tr('Cơ Cấu Chi Tiêu Theo Danh Mục'),
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurface,
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          SizedBox(height: 16),

                          if (_summary!.categoryBreakdown.isEmpty)
                            Container(
                              padding: EdgeInsets.all(32),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: Theme.of(context)
                                    .colorScheme
                                    .surfaceContainer,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Text(
                                context.tr(
                                  'Chưa có chi tiêu nào trong tháng này',
                                ),
                                style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ),
                            )
                          else ...[
                            // Donut Chart Widget
                            SizedBox(
                              height: 220,
                              child: PieChart(
                                PieChartData(
                                  pieTouchData: PieTouchData(
                                    touchCallback:
                                        (FlTouchEvent event, pieTouchResponse) {
                                          setState(() {
                                            if (!event
                                                    .isInterestedForInteractions ||
                                                pieTouchResponse == null ||
                                                pieTouchResponse
                                                        .touchedSection ==
                                                    null) {
                                              _touchedIndex = -1;
                                              return;
                                            }
                                            _touchedIndex = pieTouchResponse
                                                .touchedSection!
                                                .touchedSectionIndex;
                                          });
                                        },
                                  ),
                                  borderData: FlBorderData(show: false),
                                  sectionsSpace: 3,
                                  centerSpaceRadius: 45,
                                  sections: _buildPieSections(),
                                ),
                              ),
                            ),
                            SizedBox(height: 20),

                            // Breakdown List
                            Text(
                              context.tr('Chi Tiết Danh Mục'),
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onSurface,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            SizedBox(height: 10),

                            ListView.separated(
                              shrinkWrap: true,
                              physics: NeverScrollableScrollPhysics(),
                              itemCount: _summary!.categoryBreakdown.length,
                              separatorBuilder: (_, _) => SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final item = _summary!.categoryBreakdown[index];
                                final color = parseColor(item.categoryColor);

                                return Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 12,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .surfaceContainer,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: AdaptiveRow(
                                    children: [
                                      CircleAvatar(
                                        radius: 16,
                                        backgroundColor: color.withValues(
                                          alpha: 0.2,
                                        ),
                                        child: Icon(
                                          getCategoryIconData(
                                            item.categoryIcon,
                                          ),
                                          color: color,
                                          size: 18,
                                        ),
                                      ),
                                      SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item.categoryName,
                                              style: TextStyle(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .onSurface,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                            SizedBox(height: 2),
                                            Text(
                                              context.tr('{0}% tổng chi', [
                                                item.percentage,
                                              ]),
                                              style: TextStyle(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Text(
                                        context.money(
                                          item.totalAmount,
                                          currency: _summary!.currency,
                                        ),
                                        style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurface,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryTile(
    String label,
    double amount,
    Color color,
    NumberFormat formatter,
  ) {
    return Expanded(
      child: Container(
        padding: EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 11,
              ),
            ),
            SizedBox(height: 4),
            Text(
              AmountPrivacy.format(formatter, amount),
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
