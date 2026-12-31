import 'dart:async';
import 'dart:isolate';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/foundation/log.dart';

class JSPool {
  static final int _maxInstances = 4;
  final List<IsolateJsEngine> _instances = [];
  Future<void>? _initFuture;

  final Future<Uint8List> Function() _loadJsInit;
  final IsolateJsEngine Function(Uint8List jsInit) _createEngine;

  static final JSPool _singleton = JSPool._internal();
  factory JSPool() {
    return _singleton;
  }

  JSPool._internal()
    : _loadJsInit = _loadAssetJsInit,
      _createEngine = _createDefaultEngine;

  @visibleForTesting
  JSPool.forTesting({
    required Future<Uint8List> Function() loadJsInit,
    required IsolateJsEngine Function(Uint8List jsInit) createEngine,
  }) : _loadJsInit = loadJsInit,
       _createEngine = createEngine;

  static Future<Uint8List> _loadAssetJsInit() async {
    var jsInitBuffer = await rootBundle.load("assets/init.js");
    return jsInitBuffer.buffer.asUint8List();
  }

  static IsolateJsEngine _createDefaultEngine(Uint8List jsInit) {
    return IsolateJsEngine(jsInit);
  }

  Future<void> init() {
    if (_instances.isNotEmpty) {
      return Future.value();
    }
    final pending = _initFuture;
    if (pending != null) {
      return pending;
    }
    final completer = Completer<void>();
    _initFuture = completer.future;
    _initialize().then(
      (_) {
        _initFuture = null;
        completer.complete();
      },
      onError: (Object error, StackTrace stackTrace) {
        _initFuture = null;
        completer.completeError(error, stackTrace);
      },
    );
    return completer.future;
  }

  Future<void> _initialize() async {
    final jsInit = await _loadJsInit();
    final created = <IsolateJsEngine>[];
    try {
      for (int i = 0; i < _maxInstances; i++) {
        created.add(_createEngine(jsInit));
      }
    } catch (_) {
      for (final engine in created) {
        engine.close();
      }
      rethrow;
    }
    _instances.addAll(created);
  }

  Future<dynamic> execute(String jsFunction, List<dynamic> args) async {
    await init();
    if (_instances.isEmpty) {
      throw StateError("JSPool is not initialized.");
    }
    var selectedInstance = _instances[0];
    for (final instance in _instances.skip(1)) {
      if (instance.pendingTasks < selectedInstance.pendingTasks) {
        selectedInstance = instance;
      }
    }
    return selectedInstance.execute(jsFunction, args);
  }
}

typedef IsolateJsEngineEntryPoint =
    void Function(IsolateJsEngineInitParam params);

class IsolateJsEngineInitParam {
  final SendPort sendPort;

  final Uint8List jsInit;

  IsolateJsEngineInitParam(this.sendPort, this.jsInit);
}

class IsolateJsEngine {
  Isolate? _isolate;

  SendPort? _sendPort;
  ReceivePort? _receivePort;

  int _counter = 0;
  final Map<int, Completer<dynamic>> _tasks = {};

  bool _isClosed = false;
  Object? _terminationError;

  final Completer<SendPort?> _readyCompleter = Completer<SendPort?>();

  int get pendingTasks => _tasks.length;

  @visibleForTesting
  Isolate? get debugIsolate => _isolate;

  IsolateJsEngine(Uint8List jsInit, {IsolateJsEngineEntryPoint? entryPoint}) {
    _receivePort = ReceivePort();
    _receivePort!.listen(_onMessage);
    final params = IsolateJsEngineInitParam(_receivePort!.sendPort, jsInit);
    final worker = entryPoint ?? _run;
    Future.sync(() => Isolate.spawn(worker, params)).then(
      (isolate) {
        if (_isClosed) {
          isolate.kill(priority: Isolate.immediate);
          return;
        }
        _isolate = isolate;
      },
      onError: (Object error, StackTrace stackTrace) {
        Log.error(
          "IsolateJsEngine",
          "Failed to spawn JS isolate: $error",
          stackTrace,
        );
        _shutdown(Exception("Failed to spawn JS isolate: $error"));
      },
    );
  }

  void _onMessage(dynamic message) {
    if (_isClosed) {
      return;
    }
    if (message is SendPort) {
      _sendPort = message;
      if (!_readyCompleter.isCompleted) {
        _readyCompleter.complete(message);
      }
    } else if (message is TaskResult) {
      final completer = _tasks.remove(message.id);
      if (completer != null && !completer.isCompleted) {
        if (message.error != null) {
          completer.completeError(message.error!);
        } else {
          completer.complete(message.result);
        }
      }
    } else if (message is Exception) {
      Log.error("IsolateJsEngine", message.toString());
      _shutdown(message);
    }
  }

  static void _run(IsolateJsEngineInitParam params) async {
    var sendPort = params.sendPort;
    final port = ReceivePort();
    sendPort.send(port.sendPort);
    final engine = JsEngine();
    try {
      JsEngine.cacheJsInit(params.jsInit);
      await engine.init();
    } catch (e, s) {
      sendPort.send(Exception("Failed to initialize JS engine: $e\n$s"));
      return;
    }
    await for (final message in port) {
      if (message is Task) {
        try {
          final jsFunc = engine.runCode(message.jsFunction);
          if (jsFunc is! JSInvokable) {
            throw Exception(
              "The provided code does not evaluate to a function.",
            );
          }
          final result = jsFunc.invoke(message.args);
          jsFunc.free();
          sendPort.send(TaskResult(message.id, result, null));
        } catch (e) {
          sendPort.send(TaskResult(message.id, null, e.toString()));
        }
      }
    }
  }

  Future<SendPort> _waitForSendPort() async {
    if (_isClosed) {
      throw _terminationError ?? Exception("IsolateJsEngine is closed.");
    }
    final sendPort = _sendPort;
    if (sendPort != null) {
      return sendPort;
    }
    final result = await _readyCompleter.future;
    if (_isClosed) {
      throw _terminationError ?? Exception("IsolateJsEngine is closed.");
    }
    if (result == null) {
      throw Exception("IsolateJsEngine failed to initialize.");
    }
    return result;
  }

  Future<dynamic> execute(String jsFunction, List<dynamic> args) async {
    final sendPort = await _waitForSendPort();
    if (_isClosed) {
      throw _terminationError ?? Exception("IsolateJsEngine is closed.");
    }
    final completer = Completer<dynamic>();
    final taskId = _counter++;
    _tasks[taskId] = completer;
    sendPort.send(Task(taskId, jsFunction, args));
    return completer.future;
  }

  void close() {
    _shutdown(Exception("IsolateJsEngine is closed."));
  }

  void _shutdown(Object error) {
    if (_isClosed) {
      return;
    }
    _isClosed = true;
    _terminationError = error;
    if (!_readyCompleter.isCompleted) {
      _readyCompleter.complete(null);
    }
    final tasks = Map<int, Completer<dynamic>>.of(_tasks);
    _tasks.clear();
    for (final completer in tasks.values) {
      if (!completer.isCompleted) {
        completer.completeError(error);
      }
    }
    final receivePort = _receivePort;
    _receivePort = null;
    receivePort?.close();
    final isolate = _isolate;
    _isolate = null;
    isolate?.kill(priority: Isolate.immediate);
    _sendPort = null;
  }
}

class Task {
  final int id;
  final String jsFunction;
  final List<dynamic> args;

  const Task(this.id, this.jsFunction, this.args);
}

class TaskResult {
  final int id;
  final Object? result;
  final String? error;

  const TaskResult(this.id, this.result, this.error);
}
