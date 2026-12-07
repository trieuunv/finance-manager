import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';
import '../../data/services/admin_api_service.dart';
import '../widgets/load_error.dart';

typedef AdminAccessCheck = Future<bool> Function(Object error);

enum AdminMutationOutcome { applied, check, cancelled }

Color adminCategoryColor(String value) {
  var hex = value.replaceFirst('#', '');
  if (hex.length == 3) hex = hex.split('').map((part) => '$part$part').join();
  if (hex.length == 6) hex = 'FF$hex';
  return Color(int.tryParse(hex, radix: 16) ?? 0xFF0369A1);
}

String adminActionLabel(BuildContext context, String action) => context.tr(
  const {
        'USER_ROLE_CHANGED': 'Đổi vai trò tài khoản',
        'USER_STATUS_CHANGED': 'Đổi trạng thái tài khoản',
        'USER_PROFILE_UPDATED': 'Cập nhật hồ sơ tài khoản',
        'SERVICE_REQUEST_UPDATED': 'Cập nhật yêu cầu người dùng',
        'USER_SESSIONS_REVOKED': 'Thu hồi phiên đăng nhập',
        'SYSTEM_CATEGORY_CREATED': 'Tạo danh mục hệ thống',
        'SYSTEM_CATEGORY_UPDATED': 'Cập nhật danh mục hệ thống',
        'EXCHANGE_RATE_UPDATED': 'Cập nhật tỷ giá',
        'SUPER_ADMIN_BOOTSTRAPPED': 'Khởi tạo quản trị viên',
      }[action] ??
      action,
);

class AdminBadge extends StatelessWidget {
  final String value;
  const AdminBadge(this.value, {super.key});
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = context.tr(
      const {
            'ACTIVE': 'Đang hoạt động',
            'SUSPENDED': 'Tạm khóa',
            'VERIFIED': 'Đã xác minh',
            'UNVERIFIED': 'Chưa xác minh',
            'ARCHIVED': 'Đã lưu trữ',
          }[value] ??
          value,
    );
    final caution = ['SUSPENDED', 'UNVERIFIED', 'ARCHIVED'].contains(value);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: caution ? scheme.tertiaryContainer : scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: caution
              ? scheme.onTertiaryContainer
              : scheme.onSecondaryContainer,
        ),
      ),
    );
  }
}

class AdminSectionTitle extends StatelessWidget {
  final String title, subtitle;
  final Widget? action;
  const AdminSectionTitle({
    super.key,
    required this.title,
    required this.subtitle,
    this.action,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 12,
      spacing: 24,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.tr(title),
                style: Theme.of(context).textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Text(
                context.tr(subtitle),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        ?action,
      ],
    ),
  );
}

class AdminSearchField extends StatefulWidget {
  final String value, label;
  final ValueChanged<String> onSearch;
  const AdminSearchField({
    super.key,
    required this.value,
    required this.label,
    required this.onSearch,
  });
  @override
  State<AdminSearchField> createState() => _AdminSearchFieldState();
}

class _AdminSearchFieldState extends State<AdminSearchField> {
  late final _text = TextEditingController(text: widget.value);
  Timer? _debounce;
  @override
  void didUpdateWidget(covariant AdminSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && _text.text != widget.value) {
      _text.text = widget.value;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _text,
    maxLength: 100,
    decoration: InputDecoration(
      labelText: context.tr(widget.label),
      counterText: '',
      prefixIcon: const Icon(Icons.search),
      suffixIcon: _text.text.isEmpty
          ? null
          : IconButton(
              tooltip: context.tr('Xóa từ khóa'),
              icon: const Icon(Icons.clear),
              onPressed: () {
                _debounce?.cancel();
                setState(_text.clear);
                widget.onSearch('');
              },
            ),
    ),
    onChanged: (value) {
      setState(() {});
      _debounce?.cancel();
      _debounce = Timer(
        const Duration(milliseconds: 300),
        () => widget.onSearch(value.trim()),
      );
    },
    onSubmitted: (value) {
      _debounce?.cancel();
      widget.onSearch(value.trim());
    },
  );
}

class AdminLoad<T> extends StatefulWidget {
  final Object queryKey;
  final int revision;
  final Future<T> Function() load;
  final Widget Function(T data) builder;
  final AdminAccessCheck onAccessError;
  const AdminLoad({
    super.key,
    required this.queryKey,
    required this.revision,
    required this.load,
    required this.builder,
    required this.onAccessError,
  });
  @override
  State<AdminLoad<T>> createState() => _AdminLoadState<T>();
}

