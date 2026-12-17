import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:obd2_kit/obd2_kit.dart';

/// Loopback port on the phone. Reach it from the Mac with
/// `adb forward tcp:8765 tcp:8765`.
const int debugControlPort = 8765;

/// One command and its reply, numbered so a client can ask for what it
/// missed (`GET /log?since=N`).
class ExchangeEntry {
  const ExchangeEntry({
    required this.seq,
    required this.time,
    required this.command,
    required this.response,
    required this.timedOut,
  });

  final int seq;
  final DateTime time;
  final String command;
  final String response;
  final bool timedOut;

  /// The reply with `\r` and `\n` shown, as a JSON string literal.
  String get escaped => jsonEncode(response);

  Map<String, Object?> toJson() => {
        'seq': seq,
        'time': time.toIso8601String(),
        'command': command,
        'response': response,
        'escaped': jsonEncode(response),
        'timedOut': timedOut,
      };
}

/// Keeps the last [capacity] exchanges, in order.
class ExchangeLog {
  ExchangeLog({this.capacity = 500});

  final int capacity;
  final List<ExchangeEntry> _entries = [];
  int _nextSeq = 1;

  /// Adds one exchange and returns it with its sequence number.
  ExchangeEntry add(ObdExchange e, {DateTime? time}) {
    final entry = ExchangeEntry(
      seq: _nextSeq++,
      time: time ?? DateTime.now(),
      command: e.command,
      response: e.response,
      timedOut: e.timedOut,
    );
    _entries.add(entry);
    if (_entries.length > capacity) _entries.removeAt(0);
    return entry;
  }

  /// Entries with a sequence number greater than [since].
  List<ExchangeEntry> since(int since) =>
      _entries.where((e) => e.seq > since).toList();
}

/// Commands the server refuses unless the request sets `allowDangerous`.
/// `ATZ` resets the adapter, Mode 04 clears trouble codes, and Mode 08 changes
/// components on the car.
bool isDangerousCommand(String cmd) {
  final c = cmd.toUpperCase().replaceAll(' ', '');
  return c.startsWith('ATZ') || c.startsWith('04') || c.startsWith('08');
}

/// Function names (the `op` of `/run`) the server refuses unless the request
/// sets `allowDangerous`. These change the vehicle's diagnostic state.
const dangerousOperations = {'Clear stored DTCs'};

/// True if running the function [name] changes the vehicle and needs
/// `allowDangerous` on the request.
bool isDangerousOperation(String name) => dangerousOperations.contains(name);

/// Callbacks into the app, so the server runs the same code the UI runs.
class DebugControlActions {
  const DebugControlActions({
    required this.raw,
    required this.runOperation,
    required this.connect,
    required this.disconnect,
    required this.control,
  });

  /// Sends one raw command and returns the reply text.
  final Future<String> Function(String cmd, Duration timeout) raw;

  /// Runs the card with this description, for example `Read VIN`.
  final Future<String> Function(String name) runOperation;

  final Future<void> Function(String deviceId) connect;
  final Future<void> Function() disconnect;

  /// Runs a Mode 08 control test. Only reached with `allowDangerous`.
  final Future<String> Function(int tid, List<int> data) control;
}

/// Reads a `/control` body: `tid` (0-255) and `data` (a list of 0-255 bytes,
/// optional). Throws [FormatException] for anything else.
({int tid, List<int> data}) parseControlRequest(Map<String, Object?> body) {
  final tid = body['tid'];
  if (tid is! int || tid < 0 || tid > 0xFF) {
    throw const FormatException('tid must be an integer 0-255');
  }
  final raw = body['data'] ?? const <Object?>[];
  if (raw is! List) throw const FormatException('data must be a list');
  final data = <int>[];
  for (final b in raw) {
    if (b is! int || b < 0 || b > 0xFF) {
      throw const FormatException('each data byte must be an integer 0-255');
    }
    data.add(b);
  }
  return (tid: tid, data: data);
}

/// A small HTTP server for driving the app from a terminal. Debug builds only;
/// [start] does nothing otherwise. It listens on loopback, so the only way in
/// is `adb forward`.
class DebugControl {
  DebugControl(this.client, this.actions);

  final Obd2Client client;
  final DebugControlActions actions;
  final ExchangeLog log = ExchangeLog();

  final _live = StreamController<ExchangeEntry>.broadcast();
  HttpServer? _server;
  StreamSubscription<ObdExchange>? _exchangeSub;
  StreamSubscription<ObdConnectionState>? _stateSub;
  ObdConnectionState _state = ObdConnectionState.disconnected;

  /// Every new exchange, as it is recorded. Served as SSE on `/events`, and
  /// also available to the in-app traffic panel.
  Stream<ExchangeEntry> get liveExchanges => _live.stream;

