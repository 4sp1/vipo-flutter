import 'package:vipo/data/api/src/api/timer_api.dart' as api;
import 'package:vipo/domain/mappers/fact_tuple_mapper.dart';
import 'package:vipo/domain/models/fact_tuple.dart';

/// Thin, stateless wrapper over the generated [api.TimerApi] for the v2
/// snapshot endpoint `GET /v2/timer/state` (contract §2.2). Delegates to
/// exactly one generated call and maps the response into a domain
/// [FactTuple]. `DioException` propagates untouched — error normalization
/// is the repository's responsibility.
///
/// Command methods (start/pause/resume/stop/cancel) are NOT here: commands
/// are #55 scope. This service is deliberately snapshot-only.
class TimerService {
  const TimerService(this._timerApi);

  final api.TimerApi _timerApi;

  /// Fetches the current derived `TimerState` as a domain [FactTuple].
  /// Used by `TimerRepository` for the staleness poll (contract §8.1);
  /// #55 commands will hang their resync path off this too.
  Future<FactTuple> getTimerState() async {
    final response = await _timerApi.getTimerState();
    return toFactTuple(response.data!);
  }
}
