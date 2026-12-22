import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:odyssey/src/core/database/app_database.dart';
import 'package:odyssey/src/core/database/database_service.dart';
import 'package:odyssey/src/core/session/account_session.dart';
import 'package:odyssey/src/core/session/unsynced_work_quarantine.dart';
import 'package:odyssey/src/features/memories/application/local_memory_uploader.dart';
import 'package:odyssey/src/features/memories/data/local_memory_store.dart';
import 'package:odyssey/src/features/memories/data/models/memory_model.dart';
import 'package:odyssey/src/features/memories/data/models/upload_outcome.dart';
import 'package:odyssey/src/features/memories/data/repositories/memory_repository.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.directory);
  final String directory;

  @override
  Future<String?> getApplicationDocumentsPath() async => directory;
}

class _Server extends MemoryRepository {
  final received = <({String trip, String operation, List<String> bytes})>[];
  UploadFailure? refusal;
  int attempts = 0;

  /// Runs while an upload is in flight.
  Future<void> Function()? during;

  @override
  Future<MemoryModel> uploadMemory({
    required String tripId,
    String? operationId,
    List<SelectedMediaFile>? mediaFiles,
    String? location,
    double? latitude,
    double? longitude,
    String? caption,
    DateTime? takenAt,
    void Function(int, int)? onProgress,
  }) async {
    attempts++;
    await during?.call();
    if (refusal != null) throw refusal!;
    received.add((
      trip: tripId,
      operation: operationId!,
      bytes: [for (final f in mediaFiles!) await f.file.readAsString()],
    ));
    return MemoryModel(id: 'server', tripId: tripId, createdAt: '2026-01-01');
  }
}

