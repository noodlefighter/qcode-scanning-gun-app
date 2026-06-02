import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';

const Object _unset = Object();

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const QCodeScanGunApp());
}

enum AppRole { scanner, receiver }

enum ScanMode { oneD, qr }

extension AppRoleLabel on AppRole {
  String get label => switch (this) {
        AppRole.scanner => '扫码枪端',
        AppRole.receiver => '输入器端',
      };

  String get wireName => switch (this) {
        AppRole.scanner => 'scanner',
        AppRole.receiver => 'receiver',
      };

  static AppRole fromWireName(String? value,
      {AppRole fallback = AppRole.receiver}) {
    switch ((value ?? '').trim().toLowerCase()) {
      case 'scanner':
        return AppRole.scanner;
      case 'receiver':
        return AppRole.receiver;
      default:
        return fallback;
    }
  }
}

extension ScanModeLabel on ScanMode {
  String get label => switch (this) {
        ScanMode.oneD => '一维码',
        ScanMode.qr => '二维码',
      };

  String get wireName => switch (this) {
        ScanMode.oneD => 'oneD',
        ScanMode.qr => 'qr',
      };

  static ScanMode fromWireName(String? value,
      {ScanMode fallback = ScanMode.qr}) {
    switch ((value ?? '').trim()) {
      case 'oneD':
        return ScanMode.oneD;
      case 'qr':
        return ScanMode.qr;
      default:
        return fallback;
    }
  }
}

String _randomId() {
  final random = Random.secure();
  final now = DateTime.now().microsecondsSinceEpoch.toRadixString(16);
  final tail = List<int>.generate(8, (_) => random.nextInt(256))
      .map((value) => value.toRadixString(16).padLeft(2, '0'))
      .join();
  return '$now$tail';
}

String _joinPath(String a, String b) {
  if (a.endsWith(Platform.pathSeparator)) {
    return '$a$b';
  }
  return '$a${Platform.pathSeparator}$b';
}

Future<String> _appConfigDirectory() async {
  if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
    final directory = await getApplicationSupportDirectory();
    return _joinPath(directory.path, 'qcode-scan-gun');
  }
  if (Platform.isWindows) {
    final base = Platform.environment['APPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.current.path;
    return _joinPath(base, 'QCodeScanGun');
  }
  final home = Platform.environment['HOME'] ?? Directory.current.path;
  return _joinPath(_joinPath(home, '.config'), 'qcode-scan-gun');
}

Future<File> _appConfigFile() async =>
    File(_joinPath(await _appConfigDirectory(), 'config.json'));

String _defaultDeviceName() {
  final hostname = Platform.localHostname;
  return 'QCode-${Platform.operatingSystem}-$hostname';
}

List<BarcodeFormat> _formatsForScanMode(ScanMode mode) {
  switch (mode) {
    case ScanMode.qr:
      return const <BarcodeFormat>[BarcodeFormat.qrCode];
    case ScanMode.oneD:
      return const <BarcodeFormat>[
        BarcodeFormat.code128,
        BarcodeFormat.code39,
        BarcodeFormat.code93,
        BarcodeFormat.codabar,
        BarcodeFormat.ean8,
        BarcodeFormat.ean13,
        BarcodeFormat.itf14,
        BarcodeFormat.upcA,
        BarcodeFormat.upcE,
      ];
  }
}

class AppConfig {
  AppConfig({
    required this.deviceId,
    required this.deviceName,
    required this.role,
    required this.scanMode,
    required this.selectedReceiverId,
  });

  factory AppConfig.defaults() {
    return AppConfig(
      deviceId: _randomId(),
      deviceName: _defaultDeviceName(),
      role: Platform.isAndroid ? AppRole.scanner : AppRole.receiver,
      scanMode: ScanMode.qr,
      selectedReceiverId: null,
    );
  }

  factory AppConfig.fromJson(Map<String, dynamic> json) {
    return AppConfig(
      deviceId: (json['deviceId'] as String?)?.trim().isNotEmpty == true
          ? json['deviceId'] as String
          : _randomId(),
      deviceName: (json['deviceName'] as String?)?.trim().isNotEmpty == true
          ? json['deviceName'] as String
          : _defaultDeviceName(),
      role: AppRoleLabel.fromWireName(
        json['role'] as String?,
        fallback: Platform.isAndroid ? AppRole.scanner : AppRole.receiver,
      ),
      scanMode: ScanModeLabel.fromWireName(
        json['scanMode'] as String?,
        fallback: ScanMode.qr,
      ),
      selectedReceiverId:
          (json['selectedReceiverId'] as String?)?.trim().isNotEmpty == true
              ? json['selectedReceiverId'] as String
              : null,
    );
  }

