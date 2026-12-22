import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_service.dart';
import '../../../core/database/model_converters.dart';
import '../../../core/services/logger_service.dart';
import 'models/memory_media_model.dart';
import 'models/memory_model.dart';
import 'repositories/memory_repository.dart';

/// Memories that live on this phone only: a guest's, and a former guest's that
/// have not reached their account yet.
///
/// The row goes in the same table as synced memories, marked local-only, so the
/// map and the statistics count it. The files are copied out of the picker's
/// cache, which the system may empty, into a folder named after the memory.
class LocalMemoryStore {
  static const String _folder = 'local_memories';

  /// Stored in place of a real path. On iOS the documents directory moves with
  /// every app update, so an absolute path would stop resolving.
  static const String _scheme = 'local-memory:///';

  AppDatabase get _db => DatabaseService().database;

  Future<Directory> _root() async => Directory(
    p.join((await getApplicationDocumentsDirectory()).path, _folder),
  );

  Future<MemoryModel> add({
    required String tripId,
    List<SelectedMediaFile> mediaFiles = const [],
    String? location,
    double? latitude,
    double? longitude,
    String? caption,
    DateTime? takenAt,
  }) async {
    final id = const Uuid().v4();
    final folder = Directory(p.join((await _root()).path, id));

    try {
      final media = <MemoryMediaModel>[];
      for (final (index, item) in mediaFiles.indexed) {
        await folder.create(recursive: true);
        final name = '$index${p.extension(item.fileName).toLowerCase()}';
        final copy = await item.file.copy(p.join(folder.path, name));
        media.add(
          MemoryMediaModel(
            url: '$_scheme$id/$name',
            type: item.isVideo ? 'video' : 'photo',
            fileSizeBytes: await copy.length(),
            sortOrder: index,
          ),
        );
      }

      final now = DateTime.now();
      await _db.memoriesDao.upsert(
        LocalMemoriesCompanion(
          id: Value(id),
          tripId: Value(tripId),
          mediaItems: Value(jsonEncode([for (final m in media) m.toJson()])),
          location: Value(location),
          latitude: Value(latitude),
          longitude: Value(longitude),
          caption: Value(caption),
          takenAt: Value(takenAt?.toIso8601String()),
          createdAt: Value(now),
          updatedAt: Value(now),
          isDirty: const Value(true),
          isLocalOnly: const Value(true),
        ),
      );
    } catch (_) {
      await _deleteFolder(folder);
      rethrow;
    }

    return (await getById(id))!;
  }

  /// The local-only memories of one trip, or of every trip, newest first.
  Future<List<MemoryModel>> getAll({String? tripId}) async {
    final rows = tripId == null
        ? await _db.memoriesDao.getAll()
        : await _db.memoriesDao.getByTrip(tripId);
    final root = await _root();
    return [
      for (final row in rows)
        if (row.isLocalOnly) _resolve(row, root),
    ];
  }

  Future<MemoryModel?> getById(String id) async {
    final row = await _db.memoriesDao.getById(id);
    if (row == null || !row.isLocalOnly) return null;
    return _resolve(row, await _root());
  }

  /// Deletes a local-only memory and its files. Returns false, touching
  /// nothing, when [id] is not one.
  Future<bool> remove(String id) async {
    final row = await _db.memoriesDao.getById(id);
    if (row == null || !row.isLocalOnly) return false;
    await _db.memoriesDao.hardDelete(id);
    await _deleteFolder(Directory(p.join((await _root()).path, id)));
    return true;
  }

  Future<void> removeForTrip(String tripId) async {
    for (final row in await _db.memoriesDao.getByTrip(tripId)) {
      if (row.isLocalOnly) await remove(row.id);
    }
  }

  /// Deletes files whose memory is neither in the app nor set aside for an
  /// account that signed out.
  ///
  /// Only safe while nothing can be adding a memory: files are written before
  /// their row.
  Future<void> sweepOrphans() async {
    final root = await _root();
    if (!await root.exists()) return;

    final setAside = await (_db.select(
      _db.quarantinedRecords,
    )..where((r) => r.entityType.equals('memory'))).get();
    final keep = {
      for (final row in await _db.select(_db.localMemories).get()) row.id,
      for (final record in setAside) record.entityId,
    };

    await for (final entry in root.list()) {
      if (entry is Directory && !keep.contains(p.basename(entry.path))) {
        await _deleteFolder(entry);
      }
    }
  }

  MemoryModel _resolve(LocalMemory row, Directory root) {
    final memory = memoryFromLocal(row);
    return MemoryModel(
      id: memory.id,
      tripId: memory.tripId,
      mediaItems: [
        for (final item in memory.mediaItems)
          MemoryMediaModel(
            url: Uri.file(
              p.joinAll([
                root.path,
                ...item.url.substring(_scheme.length).split('/'),
              ]),
            ).toString(),
            type: item.type,
            fileSizeBytes: item.fileSizeBytes,
            sortOrder: item.sortOrder,
          ),
      ],
      location: memory.location,
      latitude: memory.latitude,
      longitude: memory.longitude,
      caption: memory.caption,
      takenAt: memory.takenAt,
      createdAt: memory.createdAt,
      isLocalOnly: true,
    );
  }

  Future<void> _deleteFolder(Directory folder) async {
    try {
      if (await folder.exists()) await folder.delete(recursive: true);
    } catch (e) {
      AppLogger.warning('Could not delete local memory files: $e');
    }
  }
}
