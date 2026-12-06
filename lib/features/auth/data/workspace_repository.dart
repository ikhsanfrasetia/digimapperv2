import '../../../core/network/central_api_client.dart';
import '../domain/models/customer_workspace.dart';

/// Repository for `GET /api/v1/customer/workspace`.
class WorkspaceRepository {
  final CentralApiClient _apiClient;

  WorkspaceRepository({required CentralApiClient apiClient})
      : _apiClient = apiClient;

  /// Fetches the active user's workspace & license/subscription details.
  /// Returns `null` when the user has no workspace yet (`404`).
  Future<CustomerWorkspace?> fetchWorkspace() async {
    try {
      final json = await _apiClient.getJson('/customer/workspace');
      final data = json['data'];
      if (json.isEmpty || (json.containsKey('data') && data == null)) {
        return null;
      }
      final workspace = CustomerWorkspace.fromApiJson(json);
      if (workspace.organizationId.isEmpty &&
          workspace.licenseId == null &&
          workspace.expiresAt == null &&
          workspace.licenseStatus.toUpperCase() != 'ACTIVE') {
        return null;
      }
      return workspace;
    } on ApiException catch (e) {
      if (e.isNotFound) return null;
      rethrow;
    }
  }
}