  final String deviceId;
  final String deviceName;
  final AppRole role;
  final ScanMode scanMode;
  final String? selectedReceiverId;

  AppConfig copyWith({
    String? deviceId,
    String? deviceName,
    AppRole? role,
    ScanMode? scanMode,
    Object? selectedReceiverId = _unset,
  }) {
    return AppConfig(
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      role: role ?? this.role,
      scanMode: scanMode ?? this.scanMode,
      selectedReceiverId: selectedReceiverId == _unset
          ? this.selectedReceiverId
          : selectedReceiverId as String?,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'deviceId': deviceId,
        'deviceName': deviceName,
        'role': role.wireName,
        'scanMode': scanMode.wireName,
        'selectedReceiverId': selectedReceiverId,
      };
}

class PeerDevice {
  PeerDevice({
    required this.deviceId,
    required this.deviceName,
    required this.role,
    required this.address,
    required this.httpPort,
    required this.platformName,
    required this.scanModes,
    required this.lastSeen,
  });

  factory PeerDevice.fromPresence({
    required Map<String, dynamic> json,
    required InternetAddress sender,
  }) {
    final scanModesRaw = json['scanModes'];
    final scanModes = <ScanMode>{};
    if (scanModesRaw is List) {
      for (final item in scanModesRaw) {
        scanModes.add(ScanModeLabel.fromWireName(item?.toString(),
            fallback: ScanMode.qr));
      }
    }
    return PeerDevice(
      deviceId: (json['deviceId'] as String?) ?? sender.address,
      deviceName: (json['deviceName'] as String?)?.trim().isNotEmpty == true
          ? json['deviceName'] as String
          : sender.address,
      role: AppRoleLabel.fromWireName(json['role'] as String?),
      address: (json['httpHost'] as String?)?.trim().isNotEmpty == true
          ? json['httpHost'] as String
          : sender.address,
      httpPort: (json['httpPort'] as num?)?.toInt(),
      platformName:
          (json['platformName'] as String?) ?? Platform.operatingSystem,
      scanModes: scanModes,
      lastSeen: DateTime.now(),
    );
  }

  final String deviceId;
  final String deviceName;
  final AppRole role;
  final String address;
  final int? httpPort;
  final String platformName;
  final Set<ScanMode> scanModes;
  final DateTime lastSeen;

  bool get isReceiver => role == AppRole.receiver && httpPort != null;

  PeerDevice copyWithLastSeen(DateTime value) {
    return PeerDevice(
      deviceId: deviceId,
      deviceName: deviceName,
      role: role,
      address: address,
      httpPort: httpPort,
      platformName: platformName,
      scanModes: scanModes,
      lastSeen: value,
    );
  }
}

class ScanRecord {
  ScanRecord({
    required this.text,
    required this.mode,
    required this.format,
    required this.source,
    required this.timestamp,
    this.result,
    this.error,
  });

  final String text;
  final ScanMode mode;
  final String format;
  final String source;
  final DateTime timestamp;
  final String? result;
  final String? error;
}

class ReceiverServer {
  ReceiverServer({
    required this.port,
    required this.onScan,
    required this.onStatus,
  });

  final int port;
  final Future<void> Function(Map<String, dynamic> payload) onScan;
  final void Function(String message) onStatus;

  HttpServer? _server;

  bool get isRunning => _server != null;
  int? get boundPort => _server?.port;

  Future<void> start() async {
    if (_server != null) {
      return;
    }
    HttpServer server;
    try {
      server = await HttpServer.bind(
        InternetAddress.anyIPv4,
        port,
        shared: true,
      );
    } catch (error) {
      final isPortInUse =
          error is SocketException && error.osError?.errorCode == 98;
      if (!isPortInUse) {
        rethrow;
      }
      server = await HttpServer.bind(
        InternetAddress.anyIPv4,
        0,
        shared: true,
      );
      onStatus('端口 $port 被占用，已切换到 ${server.port}');
    }
    _server = server;
    onStatus('接收服务已启动: ${server.address.address}:${server.port}');
    if (server.port != port) {
      onStatus('接收服务实际端口: ${server.port}');
    }
    server.listen(_handleRequest,
        onError: (Object error, StackTrace stackTrace) {
      onStatus('接收服务错误: $error');
    }, onDone: () {
      onStatus('接收服务已停止');
      _server = null;
    });
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    if (server != null) {
      await server.close(force: true);
    }
  }

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      if (request.method == 'GET' && request.uri.path == '/health') {
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(<String, dynamic>{'ok': true}))
          ..close();
        return;
      }

