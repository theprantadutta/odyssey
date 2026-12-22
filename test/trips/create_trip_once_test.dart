import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:odyssey/src/core/providers/analytics_provider.dart';
import 'package:odyssey/src/core/services/analytics_service.dart';
import 'package:odyssey/src/features/trips/data/models/trip_filter_model.dart';
import 'package:odyssey/src/features/trips/data/models/trip_model.dart';
import 'package:odyssey/src/features/trips/data/repositories/trip_repository.dart';
import 'package:odyssey/src/features/trips/presentation/providers/trips_provider.dart';

class _NoAnalytics implements AnalyticsFacade {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

/// Stands in for the database: saving a trip announces the change, as the
/// real table watcher does.
class _FakeRepository extends TripRepository {
  final _changes = StreamController<void>.broadcast();
  final _saved = <TripModel>[];

  TripsResponse get _page => TripsResponse(
    trips: List.of(_saved),
    total: _saved.length,
    page: 1,
    pageSize: 20,
  );

  @override
  Stream<void> watchLocalTrips() => _changes.stream;

  @override
  Future<TripsResponse> getTrips({
    int page = 1,
    int pageSize = 20,
    TripFilterModel? filters,
  }) async => _page;

  @override
  Future<TripsResponse> getLocalTrips({
    int page = 1,
    int pageSize = 20,
    TripFilterModel? filters,
  }) async => _page;

  @override
  Future<List<String>> getAvailableTags() async => const [];

  @override
  Future<TripModel> createTrip(TripRequest request) async {
    final trip = TripModel(
      id: 'trip-1',
      userId: '',
      title: request.title,
      startDate: request.startDate,
      endDate: request.endDate,
      status: request.status,
      createdAt: '2026-01-01T00:00:00Z',
      updatedAt: '2026-01-01T00:00:00Z',
    );
    _saved.add(trip);
    _changes.add(null);
    return trip;
  }
}

/// A new user's first trip was listed twice: the database watcher added it
/// while the created-trips counter was being written, then createTrip did too.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    dotenv.loadFromString(envString: 'API_BASE_URL=http://localhost');
    // Slow enough that the watcher always wins the race, as it does on a phone.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            return null;
          },
        );
  });

  test('a new trip is listed once', () async {
    final container = ProviderContainer(
      overrides: [
        tripRepositoryProvider.overrideWithValue(_FakeRepository()),
        analyticsServiceProvider.overrideWithValue(_NoAnalytics()),
      ],
    );
    addTearDown(container.dispose);
    container.read(tripsProvider);
    await pumpEventQueue();

    await container
        .read(tripsProvider.notifier)
        .createTrip(
          const TripRequest(
            title: 'Rome',
            startDate: '2026-12-18',
            endDate: '2026-12-20',
            status: 'completed',
          ),
        );
    await pumpEventQueue();

    final state = container.read(tripsProvider);
    expect(state.trips.map((trip) => trip.id), ['trip-1']);
    expect(state.total, 1);
  });
}
