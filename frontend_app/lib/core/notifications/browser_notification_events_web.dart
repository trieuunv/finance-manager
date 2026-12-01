import 'dart:convert';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

@JS('Intl.DateTimeFormat')
extension type _DateTimeFormat._(JSObject _) implements JSObject {
  external factory _DateTimeFormat();
  external _DateTimeFormatOptions resolvedOptions();
}

extension type _DateTimeFormatOptions._(JSObject _) implements JSObject {
  external String get timeZone;
}

String browserDeviceTimeZone() => _DateTimeFormat().resolvedOptions().timeZone;

void initializeBrowserNotificationEvents(void Function(Map<String, dynamic>) onTap, void Function(Map<String, dynamic>) onForeground) {
  web.window.navigator.serviceWorker.addEventListener('message', ((web.Event event) {
    final value = (event as web.MessageEvent).data.dartify();
    if (value is! Map || value['data'] is! Map) return;
    final data = Map<String, dynamic>.from(value['data'] as Map);
    if (value['type'] == 'FINANCE_NOTIFICATION_OPEN') onTap(data);
    if (value['type'] == 'FINANCE_NOTIFICATION_FOREGROUND') onForeground(data);
  }).toJS);
  final uri = Uri.base;
  if (uri.fragment.startsWith('notification=')) {
    try { onTap(Map<String, dynamic>.from(jsonDecode(Uri.decodeComponent(uri.fragment.substring(13))) as Map)); } catch (_) { /* Ignore invalid links. */ }
    web.window.history.replaceState(null, '', '${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}');
  }
}
