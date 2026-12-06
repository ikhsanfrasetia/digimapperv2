import '../../../core/network/central_api_client.dart';
import '../domain/models/trial_request.dart';

/// Repository for managing trial requests via Central Backend API (`/api/v1/trial-requests`).
class TrialRequestRepository {
  final CentralApiClient _apiClient;

  TrialRequestRepository({required CentralApiClient apiClient})
      : _apiClient = apiClient;

  /// Fetches active published trial packages from public endpoint
  /// `GET /api/v1/public/trial-packages`.
  Future<List<TrialPackageOption>> fetchPublicTrialPackages() async {
    final json = await _apiClient.getJson(
      '/public/trial-packages',
      authenticated: false,
    );
    return TrialPackageOption.parseListFromApi(json);
  }

  /// Fetches the current user's latest trial request (`GET /api/v1/trial-requests/current`).
  /// Returns `null` when the user has not submitted any trial request yet.
  Future<TrialRequest?> fetchCurrentTrialRequest() async {
    try {
      final json = await _apiClient.getJson('/trial-requests/current');
      if (json.isEmpty) return null;
      if (json.containsKey('data') && json['data'] == null) {
        return null;
      }
      if (json.containsKey('trial_request') && json['trial_request'] == null) {
        return null;
      }
      final req = TrialRequest.fromApiJson(json);
      if (req.requestId.isEmpty && req.customerName.isEmpty) {
        return null;
      }
      return req;
    } on ApiException catch (e) {
      if (e.isNotFound) return null;
      rethrow;
    }
  }

  /// Submits a new trial request (`POST /api/v1/trial-requests`).
  Future<TrialRequest> submitTrialRequest(TrialRequest request) async {
    if (request.requestedDurationDays < 1) {
      throw ArgumentError('Durasi permohonan harus minimal 1 hari.');
    }

    final response = await _apiClient.postJson(
      '/trial-requests',
      body: request.toApiCreatePayload(),
    );

    final parsed = TrialRequest.fromApiJson(response);
    if (parsed.customerName.isEmpty) {
      return request;
    }
    return parsed;
  }
}
