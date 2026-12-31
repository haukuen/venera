import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/js_pool.dart';

const _modeEcho = 1;
const _modeSlow = 2;
const _modePending = 3;
const _modeInitFailure = 4;
const _modeExceptionOnTask = 5;

void _fakeIsolateEntry(IsolateJsEngineInitParam params) async {
  final mode = params.jsInit[0];
  if (mode == _modeInitFailure) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    params.sendPort.send(Exception('isolate init failed'));
    return;
  }
  if (mode == _modeSlow) {
    await Future<void>.delayed(const Duration(milliseconds: 150));
  }
  final port = ReceivePort();
  params.sendPort.send(port.sendPort);
  await for (final message in port) {
    if (message is! Task) {
      continue;
    }
    if (mode == _modePending) {
      continue;
    }
    if (mode == _modeExceptionOnTask) {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      params.sendPort.send(Exception('isolate task failure'));
      continue;
    }
    params.sendPort.send(
      TaskResult(
        message.id,
        message.args.isEmpty ? null : message.args.first,
        null,
      ),
    );
  }
}

final Matcher _nonTimeoutException = predicate<Object?>(
  (error) => error is Exception && error is! TimeoutException,
  'an Exception other than TimeoutException',
);

Future<void> _waitUntil(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 2),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for condition');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