class _AdminLoadState<T> extends State<AdminLoad<T>> {
  T? _data;
  Object? _error;
  bool _busy = true;
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AdminLoad<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.queryKey != widget.queryKey ||
        oldWidget.revision != widget.revision) {
      _load();
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _busy = true;
      _error = null;
      _data = null;
    });
    try {
      final data = await widget.load();
      if (mounted && generation == _generation) setState(() => _data = data);
    } catch (error) {
      if (!mounted || generation != _generation) return;
      if (error is AdminApiException && error.accessError) {
        await widget.onAccessError(error);
      }
      if (mounted && generation == _generation) setState(() => _error = error);
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _busy
      ? const Center(child: CircularProgressIndicator())
      : _error != null
      ? LoadError(error: _error!, onRetry: _load)
      : widget.builder(_data as T);
}

class AdminPagination extends StatelessWidget {
  final int page, total, totalPages;
  final ValueChanged<int> onPage;
  const AdminPagination({
    super.key,
    required this.page,
    required this.total,
    required this.totalPages,
    required this.onPage,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Wrap(
      spacing: 16,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          context.tr('{0} bản ghi · Trang {1}/{2}', [
            total,
            page,
            totalPages == 0 ? 1 : totalPages,
          ]),
        ),
        OutlinedButton.icon(
          onPressed: page > 1 ? () => onPage(page - 1) : null,
          icon: const Icon(Icons.chevron_left),
          label: Text(context.tr('Trước')),
        ),
        OutlinedButton.icon(
          onPressed: page < totalPages ? () => onPage(page + 1) : null,
          icon: const Icon(Icons.chevron_right),
          label: Text(context.tr('Tiếp')),
        ),
      ],
    ),
  );
}

class AdminEmpty extends StatelessWidget {
  final String message;
  const AdminEmpty(this.message, {super.key});
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(context.tr(message), textAlign: TextAlign.center),
    ),
  );
}

class AdminMutationDialog extends StatefulWidget {
  final String title, explanation;
  final Widget Function(BuildContext context, bool enabled) fields;
  final Future<void> Function(String reason) submit;
  final AdminAccessCheck onAccessError;
  final bool requireReason;
  const AdminMutationDialog({
    super.key,
    required this.title,
    required this.explanation,
    required this.fields,
    required this.submit,
    required this.onAccessError,
    this.requireReason = true,
  });
  @override
  State<AdminMutationDialog> createState() => _AdminMutationDialogState();
}

class _AdminMutationDialogState extends State<AdminMutationDialog> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  bool _busy = false, _uncertain = false, _conflict = false;
  Object? _error;
  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.submit(_reason.text.trim());
      if (mounted) Navigator.pop(context, AdminMutationOutcome.applied);
    } catch (error) {
      if (!mounted) return;
      if (error is AdminApiException && error.accessError) {
        Navigator.pop(context, AdminMutationOutcome.check);
        await widget.onAccessError(error);
        return;
      }
      setState(() {
        _error = error;
        _conflict = error is AdminApiException && error.status == 409;
        _uncertain =
            error is! AdminApiException ||
            error.status >= 500 ||
            error.status == 409;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy && !_uncertain,
    child: AlertDialog(
      title: Text(context.tr(widget.title)),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(widget.explanation),
                const SizedBox(height: 20),
                widget.fields(context, !_busy && !_uncertain),
                if (widget.requireReason) ...[
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _reason,
                    enabled: !_busy && !_uncertain,
                    maxLength: 500,
                    minLines: 2,
                    maxLines: 4,
                    decoration: InputDecoration(
                      labelText: context.tr('Lý do thay đổi'),
                    ),
                    validator: (value) => (value?.trim().length ?? 0) < 3
                        ? context.tr('Nhập lý do từ 3 đến 500 ký tự')
                        : null,
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      errorMessage(context, _error!),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
                if (_uncertain && !_conflict)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      context.tr(
                        'Chưa nhận được xác nhận. Kiểm tra dữ liệu và nhật ký trước khi gửi lại.',
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy
              ? null
              : () => Navigator.pop(
                  context,
                  _uncertain
                      ? AdminMutationOutcome.check
                      : AdminMutationOutcome.cancelled,
                ),
          child: Text(context.tr('Đóng')),
        ),
        FilledButton(
          onPressed: _busy
              ? null
              : _uncertain
              ? () => Navigator.pop(context, AdminMutationOutcome.check)
              : _submit,
          child: Text(
            context.tr(
              _busy
                  ? 'Đang lưu...'
                  : _conflict
                  ? 'Tải lại dữ liệu'
                  : _uncertain
                  ? 'Kiểm tra kết quả'
                  : 'Xác nhận',
            ),
          ),
        ),
      ],
    ),
  );
}

Future<AdminMutationOutcome?> showAdminMutation(
  BuildContext context,
  AdminMutationDialog dialog,
) => showDialog<AdminMutationOutcome>(
  context: context,
  barrierDismissible: false,
  builder: (_) => dialog,
);

class AdminPanel extends StatelessWidget {
  final String title;
  final Widget child;
  const AdminPanel({super.key, required this.title, required this.child});
  @override
  Widget build(BuildContext context) => Card(
    elevation: 0,
    margin: EdgeInsets.zero,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.tr(title),
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    ),
  );
}
