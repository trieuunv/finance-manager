import '../models/admin_models.dart';
import '../models/service_request.dart';
import 'admin_api_service.dart';

class RequestsApiService {
  static String path(bool admin) => admin ? 'admin/requests' : 'requests';
  static Future<AdminPage<ServiceRequest>> list({
    bool admin = false,
    int page = 1,
    String? type,
    String? status,
    String? assignment,
    String? search,
  }) async => AdminPage.fromJson(
    await AdminApiService.request(
      path(admin),
      query: {
        'page': '$page',
        'type': type,
        'status': status,
        'assignment': assignment,
        'search': search,
      },
    ),
    ServiceRequest.fromJson,
  );
  static Future<ServiceRequest> detail(String id, {bool admin = false}) async =>
      ServiceRequest.fromJson(
        (await AdminApiService.request(
              '${path(admin)}/${Uri.encodeComponent(id)}',
            ))['data']
            as Map<String, dynamic>,
      );
  static Future<void> create(Map<String, dynamic> body) async {
    await AdminApiService.request('requests', method: 'POST', body: body);
  }

  static Future<void> update(
    ServiceRequest request,
    Map<String, dynamic> body,
  ) async {
    await AdminApiService.request(
      'admin/requests/${Uri.encodeComponent(request.id)}',
      method: 'PATCH',
      body: {...body, 'expectedVersion': request.version},
    );
  }
}