Future<Isolate> _waitForIsolate(
  Isolate? Function() getter, {
  Duration timeout = const Duration(seconds: 2),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (true) {
    final isolate = getter();
    if (isolate != null) {
      return isolate;
    }
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for isolate');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

IsolateJsEngine _createEngine(int mode) {
  final engine = IsolateJsEngine(
    Uint8List.fromList([mode]),
    entryPoint: _fakeIsolateEntry,
  );
  addTearDown(engine.close);
  return engine;
}

void main() {
  test('JSPool shares in-flight init and concurrent execute', () async {
    final engines = <IsolateJsEngine>[];
    final pool = JSPool.forTesting(
      loadJsInit: () async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return Uint8List.fromList([_modeSlow]);
      },
      createEngine: (jsInit) {
        final engine = IsolateJsEngine(jsInit, entryPoint: _fakeIsolateEntry);
        engines.add(engine);
        return engine;
      },
    );
    addTearDown(() {
      for (final engine in engines) {
        engine.close();
      }
    });

    final initA = pool.init();
    final initB = pool.init();
    final execA = pool.execute('echo', ['a']);
    final execB = pool.execute('echo', ['b']);
    final execC = pool.execute('echo', ['c']);

    await Future.wait([initA, initB]);
    expect(engines, hasLength(4));
    expect(await Future.wait([execA, execB, execC]), ['a', 'b', 'c']);
    expect(await pool.execute('echo', ['d']), 'd');

    await pool.init();
    expect(engines, hasLength(4));
  });

  test('JSPool retries init after a failed load', () async {
    final engines = <IsolateJsEngine>[];
    var loadCalls = 0;
    final pool = JSPool.forTesting(
      loadJsInit: () {
        loadCalls++;
        if (loadCalls == 1) {
          throw Exception('asset load failed');
        }
        return Future.value(Uint8List.fromList([_modeEcho]));
      },
      createEngine: (jsInit) {
        final engine = IsolateJsEngine(jsInit, entryPoint: _fakeIsolateEntry);
        engines.add(engine);
        return engine;
      },
    );
    addTearDown(() {
      for (final engine in engines) {
        engine.close();
      }
    });

    final first = pool.init();
    final concurrent = pool.init();
    await expectLater(first, throwsA(isA<Exception>()));
    await expectLater(concurrent, throwsA(isA<Exception>()));
    expect(loadCalls, 1);
    expect(engines, isEmpty);

    expect(await pool.execute('echo', ['ok']), 'ok');
    expect(loadCalls, 2);
    expect(engines, hasLength(4));
  });

  test('JSPool closes partially created engines when creation fails', () async {
    final engines = <IsolateJsEngine>[];
    var creations = 0;
    var failCreation = true;
    final pool = JSPool.forTesting(
      loadJsInit: () async => Uint8List.fromList([_modeEcho]),
      createEngine: (jsInit) {
        creations++;
        if (failCreation && creations == 3) {
          throw StateError('engine creation failed');
        }
        final engine = IsolateJsEngine(jsInit, entryPoint: _fakeIsolateEntry);
        engines.add(engine);
        return engine;
      },
    );
    addTearDown(() {
      for (final engine in engines) {
        engine.close();
      }
    });

    await expectLater(pool.init(), throwsA(isA<StateError>()));
    expect(engines, hasLength(2));
    for (final engine in engines) {
      await expectLater(
        engine.execute('echo', ['x']).timeout(const Duration(seconds: 2)),
        throwsA(_nonTimeoutException),
      );
    }

    failCreation = false;
    await pool.init();
    expect(engines, hasLength(6));
    expect(await pool.execute('echo', ['ok']), 'ok');
  });

  test(
    'IsolateJsEngine execute returns result once isolate is ready',
    () async {
      final engine = _createEngine(_modeEcho);

      expect(await engine.execute('echo', ['value']), 'value');
      expect(engine.pendingTasks, 0);
    },
  );

  test('close fails pending execute and is idempotent', () async {
    final engine = _createEngine(_modePending);
    final pending = engine.execute('echo', ['value']);
    await _waitUntil(() => engine.pendingTasks == 1);

    engine.close();
    await expectLater(
      pending.timeout(const Duration(seconds: 2)),
      throwsA(_nonTimeoutException),
    );
    expect(engine.pendingTasks, 0);

    engine.close();
    await expectLater(
      engine.execute('echo', ['value']).timeout(const Duration(seconds: 2)),
      throwsA(_nonTimeoutException),
    );
  });

  test('close fails execute waiting for isolate readiness', () async {
    final engine = _createEngine(_modeSlow);
    final pending = engine.execute('echo', ['value']);
    await Future<void>.delayed(const Duration(milliseconds: 10));

    engine.close();
    await expectLater(
      pending.timeout(const Duration(seconds: 2)),
      throwsA(_nonTimeoutException),
    );
  });

  test('isolate init failure fails waiting and later execute calls', () async {
    final engine = _createEngine(_modeInitFailure);
    final pending = engine.execute('echo', ['value']);

    await expectLater(
      pending.timeout(const Duration(seconds: 2)),
      throwsA(_nonTimeoutException),
    );
    await expectLater(
      engine.execute('echo', ['value']).timeout(const Duration(seconds: 2)),
      throwsA(_nonTimeoutException),
    );
    expect(engine.pendingTasks, 0);
  });

  test(
    'isolate Exception message fails pending tasks and closes engine',
    () async {
      final engine = _createEngine(_modeExceptionOnTask);
      final first = engine
          .execute('echo', ['a'])
          .then<Object?>((value) => value, onError: (Object error) => error);
      final second = engine
          .execute('echo', ['b'])
          .then<Object?>((value) => value, onError: (Object error) => error);
      await _waitUntil(() => engine.pendingTasks == 2);

      final firstOutcome = await first.timeout(const Duration(seconds: 2));
      final secondOutcome = await second.timeout(const Duration(seconds: 2));
      expect(firstOutcome, isNot(isA<TimeoutException>()));
      expect(secondOutcome, isNot(isA<TimeoutException>()));
      expect(firstOutcome, isA<Exception>());
      expect(secondOutcome, isA<Exception>());
      expect(firstOutcome.toString(), contains('isolate task failure'));
      expect(secondOutcome.toString(), contains('isolate task failure'));
      expect(engine.pendingTasks, 0);
      await expectLater(
        engine.execute('echo', ['c']).timeout(const Duration(seconds: 2)),
        throwsA(_nonTimeoutException),
      );
    },
  );

  test('close kills the isolate', () async {
    final engine = _createEngine(_modeEcho);
    expect(await engine.execute('echo', ['value']), 'value');
    final isolate = await _waitForIsolate(() => engine.debugIsolate);
    final exitPort = ReceivePort();
    addTearDown(exitPort.close);
    isolate.addOnExitListener(exitPort.sendPort, response: 'exited');

    engine.close();
    final message = await exitPort.first.timeout(const Duration(seconds: 2));
    expect(message, 'exited');
  });
}
