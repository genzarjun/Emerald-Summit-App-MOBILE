import 'package:get_it/get_it.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/models.dart';
import '../diagnostics.dart';

import '../backend.dart';
import 'supabase_archie_repository.dart';
import 'supabase_auth_service.dart';
import 'supabase_config.dart';
import 'supabase_people_repository.dart';
import 'supabase_repositories.dart';

/// Composition root for the Supabase backend. Initializes the SDK and registers
/// every service interface against its Supabase implementation.
///
/// This is the only file that calls `Supabase.initialize`. To swap backends,
/// write a sibling `<name>_backend.dart` with the same shape and point
/// `configureBackend` at it.
class SupabaseBackend {
  const SupabaseBackend._();

  static Future<void> register(GetIt getIt) async {
    await Supabase.initialize(
      url: SupabaseConfig.supabaseUrl,
      publishableKey: SupabaseConfig.supabasePublishableKey,
      // Notes failed requests for bug reports; otherwise a plain client.
      httpClient: RecordingHttpClient(),
    );
    final client = Supabase.instance.client;

    // Announcement files only count when they sit in the poster's own
    // storage folder (see Announcement.fromMap).
    Announcement.storageRoot = SupabaseConfig.supabaseUrl;
    getIt
      ..registerSingleton<BackendDescriptor>(
        const BackendDescriptor(name: 'Supabase', isLive: true),
      )
      ..registerSingleton<AuthService>(SupabaseAuthService(client))
      ..registerSingleton<CatalogRepository>(SupabaseCatalogRepository(client))
      ..registerSingleton<ContentRepository>(SupabaseContentRepository(client))
      ..registerSingleton<ScheduleRepository>(
        SupabaseScheduleRepository(client),
      )
      ..registerSingleton<ProfileRepository>(SupabaseProfileRepository(client))
      ..registerSingleton<AnnouncementsRepository>(
        SupabaseAnnouncementsRepository(client),
      )
      ..registerSingleton<AllowlistRepository>(
        SupabaseAllowlistRepository(client),
      )
      ..registerSingleton<NotificationsRepository>(
        SupabaseNotificationsRepository(client),
      )
      ..registerSingleton<GalleryRepository>(SupabaseGalleryRepository(client))
      ..registerSingleton<SessionMediaRepository>(
        SupabaseSessionMediaRepository(client),
      )
      ..registerSingleton<RoomsRepository>(SupabaseRoomsRepository(client))
      ..registerSingleton<AssignmentRepository>(
        SupabaseAssignmentRepository(client),
      )
      ..registerSingleton<AttendanceRepository>(
        SupabaseAttendanceRepository(client),
      )
      ..registerSingleton<SummitRepository>(SupabaseSummitRepository(client))
      ..registerSingleton<VolunteerHoursRepository>(
        SupabaseVolunteerHoursRepository(client),
      )
      ..registerSingleton<ArchieRepository>(SupabaseArchieRepository(client))
      ..registerSingleton<ExpertsRepository>(SupabaseExpertsRepository(client))
      ..registerSingleton<MetricsRepository>(SupabaseMetricsRepository(client))
      ..registerSingleton<PeopleRepository>(SupabasePeopleRepository(client))
      ..registerSingleton<BugReportsRepository>(
        SupabaseBugReportsRepository(client),
      )
      ..registerSingleton<DeviceTokensRepository>(
        SupabaseDeviceTokensRepository(client),
      )
      ..registerSingleton<BroadcastsRepository>(
        SupabaseBroadcastsRepository(client),
      );
  }
}
