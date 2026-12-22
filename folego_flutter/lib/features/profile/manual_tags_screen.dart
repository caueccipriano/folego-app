import 'package:flutter/material.dart';

import '../../core/theme/app_color_tokens.dart';
import '../../data/models/category_tag.dart';
import '../../data/repositories/folego_repository.dart';
import '../../data/repositories/folego_repository_categories.dart';

/// A plain tag catalog: no projects, people, automation or paid feature gates.
class ManualTagsScreen extends StatefulWidget {
  const ManualTagsScreen({
    super.key,
    required this.repository,
    required this.spaceId,
    this.embedded = false,
  });

  final FolegoRepository repository;
  final String spaceId;
  final bool embedded;

  @override
  State<ManualTagsScreen> createState() => _ManualTagsScreenState();
}

class _ManualTagsScreenState extends State<ManualTagsScreen> {
  late Future<List<CategoryTag>> _items;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _items = _load();
  }

  Future<List<CategoryTag>> _load() async =>
      (await widget.repository.listAllCategoryTags(
        widget.spaceId,
      )).where((tag) => tag.type == 'tag').toList();

  void _refresh() => setState(() => _items = _load());

  Future<void> _edit([CategoryTag? existing]) async {
    if (_saving) return;
    final controller = TextEditingController(text: existing?.name ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(existing == null ? 'Nova tag' : 'Editar tag'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nome'),
          onSubmitted: (value) {
            if (value.trim().isNotEmpty) Navigator.pop(context, value.trim());
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              final value = controller.text.trim();
              if (value.isNotEmpty) Navigator.pop(context, value);
            },
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || name == null) return;
    await _mutate(() async {
      if (existing == null) {
        await widget.repository.createCategoryTag(
          spaceId: widget.spaceId,
          name: name,
        );
      } else {
        await widget.repository.updateCategoryTag(
          spaceId: widget.spaceId,
          tagId: existing.id,
          name: name,
          type: 'tag',
          colorHex: existing.colorHex,
        );
      }
    });
  }

  Future<void> _mutate(Future<void> Function() action) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await action();
      if (mounted) _refresh();
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível salvar. Tente novamente.'),
          ),
        );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = FolegoColorTokens.of(context);
    return Scaffold(
      backgroundColor: tokens.fundo,
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        title: const Text('Tags'),
        actions: [
          TextButton.icon(
            onPressed: _saving ? null : () => _edit(),
            icon: const Icon(Icons.add),
            label: const Text('Nova tag'),
          ),
        ],
      ),
      body: FutureBuilder<List<CategoryTag>>(
        future: _items,
        builder: (context, snapshot) {
          if (snapshot.hasError)
            return Center(
              child: TextButton(
                onPressed: _refresh,
                child: const Text('Não carregou. Tentar novamente'),
              ),
            );
          if (!snapshot.hasData)
            return const Center(child: CircularProgressIndicator());
          final tags = snapshot.data!;
          if (tags.isEmpty)
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.label_outline, size: 42),
                    const SizedBox(height: 14),
                    Text(
                      'Você ainda não cadastrou nenhuma tag',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Tags ajudam a identificar e filtrar lançamentos.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _saving ? null : () => _edit(),
                      child: const Text('Criar tag'),
                    ),
                  ],
                ),
              ),
            );
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView.separated(
                padding: const EdgeInsets.all(20),
                itemCount: tags.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final tag = tags[index];
                  return ListTile(
                    leading: const Icon(Icons.label_outline),
                    title: Text(tag.name),
                    subtitle: tag.active ? null : const Text('Arquivada'),
                    onTap: _saving ? null : () => _edit(tag),
                    trailing: TextButton(
                      onPressed: _saving
                          ? null
                          : () => _mutate(
                              () => widget.repository.setCategoryTagActive(
                                spaceId: widget.spaceId,
                                tagId: tag.id,
                                active: !tag.active,
                              ),
                            ),
                      child: Text(tag.active ? 'Arquivar' : 'Reativar'),
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}