  Future<void> start() async {
    if (!kDebugMode || _server != null) return;
    _exchangeSub = client.exchanges.listen((e) {
      final entry = log.add(e);
      _live.add(entry);
    });
    _stateSub = client.connectionState.listen((s) => _state = s);
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, debugControlPort);
    _server!.listen(_route);
    debugPrint('DebugControl listening on 127.0.0.1:$debugControlPort');
  }

  Future<void> stop() async {
    await _exchangeSub?.cancel();
    await _stateSub?.cancel();
    await _server?.close(force: true);
    _server = null;
  }

  Future<void> _route(HttpRequest req) async {
    try {
      final path = req.uri.path;
      final method = req.method;
      if (method == 'GET' && path == '/state') {
        return await _json(req, 200, {'connection': _state.name});
      }
      if (method == 'GET' && path == '/log') {
        final since = int.tryParse(req.uri.queryParameters['since'] ?? '') ?? 0;
        return await _json(req, 200,
            {'entries': log.since(since).map((e) => e.toJson()).toList()});
      }
      if (method == 'GET' && path == '/events') {
        return _events(req);
      }
      if (method == 'POST' && path == '/scan') {
        final body = await _body(req);
        final seconds = (body['seconds'] as num?)?.toInt() ?? 5;
        return await _json(req, 200, {'devices': await _scan(seconds)});
      }
      if (method == 'POST' && path == '/connect') {
        final body = await _body(req);
        final id = body['id'] as String?;
        if (id == null) return await _json(req, 400, {'error': 'missing id'});
        await actions.connect(id);
        return await _json(req, 200, {'connection': _state.name});
      }
      if (method == 'POST' && path == '/disconnect') {
        await actions.disconnect();
        return await _json(req, 200, {'connection': _state.name});
      }
      if (method == 'POST' && path == '/raw') {
        final body = await _body(req);
        final cmd = (body['cmd'] as String? ?? '').trim().toUpperCase();
        if (cmd.isEmpty) return await _json(req, 400, {'error': 'missing cmd'});
        if (isDangerousCommand(cmd) && body['allowDangerous'] != true) {
          return await _json(req, 403, {
            'error': '$cmd is refused. Send "allowDangerous": true to run it.',
          });
        }
        final timeout =
            Duration(milliseconds: (body['timeoutMs'] as num?)?.toInt() ?? 3000);
        try {
          final reply = await actions.raw(cmd, timeout);
          return await _json(req, 200, {
            'reply': reply,
            'escaped': jsonEncode(reply),
            'timedOut': false,
          });
        } on ObdTimeout catch (e) {
          return await _json(req, 200, {'reply': '', 'timedOut': true, 'error': '$e'});
        }
      }
      if (method == 'POST' && path == '/control') {
        final body = await _body(req);
        if (body['allowDangerous'] != true) {
          return await _json(req, 403, {
            'error': 'Mode 08 changes the vehicle. Send "allowDangerous": true to run it.',
          });
        }
        final ({int tid, List<int> data}) request;
        try {
          request = parseControlRequest(body);
        } on FormatException catch (e) {
          return await _json(req, 400, {'error': e.message});
        }
        final result = await actions.control(request.tid, request.data);
        return await _json(req, 200, {'result': result});
      }
      if (method == 'POST' && path == '/run') {
        final body = await _body(req);
        final name = body['op'] as String?;
        if (name == null) return await _json(req, 400, {'error': 'missing op'});
        if (isDangerousOperation(name) && body['allowDangerous'] != true) {
          return await _json(req, 400, {
            'error': '$name is refused. Send "allowDangerous": true to run it.',
          });
        }
        final result = await actions.runOperation(name);
        return await _json(req, 200, {'result': result});
      }
      return await _json(req, 404, {'error': 'no route $method $path'});
    } catch (e) {
      return await _json(req, 500, {'error': '$e'});
    }
  }

  Future<List<Map<String, Object?>>> _scan(int seconds) async {
    final found = <ObdDevice>[];
    final sub = client.scan().listen((d) {
      if (!found.any((x) => x.id == d.id)) found.add(d);
    });
    await Future<void>.delayed(Duration(seconds: seconds));
    await sub.cancel();
    await client.stopScan();
    return [
      for (final d in found) {'id': d.id, 'name': d.displayName},
    ];
  }

  void _events(HttpRequest req) {
    final res = req.response
      ..headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8')
      ..headers.set('Cache-Control', 'no-cache');
    final sub = _live.stream.listen((entry) {
      res.write('data: ${jsonEncode(entry.toJson())}\n\n');
    });
    res.done.catchError((_) {}).whenComplete(sub.cancel);
  }

  Future<Map<String, Object?>> _body(HttpRequest req) async {
    final text = await utf8.decoder.bind(req).join();
    if (text.trim().isEmpty) return {};
    return jsonDecode(text) as Map<String, Object?>;
  }

  Future<void> _json(HttpRequest req, int status, Object body) async {
    req.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    await req.response.close();
  }
}
