import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';

import 'package:flutter/material.dart';

import '../../data/models/group_model.dart';
import '../../data/services/group_api_service.dart';
import '../widgets/group_form_dialog.dart';
import 'group_detail_screen.dart';

class GroupsScreen extends StatefulWidget {
  final String userId;
  const GroupsScreen({super.key, required this.userId});
  @override
  State<GroupsScreen> createState() => _GroupsScreenState();
}

class _GroupsScreenState extends State<GroupsScreen>
    with WidgetsBindingObserver {
  List<GroupModel> _groups = [];
  List<Map<String, dynamic>> _invitations = [];
  bool _loading = true;
  bool _busy = false;
  Object? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    try {
      final result = await Future.wait([
        GroupApiService.request(''),
        GroupApiService.request('invitations'),
      ]);
      if (!mounted || generation != _generation) return;
      setState(() {
        _groups = groupRows(result[0]).map(GroupModel.fromJson).toList();
        _invitations = groupRows(result[1]);
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (mounted && generation == _generation) {
        setState(() {
          _error = error;
          _loading = false;
        });
      }
    }
  }

  Future<void> _respond(String id, bool accept) async {
    setState(() => _busy = true);
    try {
      await GroupApiService.request(
        'invitations/$id${accept ? '/accept' : ''}',
        method: accept ? 'POST' : 'DELETE',
      );
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(context.tr('Gia đình & Nhóm')),
      actions: [
        IconButton(
          tooltip: context.tr('Làm mới'),
          onPressed: _busy ? null : _load,
          icon: Icon(Icons.refresh),
        ),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      icon: Icon(Icons.group_add),
      label: Text(context.tr('Tạo nhóm')),
      onPressed: () async {
        if (await showGroupForm(context, action: GroupAction.create) == true) {
          await _load();
        }
      },
    ),
    body: _loading
        ? Center(child: CircularProgressIndicator())
        : _error != null
        ? Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  errorMessage(context, _error!),
                  textAlign: TextAlign.center,
                ),
                TextButton(
                  onPressed: _load,
                  child: Text(context.tr('Thử lại')),
                ),
              ],
            ),
          )
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                Text(
                  context.tr('Cùng quản lý quỹ và chi tiêu'),
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    context.tr(
                      'Chỉ dữ liệu trong nhóm được chia sẻ. Ví và giao dịch cá nhân của bạn vẫn riêng tư. Xác minh email trong Hồ sơ để nhận lời mời.',
                    ),
                  ),
                ),
                if (_invitations.isNotEmpty) ...[
                  Text(
                    context.tr('Lời mời đang chờ'),
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (final invitation in _invitations)
                    Card(
                      child: Padding(
                        padding: EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${invitation['group']['name']}',
                              style: TextStyle(fontSize: 18),
                            ),
                            Text(
                              context.tr('Hết hạn: {0}', [
                                invitation['expiresAt'].toString().substring(
                                  0,
                                  10,
                                ),
                              ]),
                            ),
                            Row(
                              children: [
                                TextButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _respond(invitation['id'], false),
                                  child: Text(context.tr('Từ chối')),
                                ),
                                FilledButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _respond(invitation['id'], true),
                                  child: Text('Tham gia'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
                if (_groups.isEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Column(
                      children: [
                        Icon(Icons.groups_outlined, size: 64),
                        SizedBox(height: 16),
                        Text(
                          context.tr(
                            'Bạn chưa tham gia nhóm nào.\nTạo nhóm hoặc chấp nhận lời mời để bắt đầu.',
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                for (final group in _groups)
                  Card(
                    child: ListTile(
                      leading: CircleAvatar(child: Icon(Icons.groups)),
                      title: Text(group.name),
                      subtitle: Text(
                        '${group.currency} • ${group.ownerId == widget.userId ? context.tr('Chủ nhóm') : context.tr('Thành viên')}',
                      ),
                      trailing: Icon(Icons.chevron_right),
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => GroupDetailScreen(
                              groupId: group.id,
                              userId: widget.userId,
                            ),
                          ),
                        );
                        await _load();
                      },
                    ),
                  ),
              ],
            ),
          ),
  );
}