      if (request.method != 'POST' || request.uri.path != '/api/scan') {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }

      final body = await utf8.decoder.bind(request).join();
      final decoded = body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(body) as Map<String, dynamic>;
      await onScan(decoded);
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(<String, dynamic>{'ok': true}))
        ..close();
    } catch (error) {
      request.response.statusCode = HttpStatus.internalServerError;
      request.response.write(jsonEncode(<String, dynamic>{
        'ok': false,
        'error': error.toString(),
      }));
      await request.response.close();
    }
  }
}

class DiscoveryService {
  DiscoveryService({
    required this.deviceId,
    required this.deviceName,
    required this.role,
    required this.httpPort,
    required this.httpHost,
    required this.scanModes,
    required this.onPeer,
    required this.onStatus,
  });

  static const int discoveryPort = 44555;
  static const Duration announceInterval = Duration(seconds: 2);

  final String deviceId;
  final String deviceName;
  final AppRole role;
  final int? httpPort;
  final String? httpHost;
  final Set<ScanMode> scanModes;
  final void Function(PeerDevice peer) onPeer;
  final void Function(String message) onStatus;

  RawDatagramSocket? _socket;
  Timer? _timer;
  List<InternetAddress> _announceTargets = const <InternetAddress>[];

  bool get isRunning => _socket != null;

  Future<void> start() async {
    if (_socket != null) {
      return;
    }
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      discoveryPort,
      reuseAddress: true,
    );
    socket.broadcastEnabled = true;
    socket.listen(_handleEvent);
    _socket = socket;
    _announceTargets = await _resolveBroadcastTargets();
    _timer = Timer.periodic(announceInterval, (_) => announce());
    announce();
    onStatus('局域网发现已启动: UDP $discoveryPort');
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    final socket = _socket;
    _socket = null;
    socket?.close();
  }

  void announce() {
    final socket = _socket;
    if (socket == null) {
      return;
    }
    final payload = <String, dynamic>{
      'type': 'qcode.scan.presence',
      'deviceId': deviceId,
      'deviceName': deviceName,
      'role': role.wireName,
      'platformName': Platform.operatingSystem,
      'httpPort': httpPort,
      'httpHost': httpHost,
      'scanModes': scanModes.map((mode) => mode.wireName).toList(),
      'timestamp': DateTime.now().toUtc().toIso8601String(),
    };
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
    final targets = _announceTargets.isEmpty
        ? <InternetAddress>[InternetAddress('255.255.255.255')]
        : _announceTargets;
    for (final target in targets) {
      socket.send(bytes, target, discoveryPort);
    }
  }

  void _handleEvent(RawSocketEvent event) {
    final socket = _socket;
    if (socket == null || event != RawSocketEvent.read) {
      return;
    }
    Datagram? datagram;
    while ((datagram = socket.receive()) != null) {
      _handleDatagram(datagram!);
    }
  }

  void _handleDatagram(Datagram datagram) {
    try {
      final body = utf8.decode(datagram.data);
      final jsonData = jsonDecode(body);
      if (jsonData is! Map<String, dynamic>) {
        return;
      }
      if (jsonData['type'] != 'qcode.scan.presence') {
        return;
      }
      final peer = PeerDevice.fromPresence(
        json: jsonData,
        sender: datagram.address,
      );
      if (peer.deviceId == deviceId) {
        return;
      }
      onPeer(peer);
    } catch (_) {
      // Ignore malformed discovery packets.
    }
  }

  Future<List<InternetAddress>> _resolveBroadcastTargets() async {
    final targets = <String>{'255.255.255.255'};
    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );
      for (final iface in interfaces) {
        for (final address in iface.addresses) {
          final broadcast = _directedBroadcastFor(address.address);
          if (broadcast != null) {
            targets.add(broadcast);
          }
        }
      }
    } catch (_) {
      // Keep the limited broadcast fallback.
    }
    return targets.map(InternetAddress.new).toList(growable: false);
  }

  String? _directedBroadcastFor(String address) {
    final parts = address.split('.');
    if (parts.length != 4) {
      return null;
    }
    final prefix = parts.take(3).join('.');
    return '$prefix.255';
  }
}

class DesktopInputInjector {
  Future<bool> pasteText(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    final shortcutSucceeded = await _sendPasteShortcut();
    return shortcutSucceeded || text.isNotEmpty;
  }

