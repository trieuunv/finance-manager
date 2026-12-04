import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';
import '../../core/services/storage_service.dart';
import '../../data/models/transaction_filters.dart';
import '../../data/services/saved_search_api_service.dart';

class SaveSearchDialog extends StatefulWidget {
  final TransactionFilters filters;
  final SavedSearch? existing;
  const SaveSearchDialog({super.key, required this.filters, this.existing});
  @override
  State<SaveSearchDialog> createState() => _SaveSearchDialogState();
}

class _SaveSearchDialogState extends State<SaveSearchDialog> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  final _form = GlobalKey<FormState>();
  bool _busy = false;
  Object? _error;
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final token = await StorageService.getToken();
      if (token == null) throw AppFailure(FailureKind.authentication);
      await SavedSearchApiService.save(
        token,
        _name.text,
        widget.filters,
        id: widget.existing?.id,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error;
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: Text(
        context.tr(
          widget.existing == null ? 'Lưu tìm kiếm' : 'Đổi tên tìm kiếm',
        ),
      ),
      content: SizedBox(
        width: 360,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                autofocus: true,
                maxLength: 80,
                enabled: !_busy,
                decoration: InputDecoration(
                  labelText: context.tr('Tên tìm kiếm'),
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? context.tr('Nhập tên tìm kiếm')
                    : null,
                onFieldSubmitted: (_) => _save(),
              ),
              if (_error != null)
                Text(
                  errorMessage(context, _error!),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text(context.tr('Hủy')),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(context.tr(_busy ? 'Đang lưu...' : 'Lưu')),
        ),
      ],
    ),
  );
}

class SavedSearchesDialog extends StatefulWidget {
  const SavedSearchesDialog({super.key});
  @override
  State<SavedSearchesDialog> createState() => _SavedSearchesDialogState();
}

class _SavedSearchesDialogState extends State<SavedSearchesDialog> {
  List<SavedSearch> _searches = [];
  bool _loading = true, _busy = false;
  Object? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final token = await StorageService.getToken();
      if (token == null) throw AppFailure(FailureKind.authentication);
      final searches = await SavedSearchApiService.list(token);
      if (mounted) setState(() => _searches = searches);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _delete(SavedSearch search) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Xóa tìm kiếm đã lưu?')),
        content: Text(search.name),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('Hủy')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('Xóa')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final token = await StorageService.getToken();
      if (token == null) throw AppFailure(FailureKind.authentication);
      await SavedSearchApiService.delete(token, search.id);
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.tr('Tìm kiếm đã lưu')),
    content: SizedBox(
      width: 460,
      child: _loading
          ? const SizedBox(
              height: 80,
              child: Center(child: CircularProgressIndicator()),
            )
          : SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_error != null) ...[
                    Text(
                      errorMessage(context, _error!),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    TextButton(
                      onPressed: _busy ? null : _load,
                      child: Text(context.tr('Thử lại')),
                    ),
                  ],
                  if (_searches.isEmpty && _error == null)
                    Text(
                      context.tr(
                        'Chưa có tìm kiếm đã lưu. Lưu bộ lọc hiện tại để dùng lại.',
                      ),
                    ),
                  for (final search in _searches)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(search.name),
                      onTap: _busy
                          ? null
                          : () => Navigator.pop(context, search.filters),
                      trailing: PopupMenuButton<String>(
                        enabled: !_busy,
                        onSelected: (action) async {
                          if (action == 'delete') {
                            await _delete(search);
                            return;
                          }
                          final changed = await showDialog<bool>(
                            context: context,
                            builder: (_) => SaveSearchDialog(
                              filters: search.filters,
                              existing: search,
                            ),
                          );
                          if (changed == true && mounted) await _load();
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'rename',
                            child: Text(context.tr('Đổi tên')),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text(context.tr('Xóa')),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.tr('Đóng')),
      ),
    ],
  );
}
