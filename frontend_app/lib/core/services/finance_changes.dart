import 'dart:async';

import 'package:flutter/material.dart';

/// Shared invalidation for every successful financial mutation, including imports.
class FinanceChanges {
  static final revision = ValueNotifier<int>(0);
  static void publish() => revision.value++;
}

mixin FinanceRefresh<T extends StatefulWidget> on State<T> {
  Future<void> refreshFinance();
  @override
  void initState() {
    super.initState();
    FinanceChanges.revision.addListener(_changed);
  }

  void _changed() {
    if (mounted) unawaited(refreshFinance());
  }

  @override
  void dispose() {
    FinanceChanges.revision.removeListener(_changed);
    super.dispose();
  }
}
