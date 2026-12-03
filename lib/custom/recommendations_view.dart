import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

String _normalizeRecommendationUrl(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return trimmed;
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    return trimmed;
  }
  return 'https://$trimmed';
}

class RecommendationsView extends ConsumerWidget {
  const RecommendationsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(
      beginnerHomeProvider.select((state) => state.recommendations),
    );
    return CommonScaffold(
      title: '推荐',
      actions: [
        IconButton(
          tooltip: '新增推荐',
          onPressed: () {
            showRecommendationEditor(context);
          },
          icon: const Icon(Icons.add),
        ),
      ],
      body: ListView.separated(
        padding: const EdgeInsets.all(16).copyWith(bottom: 88),
        itemBuilder: (_, index) {
          final item = items[index];
          return CommonCard(
            child: ListItem(
              leading: const Icon(Icons.public),
              title: Text(item.name),
              subtitle: Text(
                [
                  item.url,
                  item.remark,
                ].where((text) => text.isNotEmpty).join(' · '),
              ),
              trailing: Wrap(
                spacing: 4,
                children: [
                  IconButton(
                    tooltip: '打开',
                    onPressed: () {
                      globalState.openUrl(_normalizeRecommendationUrl(item.url));
                    },
                    icon: const Icon(Icons.open_in_new),
                  ),
                  IconButton(
                    tooltip: '编辑',
                    onPressed: () {
                      showRecommendationEditor(context, index: index);
                    },
                    icon: const Icon(Icons.edit),
                  ),
                  IconButton(
                    tooltip: '删除',
                    onPressed: () {
                      _removeRecommendation(ref, index);
                    },
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ),
          );
        },
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemCount: items.length,
      ),
    );
  }
}

void _removeRecommendation(WidgetRef ref, int index) {
  ref.read(beginnerHomeProvider.notifier).update((state) {
    final items = [...state.recommendations]..removeAt(index);
    return state.copyWith(recommendations: items);
  });
  globalState.showNotifier('已删除推荐');
}

Future<void> showRecommendationEditor(BuildContext context, {int? index}) {
  return showSheet<void>(
    context: context,
    props: const SheetProps(maxWidth: 520, isScrollControlled: true),
    builder: (_) => _RecommendationEditor(index: index),
  );
}

class _RecommendationEditor extends ConsumerStatefulWidget {
  final int? index;

  const _RecommendationEditor({this.index});

  @override
  ConsumerState<_RecommendationEditor> createState() =>
      _RecommendationEditorState();
}

class _RecommendationEditorState extends ConsumerState<_RecommendationEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _urlController;
  late final TextEditingController _remarkController;

  @override
  void initState() {
    super.initState();
    final index = widget.index;
    final item = index == null
        ? null
        : ref.read(beginnerHomeProvider).recommendations.safeGet(index);
    _nameController = TextEditingController(text: item?.name ?? '');
    _urlController = TextEditingController(text: item?.url ?? '');
    _remarkController = TextEditingController(text: item?.remark ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    _urlController.dispose();
    _remarkController.dispose();
    super.dispose();
  }

  void _save() {
    if (_formKey.currentState?.validate() != true) return;
    final item = RecommendationItem(
      name: _nameController.text.trim(),
      url: _normalizeRecommendationUrl(_urlController.text),
      remark: _remarkController.text.trim(),
    );
    ref.read(beginnerHomeProvider.notifier).update((state) {
      final items = [...state.recommendations];
      final index = widget.index;
      if (index == null) {
        items.add(item);
      } else {
        items[index] = item;
      }
      return state.copyWith(recommendations: items);
    });
    context.safeNestedPop();
    globalState.showNotifier('已保存推荐');
  }

  @override
  Widget build(BuildContext context) {
    return AdaptiveSheetScaffold(
      title: widget.index == null ? '新增推荐' : '编辑推荐',
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: '名称',
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) return '请输入名称';
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _urlController,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: '网址',
                ),
                validator: (value) {
                  if (value == null || !value.trim().isUrl) return '请输入有效网址';
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _remarkController,
                maxLines: 3,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: '备注',
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.save),
                  label: const Text('保存'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