  Future<bool> _sendPasteShortcut() async {
    try {
      if (Platform.isWindows) {
        final result = await Process.run(
          'powershell',
          <String>[
            '-NoProfile',
            '-Command',
            '''
Add-Type -AssemblyName System.Windows.Forms
[System.Windows.Forms.SendKeys]::SendWait('^v')
''',
          ],
        );
        return result.exitCode == 0;
      }

      if (Platform.isLinux) {
        const bashScript = '''
if command -v xdotool >/dev/null 2>&1; then
  xdotool key --clearmodifiers ctrl+v
elif command -v wtype >/dev/null 2>&1; then
  wtype -M ctrl -k v -m ctrl
fi
''';
        final result = await Process.run(
          'bash',
          <String>['-lc', bashScript],
        );
        return result.exitCode == 0;
      }
    } catch (_) {
      return false;
    }
    return false;
  }
}

class AppController extends ChangeNotifier {
  AppController._({
    required this.config,
    required this.receiverServerPort,
  });

  static const int receiverPort = 47222;

  final int receiverServerPort;
  AppConfig config;

  final Map<String, PeerDevice> _peers = <String, PeerDevice>{};
  final List<ScanRecord> _history = <ScanRecord>[];
  final DesktopInputInjector _injector = DesktopInputInjector();

  DiscoveryService? _discovery;
  ReceiverServer? _receiverServer;
  Timer? _pruneTimer;

  String? _statusMessage;
  bool _loading = true;
  bool _ready = false;

  String? get statusMessage => _statusMessage;
  bool get isLoading => _loading;
  bool get isReady => _ready;
  AppRole get role => config.role;
  ScanMode get scanMode => config.scanMode;
  String get deviceName => config.deviceName;
  String get deviceId => config.deviceId;
  String? get selectedReceiverId => config.selectedReceiverId;
  Map<String, PeerDevice> get peers => Map.unmodifiable(_peers);
  List<ScanRecord> get history => List.unmodifiable(_history.reversed);
  PeerDevice? get selectedReceiver {
    final selectedId = selectedReceiverId;
    return selectedId == null ? null : _peers[selectedId];
  }

  bool get receiverRunning => _receiverServer?.isRunning ?? false;
  int get receiverHttpPort => _receiverServer?.boundPort ?? receiverServerPort;

