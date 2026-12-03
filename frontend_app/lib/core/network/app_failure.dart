import 'dart:async';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../localization/app_strings.dart';

enum FailureKind {
  network,
  timeout,
  server,
  authentication,
  forbidden,
  validation,
  unknown,
}

class AppFailure implements Exception {
  const AppFailure(this.kind, {this.detail});
  final FailureKind kind;
  final String? detail;

  @override
  String toString() => switch (kind) {
    FailureKind.network => 'Không có kết nối. Kiểm tra mạng rồi thử lại.',
    FailureKind.timeout =>
      'Yêu cầu quá thời gian chờ. Kiểm tra dữ liệu trước khi gửi lại.',
    FailureKind.server => 'Dịch vụ đang gián đoạn. Vui lòng thử lại sau.',
    FailureKind.authentication =>
      'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
    FailureKind.forbidden => 'Bạn không có quyền thực hiện thao tác này.',
    FailureKind.validation => detail ?? 'Kiểm tra thông tin rồi thử lại.',
    FailureKind.unknown => 'Không thể hoàn tất thao tác. Vui lòng thử lại.',
  };
}

String errorMessage(BuildContext context, Object error) {
  if (error is AppFailure) return context.tr(error.toString());
  if (error is TimeoutException) {
    return context.tr(const AppFailure(FailureKind.timeout).toString());
  }
  if (error is http.ClientException) {
    return context.tr(const AppFailure(FailureKind.network).toString());
  }
  if (error is FormatException) {
    return context.tr('Phản hồi không hợp lệ. Vui lòng thử lại sau.');
  }
  // Existing domain services supply safe validation/business messages.
  if (error is Exception) {
    return context.tr(
      error
          .toString()
          .replaceFirst('Exception: ', '')
          .replaceFirst('GroupApiException: ', ''),
    );
  }
  return context.tr(const AppFailure(FailureKind.unknown).toString());
}
