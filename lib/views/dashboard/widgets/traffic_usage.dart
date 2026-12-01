import 'dart:math';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class TrafficUsage extends StatelessWidget {
  const TrafficUsage({super.key});

  Widget _buildTrafficDataItem(
    BuildContext context,
    Icon icon,
    num trafficValue,
  ) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      mainAxisSize: MainAxisSize.max,
      children: [
        Flexible(
          flex: 1,
          child: Row(
            mainAxisSize: MainAxisSize.max,
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              icon,
              const SizedBox(width: 8),
              Flexible(
                flex: 1,
                child: Text(
                  trafficValue.traffic.value,
                  style: context.textTheme.bodySmall,
                  maxLines: 1,
                ),
              ),
            ],
          ),
        ),
        Text(
          trafficValue.traffic.unit,
          style: context.textTheme.bodySmall?.toLighter,
        ),
      ],
    );
  }

  Widget _buildSubscriptionSummary(
    BuildContext context,
    SubscriptionInfo? subscriptionInfo,
  ) {
    final style = context.textTheme.bodySmall?.toLighter;
    if (subscriptionInfo == null || !subscriptionInfo.hasTraffic) {
      return Text(
        '套餐流量：订阅未返回',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    return Text(
      '套餐剩余 ${subscriptionInfo.remaining.traffic.show} / ${subscriptionInfo.total.traffic.show}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final primaryColor = globalState.theme.darken3PrimaryContainer;
    final secondaryColor = globalState.theme.darken2SecondaryContainer;
    return SizedBox(
      height: getWidgetHeight(2),
      child: RepaintBoundary(
        child: CommonCard(
          info: Info(
            label: appLocalizations.trafficUsage,
            iconData: Icons.data_saver_off,
          ),
          onPressed: () {
            showTrafficUsageDetails(context);
          },
          child: Consumer(
            builder: (_, ref, _) {
              final totalTraffic = ref.watch(totalTrafficProvider);
              final subscriptionInfo = ref.watch(
                currentProfileProvider.select(
                  (state) => state?.subscriptionInfo,
                ),
              );
              final upTotalTrafficValue = totalTraffic.up;
              final downTotalTrafficValue = totalTraffic.down;
              return Padding(
                padding: baseInfoEdgeInsets.copyWith(top: 0),
                child: Column(
                  mainAxisSize: MainAxisSize.max,
                  mainAxisAlignment: MainAxisAlignment.end,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Row(
                          mainAxisSize: MainAxisSize.max,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            AspectRatio(
                              aspectRatio: 1,
                              child: DonutChart(
                                data: [
                                  DonutChartData(
                                    value: upTotalTrafficValue.toDouble(),
                                    color: primaryColor,
                                  ),
                                  DonutChartData(
                                    value: downTotalTrafficValue.toDouble(),
                                    color: secondaryColor,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: LayoutBuilder(
                                builder: (_, container) {
                                  final uploadText = Text(
                                    maxLines: 1,
                                    appLocalizations.upload,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.textTheme.bodySmall,
                                  );
                                  final downloadText = Text(
                                    maxLines: 1,
                                    appLocalizations.download,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.textTheme.bodySmall,
                                  );
                                  final uploadTextSize = globalState.measure
                                      .computeTextSize(uploadText);
                                  final downloadTextSize = globalState.measure
                                      .computeTextSize(downloadText);
                                  final maxTextWidth = max(
                                    uploadTextSize.width,
                                    downloadTextSize.width,
                                  );
                                  if (maxTextWidth + 24 > container.maxWidth) {
                                    return Container();
                                  }
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            width: 20,
                                            height: 8,
                                            decoration: ShapeDecoration(
                                              color: primaryColor,
                                              shape: RoundedSuperellipseBorder(
                                                borderRadius:
                                                    BorderRadius.circular(3),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            maxLines: 1,
                                            appLocalizations.upload,
                                            overflow: TextOverflow.ellipsis,
                                            style: context.textTheme.bodySmall,
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            width: 20,
                                            height: 8,
                                            decoration: ShapeDecoration(
                                              color: secondaryColor,
                                              shape: RoundedSuperellipseBorder(
                                                borderRadius:
                                                    BorderRadius.circular(3),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            maxLines: 1,
                                            appLocalizations.download,
                                            overflow: TextOverflow.ellipsis,
                                            style: context.textTheme.bodySmall,
                                          ),
                                        ],
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    _buildTrafficDataItem(
                      context,
                      Icon(Icons.arrow_upward, color: primaryColor, size: 14),
                      upTotalTrafficValue,
                    ),
                    const SizedBox(height: 8),
                    _buildTrafficDataItem(
                      context,
                      Icon(
                        Icons.arrow_downward,
                        color: secondaryColor,
                        size: 14,
                      ),
                      downTotalTrafficValue,
                    ),
                    const SizedBox(height: 8),
                    _buildSubscriptionSummary(context, subscriptionInfo),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

Future<void> showTrafficUsageDetails(BuildContext context) {
  return showSheet<void>(
    context: context,
    props: const SheetProps(maxWidth: 480, isScrollControlled: true),
    builder: (_) => const _TrafficUsageDetailsSheet(),
  );
}

class _TrafficUsageDetailsSheet extends ConsumerWidget {
  const _TrafficUsageDetailsSheet();

  Widget _buildDataRow(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: context.textTheme.bodyMedium?.toLight),
          const SizedBox(width: 16),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubscriptionSection(
    BuildContext context,
    SubscriptionInfo? subscriptionInfo,
  ) {
    if (subscriptionInfo == null || !subscriptionInfo.hasTraffic) {
      return CommonCard(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            '当前订阅没有返回套餐流量信息。通常需要上游订阅链接返回 subscription-userinfo 响应头，应用才能显示总量和剩余流量。',
            style: context.textTheme.bodyMedium?.toLight,
          ),
        ),
      );
    }
    final used = subscriptionInfo.used;
    final total = subscriptionInfo.total;
    final progress = total == 0 ? 0.0 : used / total;
    final expireText = subscriptionInfo.expire == 0
        ? context.appLocalizations.infiniteTime
        : DateTime.fromMillisecondsSinceEpoch(
            subscriptionInfo.expire * 1000,
          ).show;
    return CommonCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('上游套餐', style: context.textTheme.titleSmall),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              minHeight: 8,
              value: progress.clamp(0, 1),
              backgroundColor: context.colorScheme.primary.opacity15,
            ),
            const SizedBox(height: 12),
            _buildDataRow(context, '总流量', total.traffic.show),
            _buildDataRow(context, '已用流量', used.traffic.show),
            _buildDataRow(
              context,
              '剩余流量',
              subscriptionInfo.remaining.traffic.show,
            ),
            _buildDataRow(context, '上传', subscriptionInfo.upload.traffic.show),
            _buildDataRow(
              context,
              '下载',
              subscriptionInfo.download.traffic.show,
            ),
            _buildDataRow(context, '到期', expireText),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final totalTraffic = ref.watch(totalTrafficProvider);
    final profile = ref.watch(currentProfileProvider);
    return AdaptiveSheetScaffold(
      title: '流量统计',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          CommonCard(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('本机统计', style: context.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  _buildDataRow(context, '上传', totalTraffic.up.traffic.show),
                  _buildDataRow(context, '下载', totalTraffic.down.traffic.show),
                  _buildDataRow(
                    context,
                    '合计',
                    (totalTraffic.up + totalTraffic.down).traffic.show,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (profile != null) ...[
            Text(
              profile.label.isEmpty ? '当前配置' : profile.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textTheme.labelLarge?.toLight,
            ),
            const SizedBox(height: 8),
          ],
          _buildSubscriptionSection(context, profile?.subscriptionInfo),
        ],
      ),
    );
  }
}