  static Future<AppController> bootstrap() async {
    final file = await _appConfigFile();
    AppConfig config;
    if (await file.exists()) {
      try {
        final raw = await file.readAsString();
        config = AppConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {
        config = AppConfig.defaults();
      }
    } else {
      config = AppConfig.defaults();
    }
    final controller = AppController._(
      config: config,
      receiverServerPort: receiverPort,
    );
    unawaited(controller._start());
    return controller;
  }

  Future<void> _start() async {
    _loading = true;
    notifyListeners();
    try {
      await _applyRoleServices(restartDiscovery: false);
      await _startDiscovery();

      _pruneTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        _prunePeers();
      });

      _addStatus('已就绪');
    } catch (error) {
      _addStatus('启动失败: $error');
    } finally {
      _loading = false;
      _ready = true;
      notifyListeners();
    }
  }

  Future<void> disposeAsync() async {
    _pruneTimer?.cancel();
    _pruneTimer = null;
    await _receiverServer?.stop();
    _receiverServer = null;
    await _discovery?.stop();
    _discovery = null;
  }

  @override
  void dispose() {
    unawaited(disposeAsync());
    super.dispose();
  }

  Future<void> _saveConfig() async {
    final file = await _appConfigFile();
    await file.parent.create(recursive: true);
    const encoder = JsonEncoder.withIndent('  ');
    await file.writeAsString(encoder.convert(config.toJson()));
  }

  Future<void> _startDiscovery() async {
    final advertiseHost =
        role == AppRole.receiver ? await _resolveLanAddress() : null;
    final service = DiscoveryService(
      deviceId: deviceId,
      deviceName: deviceName,
      role: role,
      httpPort: role == AppRole.receiver ? receiverHttpPort : null,
      httpHost: advertiseHost,
      scanModes: <ScanMode>{ScanMode.oneD, ScanMode.qr},
      onPeer: _handlePeer,
      onStatus: _addStatus,
    );
    _discovery = service;
    await service.start();
  }

  Future<void> _restartDiscovery() async {
    await _discovery?.stop();
    await _startDiscovery();
  }

  Future<void> _applyRoleServices({bool restartDiscovery = true}) async {
    if (role == AppRole.receiver) {
      _receiverServer ??= ReceiverServer(
        port: receiverServerPort,
        onScan: _handleIncomingScan,
        onStatus: _addStatus,
      );
      await _receiverServer!.start();
      _addStatus('输入器端已启用，监听端口 $receiverHttpPort');
    } else {
      await _receiverServer?.stop();
      _receiverServer = null;
      _addStatus('扫码枪端已启用');
    }
    if (restartDiscovery) {
      await _restartDiscovery();
    }
    notifyListeners();
  }

  void _handlePeer(PeerDevice peer) {
    final previous = _peers[peer.deviceId];
    if (previous == null) {
      _addStatus('发现设备: ${peer.deviceName} @ ${peer.address}');
    }
    _peers[peer.deviceId] = peer.copyWithLastSeen(DateTime.now());
    _autoSelectReceiver();
    notifyListeners();
  }

  void _prunePeers() {
    final cutoff = DateTime.now().subtract(const Duration(seconds: 7));
    final removed = <String>[];
    _peers.removeWhere((key, peer) {
      final drop = peer.lastSeen.isBefore(cutoff);
      if (drop) {
        removed.add(key);
      }
      return drop;
    });
    if (removed.isNotEmpty) {
      _addStatus('设备离线: ${removed.length} 个');
      _autoSelectReceiver();
      notifyListeners();
    }
  }

  void _autoSelectReceiver() {
    if (role != AppRole.scanner) {
      return;
    }
    final selected = selectedReceiverId;
    if (selected != null && _peers[selected]?.isReceiver == true) {
      return;
    }
    final next = _peers.values.where((peer) => peer.isReceiver).toList()
      ..sort((a, b) => a.deviceName.compareTo(b.deviceName));
    if (next.isEmpty) {
      if (config.selectedReceiverId != null) {
        _updateSelectedReceiver(null, save: true);
      }
      return;
    }
    if (config.selectedReceiverId == next.first.deviceId) {
      return;
    }
    _updateSelectedReceiver(next.first.deviceId, save: true);
  }

  Future<void> setRole(AppRole value) async {
    if (value == role) {
      return;
    }
    config = config.copyWith(role: value);
    await _saveConfig();
    await _applyRoleServices();
    notifyListeners();
  }

  Future<void> setScanMode(ScanMode value) async {
    if (value == scanMode) {
      return;
    }
    config = config.copyWith(scanMode: value);
    await _saveConfig();
    _addStatus('扫码模式切换为 ${value.label}');
    notifyListeners();
  }

  Future<void> renameDevice(String value) async {
    final text = value.trim();
    if (text.isEmpty || text == deviceName) {
      return;
    }
    config = config.copyWith(deviceName: text);
    await _saveConfig();
    await _restartDiscovery();
    notifyListeners();
  }

  Future<void> selectReceiver(String? peerId) async {
    _updateSelectedReceiver(peerId, save: true);
  }

  void _updateSelectedReceiver(String? peerId, {required bool save}) {
    if (config.selectedReceiverId == peerId) {
      return;
    }
    config = config.copyWith(selectedReceiverId: peerId);
    if (save) {
      unawaited(_saveConfig());
    }
    if (peerId == null) {
      _addStatus('已取消接收端选择');
    } else {
      final peer = _peers[peerId];
      if (peer != null) {
        _addStatus('已选择接收端: ${peer.deviceName}');
      }
    }
    notifyListeners();
  }

  Future<void> _handleIncomingScan(Map<String, dynamic> payload) async {
    final text = (payload['text'] as String?)?.trim() ?? '';
    if (text.isEmpty) {
      _addStatus('收到空内容，已忽略');
      return;
    }

    final format = (payload['format'] as String?)?.trim().isNotEmpty == true
        ? payload['format'] as String
        : 'unknown';
    final mode = ScanModeLabel.fromWireName(payload['mode'] as String?,
        fallback: ScanMode.qr);
    final source =
        (payload['sourceDevice'] as String?)?.trim().isNotEmpty == true
            ? payload['sourceDevice'] as String
            : 'unknown';

    final record = ScanRecord(
      text: text,
      mode: mode,
      format: format,
      source: source,
      timestamp: DateTime.now(),
    );
    _history.add(record);
    if (_history.length > 50) {
      _history.removeRange(0, _history.length - 50);
    }

    final pasted = await _injector.pasteText(text);
    final resultText = pasted ? '已写入当前焦点窗口' : '已复制到剪贴板，需手动粘贴';
    _history[_history.length - 1] = ScanRecord(
      text: text,
      mode: mode,
      format: format,
      source: source,
      timestamp: record.timestamp,
      result: resultText,
    );
    _addStatus('收到扫描: $text');
    notifyListeners();
  }

  Future<void> sendScan(String text, {required String formatName}) async {
    final target = selectedReceiver;
    if (target == null || !target.isReceiver) {
      _addStatus('没有可用的接收端');
      notifyListeners();
      return;
    }
    final normalized = text.trim();
    if (normalized.isEmpty) {
      return;
    }
    final payload = <String, dynamic>{
      'text': normalized,
      'mode': scanMode.wireName,
      'format': formatName,
      'sourceDevice': deviceName,
      'sourceDeviceId': deviceId,
      'timestamp': DateTime.now().toUtc().toIso8601String(),
    };
    try {
      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 3);
      final request = await client.postUrl(
          Uri.parse('http://${target.address}:${target.httpPort}/api/scan'));
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(payload));
      final response = await request.close();
      final body = await utf8.decoder.bind(response).join();
      final ok = response.statusCode >= 200 && response.statusCode < 300;
      client.close(force: true);
      _history.add(
        ScanRecord(
          text: normalized,
          mode: scanMode,
          format: formatName,
          source: target.deviceName,
          timestamp: DateTime.now(),
          result:
              ok ? '已发送到 ${target.deviceName}' : '发送失败: ${response.statusCode}',
          error: ok ? null : body,
        ),
      );
      if (_history.length > 50) {
        _history.removeRange(0, _history.length - 50);
      }
      _addStatus(ok
          ? '扫描结果已发送: ${target.deviceName}'
          : '发送失败: ${response.statusCode}');
      notifyListeners();
    } catch (error) {
      _history.add(
        ScanRecord(
          text: normalized,
          mode: scanMode,
          format: formatName,
          source: target.deviceName,
          timestamp: DateTime.now(),
          error: error.toString(),
        ),
      );
      if (_history.length > 50) {
        _history.removeRange(0, _history.length - 50);
      }
      _addStatus('发送失败: $error');
      notifyListeners();
    }
  }

  void _addStatus(String message) {
    _statusMessage = message;
  }
}

