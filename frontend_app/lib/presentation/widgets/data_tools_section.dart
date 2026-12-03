import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';

import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import '../../core/network/api_client.dart';

import '../../core/constants/api_constants.dart';
import '../../core/network/api_headers.dart';
import '../../core/services/storage_service.dart';
import '../../data/services/auth_api_service.dart';
import 'google_sign_in_button.dart';

class DataToolsSection extends StatefulWidget {
  final String email;
  final bool appleLinked;
  final bool googleLinked;
  final VoidCallback onDeleted;
  const DataToolsSection({
    super.key,
    required this.email,
    required this.appleLinked,
    required this.googleLinked,
    required this.onDeleted,
  });

  @override
  State<DataToolsSection> createState() => _DataToolsSectionState();
}

class _DataToolsSectionState extends State<DataToolsSection> {
  bool _busy = false;
  String _format = 'csv';
  String? _walletId;
  String? _exportWallet;
  final _startDate = TextEditingController();
  final _endDate = TextEditingController();
  List<Map<String, dynamic>> _wallets = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadWallets();
  }

  Future<Map<String, dynamic>> _request(
    String route, {
    String method = 'GET',
    Object? body,
    Map<String, String>? query,
  }) async {
    final token = await StorageService.getToken();
    if (token == null) throw const AppFailure(FailureKind.authentication);
    final uri = Uri.parse('${ApiConstants.baseUrl}/data/$route')
        .replace(queryParameters: query);
    final headers = ApiHeaders.auth(token);
    final response = switch (method) {
      'POST' => await ApiClient.shared.post(
        uri,
        headers: headers,
        body: jsonEncode(body),
      ),
      'DELETE' => await ApiClient.shared.delete(
        uri,
        headers: headers,
        body: jsonEncode(body),
      ),
      _ => await ApiClient.shared.get(uri, headers: headers),
    };
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = decoded is Map ? decoded['message'] : null;
      throw Exception(
        message is List ? message.join(', ') : message ?? 'Yêu cầu thất bại',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw Exception('Phản hồi API không hợp lệ');
    }
    return decoded;
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) {
        setState(() => _error = errorMessage(context, e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadWallets() async {
    try {
      final token = await StorageService.getToken();
      final response = await ApiClient.shared.get(
        Uri.parse(ApiConstants.wallets),
        headers: ApiHeaders.auth(token!),
      );
      if (response.statusCode == 200) {
        final list =
            (jsonDecode(utf8.decode(response.bodyBytes)) as Map)['data']
                as List;
        if (mounted) {
          setState(() {
            _wallets = list.cast<Map<String, dynamic>>();
            _walletId ??= _wallets.isEmpty
                ? null
                : _wallets.first['id'] as String;
          });
        }
      }
    } catch (_) {
      /* Reported when the user starts an import. */
    }
  }

  Future<void> _download(
    String route,
    String name,
    String extension, {
    Map<String, String>? query,
  }) async {
    final result = await _request(route, query: query);
    final content = result['content'];
    if (content is! String) throw Exception('Tệp xuất không hợp lệ');
    final bytes = result['encoding'] == 'base64'
        ? base64Decode(content)
        : utf8.encode(content);
    await FileSaver.instance.saveFile(
      name: name,
      bytes: Uint8List.fromList(bytes),
      fileExtension: extension,
      mimeType: MimeType.other,
    );
  }

  @override
  void dispose() {
    _startDate.dispose();
    _endDate.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    final files = await FilePicker.pickFiles(allowedExtensions: ['json']);
    if (files.isEmpty) return;
    final bytes = await files.first.readAsBytes();
    if (!mounted) return;
    final backup = jsonDecode(utf8.decode(bytes));
    if (backup is! Map<String, dynamic> ||
        backup['format'] != 'finance-manager-backup') {
      throw Exception('Tệp backup không đúng định dạng');
    }
    final strategy = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Khôi phục backup')),
        content: Text(
          context.tr(
            'Hợp nhất sẽ cập nhật bản ghi trùng ID và giữ dữ liệu khác. Thay thế sẽ xóa toàn bộ dữ liệu hiện tại trước khi phục hồi.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('Hủy')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'merge'),
            child: Text(context.tr('Hợp nhất')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'replace'),
            child: Text(context.tr('Thay thế')),
          ),
        ],
      ),
    );
    if (strategy == null) return;
    await _request(
      'backup/import',
      method: 'POST',
      body: {...backup, 'strategy': strategy},
    );
    if (mounted) {
      _notice(
        context.tr('Đã khôi phục backup ({0})', [
          strategy == 'merge' ? context.tr('hợp nhất') : context.tr('thay thế'),
        ]),
      );
    }
  }

  Future<void> _importCsv() async {
    if (_walletId == null) {
      throw Exception('Tạo hoặc chọn một ví trước khi nhập CSV');
    }
    final files = await FilePicker.pickFiles(allowedExtensions: ['csv']);
    if (files.isEmpty) return;
    final csv = utf8.decode(
      await files.first.readAsBytes(),
      allowMalformed: true,
    );
    if (!mounted) return;
    final first = csv.replaceFirst('\uFEFF', '').split(RegExp(r'\r?\n')).first;
    final headers = first
        .split(',')
        .map((v) => v.trim().replaceAll('"', '').toLowerCase())
        .toList();
    int findHeader(List<String> names) =>
        headers.indexWhere((h) => names.any(h.contains));
    final guesses = <String, int>{
      'date': findHeader(['date', 'ngày', 'ngay']),
      'amount': findHeader(['amount', 'số tiền', 'so tien', 'value']),
      'type': findHeader(['type', 'loại', 'loai']),
      'note': findHeader(['note', 'description', 'ghi chú', 'ghi chu', 'memo']),
      'category': findHeader([
        'category',
        'danh mục',
        'danh muc',
        'category name',
      ]),
    };
    final mapping = <String, dynamic>{};
    String dateFormat = 'YMD';
    String decimalSeparator = '.';
    final selected = Map<String, int?>.from(
      guesses.map((k, v) => MapEntry(k, v < 0 ? null : v)),
    );
    final configured = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text(context.tr('Ghép cột sao kê')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in {
                  'date': context.tr('Ngày'),
                  'amount': context.tr('Số tiền'),
                  'type': context.tr('Loại giao dịch'),
                  'note': context.tr('Ghi chú'),
                  'category': context.tr('Danh mục (khớp tên trong ứng dụng)'),
                }.entries)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 4),
                    child: DropdownButtonFormField<int?>(
                      initialValue: selected[entry.key],
                      decoration: InputDecoration(labelText: entry.value),
                      items: [
                        DropdownMenuItem<int?>(
                          value: null,
                          child: Text(context.tr('Bỏ qua')),
                        ),
                        for (var i = 0; i < headers.length; i++)
                          DropdownMenuItem<int?>(
                            value: i,
                            child: Text(
                              headers[i].isEmpty
                                  ? context.tr('Cột {0}', [i + 1])
                                  : headers[i],
                            ),
                          ),
                      ],
                      onChanged: (v) =>
                          setDialog(() => selected[entry.key] = v),
                    ),
                  ),
                DropdownButtonFormField<String>(
                  initialValue: dateFormat,
                  decoration: InputDecoration(
                    labelText: context.tr('Định dạng ngày'),
                  ),
                  items: [
                    DropdownMenuItem(value: 'YMD', child: Text('YYYY-MM-DD')),
                    DropdownMenuItem(value: 'DMY', child: Text('DD/MM/YYYY')),
                    DropdownMenuItem(value: 'MDY', child: Text('MM/DD/YYYY')),
                  ],
                  onChanged: (v) => setDialog(() => dateFormat = v!),
                ),
                DropdownButtonFormField<String>(
                  initialValue: decimalSeparator,
                  decoration: InputDecoration(
                    labelText: context.tr('Dấu thập phân'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: '.',
                      child: Text(context.tr('Dấu chấm: 1,234.56')),
                    ),
                    DropdownMenuItem(
                      value: ',',
                      child: Text(context.tr('Dấu phẩy: 1.234,56')),
                    ),
                  ],
                  onChanged: (v) => setDialog(() => decimalSeparator = v!),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.tr('Hủy')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(context.tr('Xem trước')),
            ),
          ],
        ),
      ),
    );
    if (configured != true) return;
    for (final key in ['date', 'amount', 'type', 'note', 'category']) {
      if (selected[key] != null) mapping[key] = selected[key];
    }
    if (!mapping.containsKey('date') || !mapping.containsKey('amount')) {
      throw Exception(
        'Không nhận diện được cột ngày và số tiền trong tiêu đề CSV',
      );
    }
    final request = {
      'csv': csv,
      'walletId': _walletId,
      'mapping': mapping,
      'dateFormat': dateFormat,
      'decimalSeparator': decimalSeparator,
    };
    final preview = await _request(
      'transactions/import/preview',
      method: 'POST',
      body: request,
    );
    if (!mounted) return;
    final previewRows = (preview['preview'] as List)
        .cast<Map<String, dynamic>>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Xem trước CSV')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.tr('Dòng hợp lệ: {0} · Lỗi: {1}\nVí: {2}', [
                  preview['validCount'],
                  preview['errorCount'],
                  _wallets.firstWhere((w) => w['id'] == _walletId)['name'],
                ]),
              ),
              SizedBox(height: 8),
              for (final row in previewRows.take(8))
                Text(
                  context.tr('Dòng {0}: {1} · {2} · {3}{4}', [
                    row['line'],
                    row['date'],
                    row['type'],
                    row['amount'],
                    row['error'] == null ? '' : ' — ${row['error']}',
                  ]),
                  style: TextStyle(
                    fontSize: 12,
                    color: row['error'] == null ? null : Colors.red,
                  ),
                ),
              SizedBox(height: 8),
              Text(
                context.tr(
                  'Chỉ nhập khi tất cả dòng đều hợp lệ. Các dòng trùng ngày, loại, số tiền và ghi chú trong cùng ví sẽ bị bỏ qua.',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('Hủy')),
          ),
          FilledButton(
            onPressed: preview['errorCount'] == 0
                ? () => Navigator.pop(context, true)
                : null,
            child: Text(context.tr('Nhập dữ liệu')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final result = await _request(
      'transactions/import',
      method: 'POST',
      body: request,
    );
    if (mounted) {
      _notice(result['message']?.toString() ?? context.tr('Đã nhập'));
    }
  }

  Future<void> _deleteAccount() async {
    final email = TextEditingController();
    final password = TextEditingController();
    String? googleIdToken;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Xóa tài khoản vĩnh viễn')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              context.tr(
                'Dữ liệu máy chủ sẽ bị xóa. Hãy tải backup trước nếu cần giữ lại.',
              ),
            ),
            TextField(
              controller: email,
              decoration: InputDecoration(
                labelText: context.tr('Nhập email tài khoản'),
              ),
            ),
            if (widget.googleLinked && GoogleSignInButton.isPlatformSupported)
              GoogleSignInButton(
                onIdToken: (token) async => googleIdToken = token,
                onError: (error) => _notice(errorMessage(context, error)),
              ),
            TextField(
              controller: password,
              obscureText: true,
              decoration: InputDecoration(
                labelText: context.tr('Mật khẩu hiện tại'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('Hủy')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: Text(context.tr('Xóa tài khoản')),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      email.dispose();
      password.dispose();
      return;
    }
    if (email.text.trim().toLowerCase() != widget.email.toLowerCase()) {
      email.dispose();
      password.dispose();
      throw Exception('Email xác nhận không khớp');
    }
    final proof = password.text.isNotEmpty
        ? {'currentPassword': password.text}
        : (widget.appleLinked
              ? await AuthApiService.appleDeletionProof()
              : widget.googleLinked && googleIdToken != null
              ? {'googleIdToken': googleIdToken!}
              : <String, String>{});
    if (proof.isEmpty) {
      email.dispose();
      password.dispose();
      throw Exception(
        widget.googleLinked
            ? 'Hãy đăng nhập Google hoặc nhập mật khẩu để xác minh'
            : 'Nhập mật khẩu hiện tại để xác minh',
      );
    }
    await _request(
      'account',
      method: 'DELETE',
      body: {'confirmEmail': email.text.trim(), ...proof},
    );
    email.dispose();
    password.dispose();
    await StorageService.clearAuthData();
    if (mounted) widget.onDeleted();
  }

  void _notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Divider(),
      Text(
        context.tr('Dữ liệu & quyền riêng tư'),
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
      SizedBox(height: 8),
      if (_busy) LinearProgressIndicator(),
      if (_error != null) Text(_error!, style: TextStyle(color: Colors.red)),
      DropdownButtonFormField<String?>(
        initialValue: _exportWallet,
        decoration: InputDecoration(labelText: context.tr('Lọc theo ví')),
        items: [
          DropdownMenuItem<String?>(
            value: null,
            child: Text(context.tr('Tất cả ví')),
          ),
          ..._wallets.map(
            (w) => DropdownMenuItem<String?>(
              value: w['id'] as String,
              child: Text(w['name'] as String),
            ),
          ),
        ],
        onChanged: _busy ? null : (v) => setState(() => _exportWallet = v),
      ),
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: _startDate,
              decoration: InputDecoration(
                labelText: context.tr('Từ ngày (YYYY-MM-DD)'),
              ),
            ),
          ),
          SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: _endDate,
              decoration: InputDecoration(
                labelText: context.tr('Đến ngày (YYYY-MM-DD)'),
              ),
            ),
          ),
        ],
      ),
      DropdownButtonFormField<String>(
        initialValue: _format,
        decoration: InputDecoration(
          labelText: context.tr('Định dạng xuất giao dịch'),
        ),
        items: [
          DropdownMenuItem(value: 'csv', child: Text('CSV')),
          DropdownMenuItem(value: 'xlsx', child: Text('Excel (.xlsx)')),
          DropdownMenuItem(value: 'pdf', child: Text('PDF')),
        ],
        onChanged: _busy ? null : (v) => setState(() => _format = v!),
      ),
      _action(
        context.tr('Tải giao dịch đã lọc'),
        () => _run(
          () => _download(
            'transactions/export',
            'transactions',
            _format,
            query: {
              'format': _format,
              ...?(_exportWallet == null ? null : {'walletId': _exportWallet!}),
              ...?(_startDate.text.trim().isEmpty
                  ? null
                  : {'startDate': _startDate.text.trim()}),
              ...?(_endDate.text.trim().isEmpty
                  ? null
                  : {'endDate': _endDate.text.trim()}),
            },
          ),
        ),
      ),
      _action(
        context.tr('Tải toàn bộ dữ liệu cá nhân (backup JSON)'),
        () => _run(() => _download('backup', 'finance-manager-backup', 'json')),
      ),
      _action(context.tr('Khôi phục backup JSON'), () => _run(_restore)),
      if (_wallets.isNotEmpty)
        DropdownButtonFormField<String>(
          initialValue: _walletId,
          decoration: InputDecoration(labelText: context.tr('Ví để nhập CSV')),
          items: _wallets
              .map(
                (w) => DropdownMenuItem(
                  value: w['id'] as String,
                  child: Text('${w['name']} (${w['currency']})'),
                ),
              )
              .toList(),
          onChanged: _busy ? null : (v) => setState(() => _walletId = v),
        ),
      _action(
        context.tr('Nhập sao kê CSV (xem trước trước khi ghi)'),
        () => _run(_importCsv),
      ),
      _action(
        context.tr('Xóa tài khoản và dữ liệu'),
        () => _run(_deleteAccount),
        danger: true,
      ),
      Text(
        context.tr(
          'Xóa tài khoản cần xác nhận email và mật khẩu hiện tại. URL ảnh/biên lai bên ngoài không do ứng dụng lưu trữ sẽ không thể bị xóa từ máy chủ của họ.',
        ),
        style: TextStyle(fontSize: 12),
      ),
    ],
  );

  Widget _action(
    String label,
    Future<void> Function() action, {
    bool danger = false,
  }) => Padding(
    padding: EdgeInsets.symmetric(vertical: 4),
    child: OutlinedButton(
      onPressed: _busy ? null : action,
      style: danger
          ? OutlinedButton.styleFrom(foregroundColor: Colors.red)
          : null,
      child: Text(label),
    ),
  );
}
