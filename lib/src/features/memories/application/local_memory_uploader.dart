import 'dart:async';
import 'dart:io';

import '../../../core/database/database_service.dart';
import '../../../core/network/api_availability.dart';
import '../../../core/services/logger_service.dart';
import '../../../core/session/account_session.dart';
import '../data/local_memory_store.dart';
import '../data/models/memory_model.dart';
import '../data/models/upload_outcome.dart';
import '../data/repositories/memory_repository.dart';

/// Moves the photos a guest added into the account they signed in to.
///
/// Runs after each sync, because a photo can only go up once its trip exists on
/// the server. A photo that cannot go up stays on the phone and in the trip;
/// nothing is deleted locally until the server has it.
class LocalMemoryUploader {
  LocalMemoryUploader._();
  static final LocalMemoryUploader _instance = LocalMemoryUploader._();
  factory LocalMemoryUploader() => _instance;

  final LocalMemoryStore _store = LocalMemoryStore();
  final StreamController<String> _uploaded =
      StreamController<String>.broadcast();

  bool _running = false;
  String? _uploadingId;

  /// What the server refused for good this session. Sending it again on every
  /// sync would spend the user's data on the same answer.
  final Set<String> _refused = {};
  int _refusedGeneration = -1;

  /// Emits a trip id whenever one of its photos has reached the account.
  Stream<String> get uploaded => _uploaded.stream;

  bool isUploading(String memoryId) => _uploadingId == memoryId;

  Future<void> run({MemoryRepository? repository}) async {
    if (_running || !ApiAvailability.canReachApi) return;
    _running = true;

    final scope = AccountSession().capture();
    if (_refusedGeneration != scope.generation) {
      _refused.clear();
      _refusedGeneration = scope.generation;
    }

    try {
      final api = repository ?? MemoryRepository();
      final fullTrips = <String>{};

      for (final memory in await _store.getAll()) {
        if (!scope.isCurrent) return;
        if (_refused.contains(memory.id)) continue;
        if (fullTrips.contains(memory.tripId)) continue;

        final trip = await DatabaseService().database.tripsDao.getById(
          memory.tripId,
        );
        if (trip == null || trip.isLocalOnly || trip.isDeleted) continue;

        try {
          _uploadingId = memory.id;
          await _upload(api, memory);
          // A sign-out while it was in flight has set the row aside. The same
          // operation id makes the next attempt resolve to this upload.
          final settled = await scope.write(() => _store.remove(memory.id));
          if (!settled) return;
          _uploaded.add(memory.tripId);
        } on UploadFailure catch (failure) {
          AppLogger.warning('Local photo not uploaded yet: $failure');
          // Offline, or the server is unwell: the next sync tries again.
          if (failure.isRetryable) return;
          _refused.add(memory.id);
          if (failure.kind == UploadFailureKind.quotaExceeded) {
            fullTrips.add(memory.tripId);
          }
        } on FileSystemException catch (e) {
          AppLogger.error('A local photo could not be read: $e');
          _refused.add(memory.id);
        } finally {
          _uploadingId = null;
        }
      }
    } catch (e) {
      AppLogger.error('Uploading local photos failed: $e');
    } finally {
      _running = false;
    }
  }

  Future<void> _upload(MemoryRepository api, MemoryModel memory) {
    return api.uploadMemory(
      tripId: memory.tripId,
      operationId: memory.id,
      mediaFiles: [
        for (final item in memory.mediaItems)
          SelectedMediaFile(
            file: File.fromUri(Uri.parse(item.url)),
            isVideo: item.isVideo,
          ),
      ],
      location: memory.location,
      latitude: memory.latitude,
      longitude: memory.longitude,
      caption: memory.caption,
      takenAt: DateTime.tryParse(memory.takenAt ?? ''),
    );
  }
}
