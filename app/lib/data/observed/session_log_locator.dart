import '../models/machine_profile.dart' show Multiplexer;
import '../models/herdr_models.dart';
import '../models/remote_file.dart';
import '../repositories/fleet_agent.dart';
import '../repositories/machine_connection.dart';

/// Where the session log of a pane is, as far as the app can tell.
sealed class LogLocation {
  const LogLocation();
}

/// The log is at [path] (validated: see [isReadableLogPath]).
final class Located extends LogLocation {
  const Located(this.path);
  final String path;
}

/// The agent has not written its file yet (a session has none until the first
/// message). [why] is a quiet status for the person; ask again later.
final class NotYet extends LogLocation {
  const NotYet(this.why);
  final String why;
}

/// The log cannot be found and waiting will not change that. [why] says what to
/// do; it is shown as it is.
final class Unlinked extends LogLocation {
  const Unlinked(this.why);
  final String why;
}

/// Why a pane of a rex or herdr-core machine cannot be read as a chat. rex does not
/// say which session an agent runs (herdr's hook does). herdr-core does not either:
/// the host helper finds omp's and Codex's from the file the agent holds open, so
/// a pane it could not find one for has none yet (no first message, another system).
String noSessionWhy(Multiplexer backend, String agent) => backend == Multiplexer.core
    ? 'The host could not find which session this $agent runs. It is found from the file the agent has open, so it shows once the agent has started a session. Use the terminal.'
    : '${backend.sentenceLabel} doesn’t tell the app which session this $agent runs, so it can’t be read as a chat. Use the terminal.';

/// Finds the log of the agent in a pane. Every file access goes through
/// `machine.files` (SFTP): nothing is put in a shell, and every path built from
/// a log, a pid or a session id is validated before it is used.
abstract interface class SessionLogLocator {
  /// Whether the pane may have a log: cheap and synchronous, for the board and
  /// menus. [locate] has the final word.
  bool mayLocate(Pane pane);

  /// Whether a log may appear later with nothing for the person to set up,
  /// because the agent looks for itself (omp's and Codex's are found from the
  /// file their process holds open): a pane without one has not started a
  /// session yet, so its menu keeps `Show chat` dimmed instead of dropping it.
  /// False: the log needs herdr's report or a hook, which the menu offers as
  /// its own row.
  bool mayLocateLater(Pane pane);

  Future<LogLocation> locate(MachineConnection machine, Pane pane);
}

/// A log path worth reading: absolute, a `.jsonl`, no control characters and
/// no `..` segment.
bool isReadableLogPath(String path) =>
    RemotePath.isAbsolute(path) &&
    path.endsWith('.jsonl') &&
    path.length <= 4096 &&
    !path.codeUnits.any((c) => c < 0x20 || c == 0x7f) &&
    !path.split('/').contains('..');

/// omp tells herdr the path of its log (`kind: path`); herdr-core's host names
/// the file the process holds open, which exists from the first message.
class OmpLocator implements SessionLogLocator {
  const OmpLocator();

  /// The chat's own words carry this: it must not start with the agent's
  /// lower-case name (`docs/DESIGN.md`, "Words").
  static const notYetWhy = 'Not written yet.';

  static const noPathWhy = 'This agent does not name a session log.';

  @override
  bool mayLocate(Pane pane) => FleetAgent.logPathOf(pane) != null;

  @override
  bool mayLocateLater(Pane pane) => true;

  @override
  Future<LogLocation> locate(MachineConnection machine, Pane pane) async {
    final path = FleetAgent.logPathOf(pane);
    if (path == null) {
      // herdr-core names the log from the file omp holds open, so a pane it
      // has not named yet has none *yet*: the chat waits, and the person's
      // first message is what writes it. herdr and rex never name one by
      // themselves, so there waiting would be a dead end.
      return machine.profile.backend == Multiplexer.core ? const NotYet(notYetWhy) : const Unlinked(noPathWhy);
    }
    if (!isReadableLogPath(path)) return const Unlinked(noPathWhy);
    return Located(path);
  }
}
