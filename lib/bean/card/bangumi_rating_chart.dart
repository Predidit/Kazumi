import 'package:flutter/material.dart';
import 'package:kazumi/services/storage/bangumi_interest_store.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';

class BangumiRatingChart extends StatefulWidget {
  const BangumiRatingChart({super.key, required this.bangumiItem});

  final BangumiItem bangumiItem;

  @override
  State<BangumiRatingChart> createState() => _BangumiRatingChartState();
}

class _BangumiRatingChartState extends State<BangumiRatingChart> {
  int touchedIndex = -1;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: BangumiInterestStore.instance,
        builder: (context, _) => _buildChart(context),
      );

  Widget _buildChart(BuildContext context) {
    final item = widget.bangumiItem;
    final personal = BangumiInterestStore.instance.get(item.id)?.personalRating;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final counts = List.generate(
      10,
      (i) => i < item.votesCount.length ? item.votesCount[i] : 0,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(personal == null ? '  评分透视:' : '  评分透视 · 我的评分 $personal 分'),
        const SizedBox(height: 16),
        AspectRatio(
          aspectRatio: 2,
          child: BarChart(
            duration: const Duration(milliseconds: 80),
            BarChartData(
              borderData: FlBorderData(show: false),
              gridData: FlGridData(show: false),
              barTouchData: BarTouchData(
                touchCallback: (FlTouchEvent event, barTouchResponse) {
                  setState(() {
                    touchedIndex = event.isInterestedForInteractions
                        ? barTouchResponse?.spot?.touchedBarGroupIndex ?? -1
                        : -1;
                  });
                },
                touchTooltipData: BarTouchTooltipData(
                  getTooltipColor: (_) => colors.inverseSurface,
                  getTooltipItem: (group, groupIndex, rod, rodIndex) {
                    final count = counts[groupIndex];
                    final percentage = item.votes > 0
                        ? count / item.votes * 100
                        : 0.0;
                    return BarTooltipItem(
                      '${percentage.toStringAsFixed(2)}% ($count人)',
                      TextStyle(color: colors.onInverseSurface),
                    );
                  },
                ),
              ),
              barGroups: List.generate(
                10,
                (i) => BarChartGroupData(
                  x: i + 1,
                  barRods: [
                    BarChartRodData(
                      toY: counts[i].toDouble(),
                      color: touchedIndex == i
                          ? colors.primary
                          : personal == i + 1
                          ? colors.tertiary
                          : theme.disabledColor,
                      width: 20,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(5),
                      ),
                    ),
                  ],
                ),
              ),
              titlesData: FlTitlesData(
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 30,
                    getTitlesWidget: (value, meta) => SideTitleWidget(
                      meta: meta,
                      space: 10,
                      child: Text(
                        '${value.toInt()}${personal == value.toInt() ? '★' : ''}',
                      ),
                    ),
                  ),
                ),
                topTitles: const AxisTitles(),
                leftTitles: const AxisTitles(),
                rightTitles: const AxisTitles(),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
