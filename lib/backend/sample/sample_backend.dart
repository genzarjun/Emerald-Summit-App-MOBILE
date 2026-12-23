import 'package:get_it/get_it.dart';

import '../backend.dart';
import 'sample_archie_repository.dart';
import 'sample_people_repository.dart';
import 'sample_repositories.dart';
import 'sample_store.dart';

/// Composition root for the in-memory sample backend, used when no live backend
/// is configured so the app runs standalone on demo data.
class SampleBackend {
  const SampleBackend._();

  /// [store] lets a dev preview start from its own demo data.
  static void register(GetIt getIt, {SampleStore? store}) {
    store ??= SampleStore();

    getIt
      ..registerSingleton<BackendDescriptor>(
        const BackendDescriptor(name: 'Sample data', isLive: false),
      )
      ..registerSingleton<AuthService>(SampleAuthService())
      ..registerSingleton<CatalogRepository>(SampleCatalogRepository(store))
      ..registerSingleton<ContentRepository>(SampleContentRepository())
      ..registerSingleton<ScheduleRepository>(SampleScheduleRepository(store))
      ..registerSingleton<ProfileRepository>(SampleProfileRepository(store))
      ..registerSingleton<AnnouncementsRepository>(
        SampleAnnouncementsRepository(store),
      )
      ..registerSingleton<AllowlistRepository>(SampleAllowlistRepository())
      ..registerSingleton<NotificationsRepository>(
        SampleNotificationsRepository(),
      )
      ..registerSingleton<GalleryRepository>(SampleGalleryRepository(store))
      ..registerSingleton<SessionMediaRepository>(
        SampleSessionMediaRepository(),
      )
      ..registerSingleton<RoomsRepository>(SampleRoomsRepository(store))
      ..registerSingleton<AssignmentRepository>(
        SampleAssignmentRepository(store),
      )
      ..registerSingleton<AttendanceRepository>(
        SampleAttendanceRepository(store),
      )
      ..registerSingleton<SummitRepository>(SampleSummitRepository(store))
      ..registerSingleton<VolunteerHoursRepository>(
        SampleVolunteerHoursRepository(store),
      )
      ..registerSingleton<ArchieRepository>(SampleArchieRepository())
      ..registerSingleton<ExpertsRepository>(SampleExpertsRepository())
      ..registerSingleton<MetricsRepository>(SampleMetricsRepository(store))
      ..registerSingleton<BugReportsRepository>(SampleBugReportsRepository())
      ..registerSingleton<DeviceTokensRepository>(
        SampleDeviceTokensRepository(),
      )
      ..registerSingleton<BroadcastsRepository>(SampleBroadcastsRepository())
      ..registerSingleton<PeopleRepository>(SamplePeopleRepository());
  }
}
