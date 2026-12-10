import 'package:dio/dio.dart';
import '../models/assignment.dart';
import '../models/bus_wash.dart';
import 'api_client.dart';
import 'api_exception.dart';

class JobService {
  JobService._();

  static final JobService instance = JobService._();

  Dio get _dio => ApiClient.dio;

  Future<List<BusWash>> fetchJobs({int limit = 100, int? branchId}) async {
    try {
      final res = await _dio.get(
        '/jobs',
        queryParameters: {
          'limit': limit,
          if (branchId != null) 'branch_id': branchId,
        },
      );
      final body = res.data as Map<String, dynamic>;
      return (body['data'] as List)
          .cast<Map<String, dynamic>>()
          .map(BusWash.fromJson)
          .toList();
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  Future<BusWash> createJob({
    required String unitId,
    required String serviceTypeId,
    String? initialNote,
  }) async {
    try {
      final res = await _dio.post(
        '/jobs',
        data: {
          'unit_id': unitId,
          'service_type_id': serviceTypeId,
          if (initialNote != null && initialNote.isNotEmpty)
            'initial_condition_notes': initialNote,
        },
      );
      final body = res.data as Map<String, dynamic>;
      return BusWash.fromJson(body['job'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  Future<BusWash> createBackdatedJob({
    required String unitId,
    required String serviceTypeId,
    required String enteredAt,
    required String exitedAt,
    String? initialNote,
    List<String> checklistItemIds = const [],
  }) async {
    try {
      final res = await _dio.post(
        '/jobs/backdated',
        data: {
          'unit_id': unitId,
          'service_type_id': serviceTypeId,
          'entered_at': enteredAt,
          'exited_at': exitedAt,
          'checklist_item_ids': checklistItemIds,
          if (initialNote != null && initialNote.isNotEmpty)
            'initial_condition_notes': initialNote,
        },
      );
      final body = res.data as Map<String, dynamic>;
      return BusWash.fromJson(body['job'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  Future<JobAssignment> fetchAssignment(String jobId) async {
    try {
      final res = await _dio.get('/jobs/$jobId');
      final body = res.data as Map<String, dynamic>;
      final job = body['job'] as Map<String, dynamic>;
      final rawIds = (body['pegawai_ids'] as List?) ?? const [];

      return JobAssignment(
        pegawaiIds: rawIds.cast<String>(),
        instructions: (job['instructions'] as String?) ?? '',
      );
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  Future<BusWash> assignJob({
    required String jobId,
    required List<String> pegawaiIds,
    String instructions = '',
  }) async {
    try {
      final res = await _dio.post(
        '/jobs/$jobId/assign',
        data: {'pegawai_ids': pegawaiIds, 'instructions': instructions},
      );
      final body = res.data as Map<String, dynamic>;
      return BusWash.fromJson(body['job'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }
}
