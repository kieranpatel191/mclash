import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/custom/app_updater.dart';
import 'package:fl_clash/custom/morewater_theme.dart';
import 'package:fl_clash/widgets/scaffold.dart';
import 'package:flutter/material.dart';

class AboutView extends StatelessWidget {
  const AboutView({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    return BaseScaffold(
      title: context.appLocalizations.about,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: theme.backgroundAlt,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: theme.line),
              ),
              child: const AppUpdateCenterPanel(
                showAcknowledgements: true,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