/// A guest's photos have no copy anywhere else, so every path out of guest mode
/// either delivers them or leaves them where they are.
void main() {
  late Directory docs;
  late Directory picker;
  late AppDatabase db;
  late LocalMemoryStore store;
  late _Server server;

  setUp(() async {
    dotenv.loadFromString(envString: 'API_BASE_URL=http://localhost');
    docs = await Directory.systemTemp.createTemp('odyssey_docs_');
    picker = await Directory.systemTemp.createTemp('odyssey_picker_');
    PathProviderPlatform.instance = _Paths(docs.path);
    db = AppDatabase.forTesting(NativeDatabase.memory());
    DatabaseService.overrideForTesting(db);
    store = LocalMemoryStore();
    server = _Server();
  });

  tearDown(() async {
    AccountSession().end();
    DatabaseService.clearOverrideForTesting();
    await db.close();
    await docs.delete(recursive: true);
    if (picker.existsSync()) await picker.delete(recursive: true);
  });

  Future<void> trip(String id, {bool onServer = true}) =>
      db.tripsDao.upsert(LocalTripsCompanion(
        id: Value(id),
        userId: const Value(''),
        title: const Value('Rome'),
        startDate: const Value('2026-12-18'),
        status: const Value('completed'),
        createdAt: Value(DateTime.utc(2026)),
        updatedAt: Value(DateTime.utc(2026)),
        isLocalOnly: Value(!onServer),
      ));

  Future<MemoryModel> photo(String tripId, {List<String> names = const ['a']}) =>
      store.add(
        tripId: tripId,
        caption: 'Trevi',
        mediaFiles: [
          for (final name in names)
            SelectedMediaFile(
              file: File('${picker.path}/$name.JPG')..writeAsStringSync(name),
              isVideo: false,
            ),
        ],
      );

  File fileOf(MemoryModel memory) =>
      File.fromUri(Uri.parse(memory.mediaItems.first.url));

  Directory photos() => Directory('${docs.path}/local_memories');

  test('a photo outlives the picker cache, and is stored without a path '
      'that an app update would break', () async {
    final added = await photo('t1', names: ['a', 'b']);
    await picker.delete(recursive: true);

    final read = (await store.getAll(tripId: 't1')).single;
    expect(read, added);
    expect(read.isLocalOnly, isTrue);
    expect(read.mediaItems, hasLength(2));
    expect(fileOf(read).readAsStringSync(), 'a');

    final row = await db.memoriesDao.getById(added.id);
    expect(row!.mediaItems, isNot(contains(jsonEncode(docs.path))));
    expect(row.mediaItems, contains('local-memory:///${added.id}/0.jpg'));
  });

  test('removing a memory removes its files, and never a synced one', () async {
    final added = await photo('t1');
    expect(await store.remove(added.id), isTrue);
    expect(photos().listSync(), isEmpty);

    await db.memoriesDao.upsert(LocalMemoriesCompanion(
      id: const Value('synced'),
      tripId: const Value('t1'),
      createdAt: Value(DateTime.utc(2026)),
      updatedAt: Value(DateTime.utc(2026)),
    ));
    expect(await store.remove('synced'), isFalse);
    expect(await db.memoriesDao.getById('synced'), isNotNull);
  });

  group('after signing in', () {
    test('photos go up once, and leave the phone only then', () async {
      await trip('t1');
      final added = await photo('t1', names: ['a', 'b']);
      AccountSession().begin('user');
      final told = LocalMemoryUploader().uploaded.first;

      await LocalMemoryUploader().run(repository: server);

      expect(server.received.single.operation, added.id);
      expect(server.received.single.trip, 't1');
      expect(server.received.single.bytes, ['a', 'b']);
      expect(await store.getAll(), isEmpty);
      expect(photos().listSync(), isEmpty);
      expect(await told, 't1');
    });

    test('a guest uploads nothing', () async {
      await trip('t1');
      await photo('t1');
      await LocalMemoryUploader().run(repository: server);
      expect(server.attempts, 0);
    });

    test('a photo waits for its trip to reach the server', () async {
      await trip('t1', onServer: false);
      await photo('t1');
      AccountSession().begin('user');
      await LocalMemoryUploader().run(repository: server);
      expect(server.attempts, 0);
      expect(await store.getAll(), hasLength(1));
    });

    test('a dropped connection is tried again', () async {
      await trip('t1');
      await photo('t1');
      AccountSession().begin('user');
      server.refusal = const UploadFailure(
          kind: UploadFailureKind.transient, message: 'offline');
      await LocalMemoryUploader().run(repository: server);
      expect(await store.getAll(), hasLength(1));

      server.refusal = null;
      await LocalMemoryUploader().run(repository: server);
      expect(await store.getAll(), isEmpty);
    });

    test('a full plan keeps the photos and is not asked on every sync',
        () async {
      await trip('t1');
      final kept = await photo('t1');
      AccountSession().begin('user');
      server.refusal = const UploadFailure(
          kind: UploadFailureKind.quotaExceeded, message: 'full');
      await LocalMemoryUploader().run(repository: server);
      await LocalMemoryUploader().run(repository: server);

      expect(server.attempts, 1);
      expect(fileOf(kept).existsSync(), isTrue);
    });
  });

  group('signing out before they are up', () {
    test('keeps the photos for that account', () async {
      await trip('t1');
      final kept = await photo('t1');

      await UnsyncedWorkQuarantine(db).quarantine('user');
      await db.clearAllData();
      await store.sweepOrphans();
      expect(await store.getAll(), isEmpty);

      await UnsyncedWorkQuarantine(db).restore('user');
      final back = (await store.getAll(tripId: 't1')).single;
      expect(back.id, kept.id);
      expect(fileOf(back).readAsStringSync(), 'a');
      expect(await db.tripsDao.getById('t1'), isNotNull);
    });

    test('mid-upload, the photo is not lost', () async {
      await trip('t1');
      await photo('t1');
      AccountSession().begin('user');
      server.during = () async {
        AccountSession().end();
        await UnsyncedWorkQuarantine(db).quarantine('user');
        await db.clearAllData();
        await store.sweepOrphans();
      };
      await LocalMemoryUploader().run(repository: server);

      await UnsyncedWorkQuarantine(db).restore('user');
      expect(fileOf((await store.getAll()).single).existsSync(), isTrue);
    });

    test('files nobody owns are deleted', () async {
      await photo('t1');
      await db.clearAllData();
      await store.sweepOrphans();
      expect(photos().listSync(), isEmpty);
    });
  });
}
