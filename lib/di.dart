import 'package:dio/dio.dart';
import 'package:vipo/blocs/logs/logs_bloc.dart';
import 'package:vipo/blocs/notes/notes_bloc.dart';
import 'package:vipo/blocs/timer/timer_bloc.dart';
import 'package:vipo/data/api/vipo_api.dart' as api;
import 'package:vipo/data/api_config.dart';
import 'package:vipo/data/services/logs_service.dart';
import 'package:vipo/data/services/notes_service.dart';
import 'package:vipo/data/services/timer_service.dart';
import 'package:vipo/data/services/timer_stream_service.dart';
import 'package:vipo/data/stream/authorization.dart';
import 'package:vipo/data/stream/dio_timer_stream_transport.dart';
import 'package:vipo/repositories/logs_repository.dart';
import 'package:vipo/repositories/notes_repository.dart';
import 'package:vipo/repositories/timer_repository.dart';

/// Single construction site for the entire dependency graph.
///
/// Everything is built bottom-up in the constructor, in dependency order:
/// `Dio` → generated API clients → services → repositories → BLoCs
/// (`LogsBloc` before `TimerBloc`, because `TimerBloc` dispatches `LogCreated`
/// events to the shared `LogsBloc`). No service locator, no `context.read<>()`
/// inside BLoCs — every dependency is constructor-injected here.
///
/// `main.dart` constructs one `AppDeps` and feeds the pre-built repositories
/// and BLoCs into `MultiRepositoryProvider` / `MultiBlocProvider`.
class AppDeps {
  /// [notesRepository] is a test-only seam: when non-null it replaces the
  /// real `NotesRepository` so the `NotesBloc` constructor-time fetch
  /// (issue #41) does not hit the network in smoke tests. Production callers
  /// pass nothing and get the full `Dio` → `NotesApi` → `NotesService` →
  /// `NotesRepository` chain.
  AppDeps({
    NotesRepository? notesRepository,
    AuthorizationTokenProvider timerTokenProvider =
        const NoAuthorizationTokenProvider(),
  }) {
    final dio = Dio(BaseOptions(
      baseUrl: kApiBaseUrl,
      connectTimeout: const Duration(milliseconds: 5000),
      receiveTimeout: const Duration(milliseconds: 3000),
      contentType: 'application/json',
    ));

    final logsApi = api.LogsApi(dio);
    final notesApi = api.NotesApi(dio);

    _logsService = LogsService(logsApi, dio);
    _notesService = NotesService(notesApi);

    _logsRepository = LogsRepository(_logsService);
    _notesRepository = notesRepository ?? NotesRepository(_notesService);

    _logsBloc = LogsBloc(_logsRepository);
    _timerBloc = TimerBloc(_logsBloc);
    _notesBloc = NotesBloc(_notesRepository);

    // v2 timer (#54). The SSE body arrives in chunks with gaps up to the
    // contracted 30 s ping ceiling, so the stream declares its OWN Dio
    // without the 3 s receiveTimeout above — sharing that Dio would abort
    // the stream on the first silent window. Liveness is enforced by the
    // stream service's own 60 s read timeout (2× the ceiling, §6/§8.1).
    final streamDio = Dio(BaseOptions(
      baseUrl: kApiBaseUrl,
      connectTimeout: const Duration(milliseconds: 5000),
    ));

    final timerStreamService = TimerStreamService(
      transport: DioTimerStreamTransport(streamDio),
      tokenProvider: timerTokenProvider,
    );
    final timerService = TimerService(api.TimerApi(dio));
    _timerRepository = TimerRepository(
      streamService: timerStreamService,
      timerService: timerService,
    );
  }

  late final LogsService _logsService;
  late final NotesService _notesService;
  late final LogsRepository _logsRepository;
  late final NotesRepository _notesRepository;
  late final LogsBloc _logsBloc;
  late final TimerBloc _timerBloc;
  late final NotesBloc _notesBloc;
  late final TimerRepository _timerRepository;

  LogsRepository get logsRepository => _logsRepository;
  NotesRepository get notesRepository => _notesRepository;
  LogsBloc get logsBloc => _logsBloc;
  TimerBloc get timerBloc => _timerBloc;
  NotesBloc get notesBloc => _notesBloc;
  TimerRepository get timerRepository => _timerRepository;

  /// Closes all BLoCs and stops the timer plumbing. The stream was never
  /// started in #54 — connect/dispose lifecycle ownership is #55's (see the
  /// issue #55 amendment). Safe to call repeatedly.
  Future<void> dispose() async {
    await _logsBloc.close();
    await _timerBloc.close();
    await _notesBloc.close();
    await _timerRepository.stop();
  }
}