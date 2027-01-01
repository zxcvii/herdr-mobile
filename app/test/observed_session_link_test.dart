// The log channel drops and comes back: the chat must say so while it is down
// and go back to live once it is up again (it used to stay on "Reconnecting"
// for as long as the session was open, with the log flowing).
import 'package:flutter_test/flutter_test.dart';
import 'package:herdr_mobile/data/models/machine_profile.dart' show Multiplexer;
import 'package:herdr_mobile/data/observed/omp_kind.dart';
import 'package:herdr_mobile/data/observed/omp_log_mapper.dart';
import 'package:herdr_mobile/data/repositories/agent_session.dart' show AgentLink;
import 'package:herdr_mobile/data/repositories/observed_session.dart';
import 'package:herdr_mobile/data/services/herdr_transport.dart' show HerdrTransportException;

import 'support/fake_log_source.dart';
import 'support/fake_transport.dart' show eventually;

Future<(ObservedRig, ObservedAgentSession)> _open({required Duration backoff}) async {
  final rig = await ObservedRig.create();
  addTearDown(rig.dispose);
  rig.source.write([sessionLine(), userLine('u1', 'hello')]);
  final session = ObservedAgentSession(
    machine: rig.machine,
    paneId: 'w1:p1',
    kind: ompKind,
    source: rig.source,
    mapper: OmpLogMapper.new,
    previews: rig.previews,
    backoff: (_) => backoff,
  );
  addTearDown(session.dispose);
  session.acquire();
  await eventually(() => session.link == AgentLink.live, reason: 'log followed');
  return (rig, session);
}

void main() {
  test('while the log channel is down the link says reconnecting', () async {
    // A wait the test never outlives: the session is disposed with the test.
    final (rig, session) = await _open(backoff: const Duration(hours: 1));

    rig.source.drop();

    await eventually(() => session.link == AgentLink.reconnecting, reason: 'down');
    expect(rig.source.calls, hasLength(1), reason: 'not followed again before the wait is over');
  });

  test('a log channel that drops and comes back is live again, not "reconnecting" for good', () async {
    final (rig, session) = await _open(backoff: const Duration(milliseconds: 10));

    rig.source.drop();
    await eventually(() => rig.source.calls.length == 2, reason: 'followed again after the drop');
    await eventually(() => session.link == AgentLink.live, reason: 'live again once the new channel caught up');

    rig.source.push([userLine('u2', 'still here')]);
    await eventually(() => session.state.items.length == 2, reason: 'the new line is shown');
    expect(session.link, AgentLink.live);
  });

  test('an attempt that fails and the next one that works end live', () async {
    final (rig, session) = await _open(backoff: const Duration(milliseconds: 10));

    rig.source.openError = const HerdrTransportException('no route');
    rig.source.drop();

    await eventually(() => rig.source.calls.length == 3, reason: 'the failed attempt, then another');
    await eventually(() => session.link == AgentLink.live, reason: 'up again');
  });
  test('a chat waiting for its log shows the first message, and drops it when the log arrives', () async {
    // herdr-core: the pane names no log until the agent writes one, and the
    // host finds it then. The chat opens on the wait, and typing works.
    final rig = await ObservedRig.create(log: null, backend: Multiplexer.core);
    addTearDown(rig.dispose);
    final session = ObservedAgentSession(
      machine: rig.machine,
      paneId: 'w1:p1',
      kind: ompKind,
      source: rig.source,
      mapper: OmpLogMapper.new,
      previews: rig.previews,
      backoff: (_) => const Duration(milliseconds: 10),
    );
    addTearDown(session.dispose);
    session.acquire();
    await eventually(() => session.transcriptWait != null, reason: 'no log yet');
    expect(session.link, AgentLink.live, reason: 'the person can type before a log exists');

    expect(await session.send('fix the build'), isTrue);
    expect(session.queued, hasLength(1), reason: 'the message that left the field is in view');
    expect(session.error, isNull, reason: 'it went to the pane; nothing claims the log is missing');

    rig.source.write([sessionLine(), userLine('u1', 'fix the build')]);
    await rig.setLog('/home/me/.omp/agent/sessions/--work--/2027-01-01_ab.jsonl');
    await eventually(() => session.state.items.isNotEmpty, reason: 'the log it waited for is followed');
    await eventually(() => session.queued.isEmpty, reason: 'the row is replaced by the logged message');
  });

  test('the message row stays until the transcript carries it, not until the log merely exists', () async {
    // The log being found is not the log being read: the first batch is a real
    // read (up to 192 KB), so a row dropped at location would vanish into an
    // empty chat, which is the complaint this fixes.
    final rig = await ObservedRig.create(log: null, backend: Multiplexer.core);
    addTearDown(rig.dispose);
    final session = ObservedAgentSession(
      machine: rig.machine,
      paneId: 'w1:p1',
      kind: ompKind,
      source: rig.source,
      mapper: OmpLogMapper.new,
      previews: rig.previews,
      backoff: (_) => const Duration(milliseconds: 10),
    );
    addTearDown(session.dispose);
    session.acquire();
    await eventually(() => session.transcriptWait != null, reason: 'no log yet');

    // Nothing arrives from the follow: the file is there, the read is not.
    rig.source.holdTails = true;
    expect(await session.send('fix the build'), isTrue);
    expect(session.queued, hasLength(1));

    rig.source.write([sessionLine(), userLine('u1', 'fix the build')]);
    await rig.setLog('/home/me/.omp/agent/sessions/--work--/2027-01-01_ab.jsonl');
    await eventually(() => session.transcriptWait == null, reason: 'the log is located');
    expect(session.state.items, isEmpty, reason: 'the first batch has not been read yet');
    expect(session.queued, hasLength(1), reason: 'the row stays while the chat has nothing to show');

    // The tail arrives whole: the transcript now carries the message.
    for (final batch in rig.source.tailOf(null)) {
      rig.source.last.add(batch);
    }
    await eventually(() => session.state.items.isNotEmpty, reason: 'the first batch is shown');
    await eventually(() => session.queued.isEmpty, reason: 'the logged message replaced the row');
  });
}
