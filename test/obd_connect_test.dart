import 'package:flutter_test/flutter_test.dart';
import 'package:obd2_kit/obd2_kit.dart';
import 'package:obd2_kit/src/obd_retry.dart';

void main() {
  late Obd2Client client;
  late List<String> log;
  final device = ObdDevice(id: '00:11:22:33:44:55', platformName: 'OBD');

  setUp(() {
    client = Obd2Client();
    log = [];
  });

  tearDown(() {
    client.dispose();
  });

  /// Steps that fail on the given tries. [link] and [setUp] hold one entry per
  /// call: null succeeds, anything else is thrown. Calls past the list succeed.
  /// Every step is logged, so a test can check the order.
  ObdConnectSteps steps({
    List<Object?> link = const [],
    List<Object?> setUp = const [],
  }) {
    var linkCalls = 0;
    var setUpCalls = 0;
    return ObdConnectSteps(
      link: (d) async {
        log.add('link');
        final i = linkCalls++;
        if (i < link.length && link[i] != null) throw link[i]!;
      },
      setUp: (d, timeout) async {
        log.add('setUp');
        final i = setUpCalls++;
        if (i < setUp.length && setUp[i] != null) throw setUp[i]!;
      },
      clear: (d) async => log.add('clear'),
    );
  }

  test('link fails on every try: ObdConnectError at the link stage', () async {
    client.connectStepsForTest = steps(
      link: List.filled(3, StateError('HCI 147')),
    );

    await expectLater(
      client.connect(device, attempts: 3, retryDelay: Duration.zero),
      throwsA(isA<ObdConnectError>()
          .having((e) => e.stage, 'stage', ObdConnectStage.link)
          .having((e) => e.attempts, 'attempts', 3)),
    );
    // No set-up is tried after a failed link, and each failed try is cleared.
    expect(log, ['link', 'clear', 'link', 'clear', 'link', 'clear']);
  });

  test('set-up fails on every try: ObdConnectError at the setup stage',
      () async {
    client.connectStepsForTest = steps(
      setUp: List.filled(2, StateError('no serial service')),
    );

    await expectLater(
      client.connect(device, attempts: 2, retryDelay: Duration.zero),
      throwsA(isA<ObdConnectError>()
          .having((e) => e.stage, 'stage', ObdConnectStage.setup)
          .having((e) => e.cause, 'cause', isA<StateError>())),
    );
  });

  test('succeeds on try 3 after two link failures', () async {
    client.connectStepsForTest = steps(
      link: [StateError('a'), StateError('b'), null],
    );
    final tries = <int>[];
    final states = <ObdConnectionState>[];
    final sub = client.connectionState.listen(states.add);

    await client.connect(
      device,
      retryDelay: Duration.zero,
      onAttempt: tries.add,
    );
    await pumpEventQueue();
    await sub.cancel();

    expect(tries, [1, 2, 3]);
    expect(log, [
      'link', 'clear', 'link', 'clear', 'link', 'setUp',
    ]);
    // Connecting is reported once, not per try; failed tries do not report.
    expect(states, [
      ObdConnectionState.connecting,
      ObdConnectionState.connected,
    ]);
  });

  test('a set-up failure clears the half-open link before the next try',
      () async {
    client.connectStepsForTest = steps(
      setUp: [StateError('no reply to ATSP0')],
    );

    await client.connect(device, retryDelay: Duration.zero);

    // The link made on try 1 is dropped before try 2 links again.
    expect(log, ['link', 'setUp', 'clear', 'link', 'setUp']);
  });

  test('final failure reports the error state', () async {
    client.connectStepsForTest = steps(
      link: [StateError('a')],
    );
    final states = <ObdConnectionState>[];
    final sub = client.connectionState.listen(states.add);

    await expectLater(
      client.connect(device, attempts: 1),
      throwsA(isA<ObdConnectError>()),
    );
    await pumpEventQueue();
    await sub.cancel();

    expect(states, [
      ObdConnectionState.connecting,
      ObdConnectionState.error,
    ]);
  });

  test('pauses grow with the failed try number', () {
    const unit = Duration(seconds: 1);
    expect(retryPause(unit, 1), const Duration(seconds: 1));
    expect(retryPause(unit, 2), const Duration(seconds: 2));
    expect(retryPause(unit, 4), const Duration(seconds: 4));
  });
}