class QCodeScanGunApp extends StatefulWidget {
  const QCodeScanGunApp({super.key});

  @override
  State<QCodeScanGunApp> createState() => _QCodeScanGunAppState();
}

class _QCodeScanGunAppState extends State<QCodeScanGunApp> {
  late final Future<AppController> _controllerFuture;

  @override
  void initState() {
    super.initState();
    _controllerFuture = AppController.bootstrap();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AppController>(
      future: _controllerFuture,
      builder: (context, snapshot) {
        final controller = snapshot.data;
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'QCode Scanning Gun',
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF0E7490),
              brightness: Brightness.light,
            ),
            useMaterial3: true,
          ),
          home: controller == null
              ? const _BootstrapScreen()
              : AnimatedBuilder(
                  animation: controller,
                  builder: (context, _) => _AppShell(controller: controller),
                ),
        );
      },
    );
  }
}

class _BootstrapScreen extends StatelessWidget {
  const _BootstrapScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: CircularProgressIndicator(),
      ),
    );
  }
}

class _AppShell extends StatelessWidget {
  const _AppShell({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final role = controller.role;
    return Scaffold(
      appBar: AppBar(
        title: Text('QCode Scanning Gun · ${role.label}'),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Center(
              child: _StatusBadge(
                label: controller.receiverRunning ? '服务在线' : '服务离线',
                active: controller.receiverRunning,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          _HeaderPanel(controller: controller),
          const SizedBox(height: 8),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: role == AppRole.scanner
                  ? _ScannerDashboard(
                      key: const ValueKey('scanner'),
                      controller: controller,
                    )
                  : _ReceiverDashboard(
                      key: const ValueKey('receiver'),
                      controller: controller,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderPanel extends StatelessWidget {
  const _HeaderPanel({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final role = controller.role;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Theme.of(context).colorScheme.primaryContainer,
            Theme.of(context).colorScheme.surface,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _RoleChip(
            label: '扫码枪端',
            selected: role == AppRole.scanner,
            onTap: () => controller.setRole(AppRole.scanner),
          ),
          _RoleChip(
            label: '输入器端',
            selected: role == AppRole.receiver,
            onTap: () => controller.setRole(AppRole.receiver),
          ),
          const SizedBox(width: 8),
          _StatusBadge(
            label: Platform.isAndroid ? 'Android' : Platform.operatingSystem,
            active: true,
          ),
          _StatusBadge(
            label: '设备: ${controller.deviceName}',
            active: true,
          ),
          if (controller.statusMessage != null)
            _StatusBadge(
              label: controller.statusMessage!,
              active: false,
            ),
        ],
      ),
    );
  }
}

class _RoleChip extends StatelessWidget {
  const _RoleChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({
    required this.label,
    required this.active,
  });

  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color:
            active ? scheme.primaryContainer : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(label),
    );
  }
}

class _ScannerDashboard extends StatefulWidget {
  const _ScannerDashboard({super.key, required this.controller});

  final AppController controller;

  @override
  State<_ScannerDashboard> createState() => _ScannerDashboardState();
}

class _ScannerDashboardState extends State<_ScannerDashboard> {
  MobileScannerController? _cameraController;
  ScanMode? _cameraMode;
  String? _pendingScanText;
  String? _pendingScanFormat;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _createCameraController();
  }

  void _createCameraController() {
    _cameraMode = widget.controller.scanMode;
    _cameraController = MobileScannerController(
      detectionSpeed: DetectionSpeed.unrestricted,
      formats: _formatsForScanMode(widget.controller.scanMode),
    );
  }

  @override
  void dispose() {
    _cameraController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    if (_cameraController == null || _cameraMode != controller.scanMode) {
      _cameraController?.dispose();
      _createCameraController();
    }
    final receiver = controller.selectedReceiver;
    final receiverPeers = controller.peers.values
        .where((peer) => peer.isReceiver)
        .toList()
      ..sort((a, b) => a.deviceName.compareTo(b.deviceName));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '扫描模式',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: ScanMode.values
                      .map(
                        (mode) => ChoiceChip(
                          label: Text(mode.label),
                          selected: controller.scanMode == mode,
                          onSelected: (_) => controller.setScanMode(mode),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String?>(
                  initialValue: receiver?.deviceId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '接收端',
                    border: OutlineInputBorder(),
                  ),
                  selectedItemBuilder: (context) => [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        '自动选择',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...receiverPeers.map(
                      (peer) => DropdownMenuItem<String?>(
                        value: peer.deviceId,
                        child: Text(
                          peer.deviceName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        '自动选择',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...receiverPeers.map(
                      (peer) => DropdownMenuItem<String?>(
                        value: peer.deviceId,
                        child: Text(
                          '${peer.deviceName} · ${peer.address}:${peer.httpPort}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                  onChanged: (value) => controller.selectReceiver(value),
                ),
                const SizedBox(height: 8),
                Text(
                  receiver == null
                      ? '当前没有选中的接收端，发现可用设备后会自动选择。'
                      : '已连接: ${receiver.deviceName} (${receiver.address}:${receiver.httpPort})',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (Platform.isAndroid)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  child: MobileScanner(
                    controller: _cameraController!,
                    fit: BoxFit.cover,
                    onDetect: (capture) {
                      final barcode = capture.barcodes.firstOrNull;
                      final raw = barcode?.rawValue?.trim();
                      if (raw == null || raw.isEmpty) {
                        return;
                      }
                      final formatName =
                          barcode?.format.toString() ?? 'unknown';
                      if (_pendingScanText == raw &&
                          _pendingScanFormat == formatName) {
                        return;
                      }
                      setState(() {
                        _pendingScanText = raw;
                        _pendingScanFormat = formatName;
                      });
                    },
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 132,
                      height: 132,
                      child: FloatingActionButton.large(
                        heroTag: 'scanner-send-button',
                        onPressed: _sending || _pendingScanText == null
                            ? null
                            : () async {
                                final text = _pendingScanText;
                                final formatName =
                                    _pendingScanFormat ?? 'unknown';
                                if (text == null || text.isEmpty) {
                                  return;
                                }
                                setState(() {
                                  _sending = true;
                                });
                                await controller.sendScan(text,
                                    formatName: formatName);
                                if (!mounted) {
                                  return;
                                }
                                setState(() {
                                  _sending = false;
                                });
                              },
                        child: _sending
                            ? const SizedBox(
                                width: 40,
                                height: 40,
                                child:
                                    CircularProgressIndicator(strokeWidth: 3.5),
                              )
                            : const Icon(Icons.qr_code_scanner, size: 42),
                      ),
                    ),
                    const SizedBox(height: 10),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.48),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        child: Text(
                          _sending
                              ? '发送中...'
                              : _pendingScanText == null
                                  ? '对准二维码后按下按钮发送'
                                  : '已识别，按下发送',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          )
        else
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                '扫码枪端仅面向 Android。桌面端可以切换到输入器端角色。',
              ),
            ),
          ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '最近扫描',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
                if (controller.history.isEmpty)
                  const Text('还没有扫描记录。')
                else
                  ...controller.history.take(10).map(
                        (record) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(record.text,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(
                            '${record.mode.label} · ${record.format} · ${record.timestamp}',
                          ),
                          trailing: Text(record.result ?? record.error ?? ''),
                        ),
                      ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ReceiverDashboard extends StatefulWidget {
  const _ReceiverDashboard({super.key, required this.controller});

  final AppController controller;

  @override
  State<_ReceiverDashboard> createState() => _ReceiverDashboardState();
}

class _ReceiverDashboardState extends State<_ReceiverDashboard> {
  final TextEditingController _renameController = TextEditingController();
  late final Future<String?> _localAddressFuture;

  @override
  void initState() {
    super.initState();
    _renameController.text = widget.controller.deviceName;
    _localAddressFuture = _resolveLocalAddress();
  }

  @override
  void didUpdateWidget(covariant _ReceiverDashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_renameController.text != widget.controller.deviceName) {
      _renameController.text = widget.controller.deviceName;
    }
  }

  @override
  void dispose() {
    _renameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return FutureBuilder<String?>(
      future: _localAddressFuture,
      builder: (context, snapshot) {
        final localAddress = snapshot.data;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '设备信息',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _renameController,
                      decoration: const InputDecoration(
                        labelText: '设备名称',
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (value) => controller.renameDevice(value),
                    ),
                    const SizedBox(height: 12),
                    Text(
                        '局域网监听地址: ${localAddress ?? '自动选择网卡'}:${controller.receiverHttpPort}'),
                    const SizedBox(height: 8),
                    const Text('HTTP 接口: POST /api/scan'),
                    const SizedBox(height: 8),
                    const Text('输入器端会将收到的文本复制到剪贴板并尝试粘贴到当前焦点窗口。'),
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: () =>
                          controller.renameDevice(_renameController.text),
                      child: const Text('保存设备名称'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '在线设备',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 12),
                    if (controller.peers.isEmpty)
                      const Text('暂时没有发现其它设备。')
                    else
                      ..._peerTiles(controller),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '最近输入',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 12),
                    if (controller.history.isEmpty)
                      const Text('还没有收到扫描结果。')
                    else
                      ...controller.history.take(10).map(
                            (record) => ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(record.text,
                                  maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text(
                                '${record.mode.label} · ${record.source} · ${record.timestamp}',
                              ),
                              trailing:
                                  Text(record.result ?? record.error ?? ''),
                            ),
                          ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _peerTiles(AppController controller) {
    final peers = controller.peers.values.toList()
      ..sort((a, b) => a.deviceName.compareTo(b.deviceName));
    return peers
        .map(
          (peer) => ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(peer.deviceName),
            subtitle: Text(
              '${peer.role.label} · ${peer.address}:${peer.httpPort ?? 0} · ${peer.platformName}',
            ),
            trailing: Text(
              DateTime.now().difference(peer.lastSeen).inSeconds < 3
                  ? '在线'
                  : '较久未更新',
            ),
          ),
        )
        .toList();
  }
}

Future<String?> _resolveLocalAddress() async {
  return _resolveLanAddress();
}

Future<String?> _resolveLanAddress() async {
  try {
    final interfaces = await NetworkInterface.list(
      includeLoopback: false,
      type: InternetAddressType.IPv4,
    );
    String? fallback;
    for (final iface in interfaces) {
      for (final address in iface.addresses) {
        if (address.isLoopback || address.type != InternetAddressType.IPv4) {
          continue;
        }
        final candidate = address.address;
        if (_isLikelyLanAddress(candidate)) {
          return candidate;
        }
        fallback ??= candidate;
      }
    }
    return fallback;
  } catch (_) {
    return null;
  }
}

bool _isLikelyLanAddress(String address) {
  if (address.startsWith('192.168.')) {
    return true;
  }
  if (address.startsWith('10.')) {
    return true;
  }
  if (address.startsWith('172.')) {
    final parts = address.split('.');
    if (parts.length >= 2) {
      final second = int.tryParse(parts[1]);
      return second != null && second >= 16 && second <= 31;
    }
  }
  if (address.startsWith('100.')) {
    final parts = address.split('.');
    if (parts.length >= 2) {
      final second = int.tryParse(parts[1]);
      return second != null && second >= 64 && second <= 127;
    }
  }
  return false;
}

extension<T> on List<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
