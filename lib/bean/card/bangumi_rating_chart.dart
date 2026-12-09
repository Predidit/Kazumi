import 'package:flutter/material.dart';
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
  Widget build(BuildContext context) {
    final item = widget.bangumiItem;
    final personal = item.personalRating;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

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
                    final count = item.votesCount[groupIndex];
                    final percentage = count / item.votes * 100;
                    return BarTooltipItem(
                      '${percentage.toStringAsFixed(2)}% ($count人)',
                      TextStyle(color: colors.onInverseSurface),
                    );
                  },
                ),
              ),
              barGroups: List<BarChartGroupData>.generate(10, (i) {
                final isPersonal = personal == i + 1;
                var color = isPersonal ? colors.tertiary : theme.disabledColor;
                if (touchedIndex == i) color = colors.primary;

                return BarChartGroupData(
                  x: i + 1,
                  barRods: [
                    BarChartRodData(
                      toY: item.votesCount[i].toDouble(),
                      color: color,
                      width: 20,
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(5)),
                    ),
                  ],
                );
              }),
              titlesData: FlTitlesData(
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 30,
                    getTitlesWidget: (value, meta) => SideTitleWidget(
                      meta: meta,
                      space: 10,
                      child: Text(
                        personal == value.toInt()
                            ? '${value.toInt()}★'
                            : value.toInt().toString(),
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
