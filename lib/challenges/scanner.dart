import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:nfc_manager_ndef/nfc_manager_ndef.dart';

import 'scan_data.dart';

class ScanPanel extends StatelessWidget {
  const ScanPanel({
    super.key,
    required this.type,
    required this.name,
    required this.onRead,
    this.initialize = false,
  });

  final String type, name;
  final bool initialize;
  final Future<bool> Function(String value) onRead;

  @override
  Widget build(BuildContext context) {
    // Dispose the reader when a real alarm hides a rehearsal or enrollment.
    if (!TickerMode.valuesOf(context).enabled) return const SizedBox.shrink();
    return _LiveScan(this);
  }
}

class _LiveScan extends StatefulWidget {
  const _LiveScan(this.panel);
  final ScanPanel panel;
  String get type => panel.type;
  String get name => panel.name;
  bool get initialize => panel.initialize;
  Future<bool> Function(String) get onRead => panel.onRead;
  @override
  State<_LiveScan> createState() => _ScanPanelState();
}

class _ScanPanelState extends State<_LiveScan> with WidgetsBindingObserver {
  MobileScannerController? _camera;
  bool _listening = false;
  bool _busy = false;
  bool _finished = false;
  String? _error;
  int _operation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.type == 'nfc') {
      _beginNfc();
    } else {
      _camera = MobileScannerController(
        formats: widget.type == 'qr'
            ? const [BarcodeFormat.qrCode]
            : const [
                BarcodeFormat.ean13,
                BarcodeFormat.ean8,
                BarcodeFormat.upcA,
                BarcodeFormat.code128,
              ],
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_finished) return;
    if (state == AppLifecycleState.paused) {
      if (_listening) {
        _stopNfc();
        setState(() => _error = 'Session paused. Try scanning again.');
      }
      if (_camera?.value.isRunning == true) _cameraAction(_camera!.stop);
    } else if (state == AppLifecycleState.resumed &&
        _camera != null &&
        !_camera!.value.isStarting) {
      _cameraAction(_camera!.start);
    }
  }

  Future<void> _cameraAction(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Camera unavailable. Check camera access in Settings.',
        );
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopNfc();
    _camera?.dispose();
    super.dispose();
  }

  Future<void> _stopNfc({String? error}) async {
    _operation++;
    if (!_listening) return;
    _listening = false;
    try {
      await NfcManager.instance.stopSession(
        alertMessageIos: error == null ? 'Sticker read' : null,
        errorMessageIos: error,
      );
    } catch (_) {
      // The user or OS may have already ended the native sheet.
    }
  }

  Future<void> _beginNfc() async {
    if (_listening || _busy || _finished) return;
    final op = ++_operation;
    try {
      final nfc = NfcManager.instance;
      final status = await nfc.checkAvailability();
      if (!mounted || op != _operation) return;
      if (status != NfcAvailability.enabled) {
        setState(
          () => _error = status == NfcAvailability.disabled
              ? 'Turn on NFC in Settings and try again.'
              : 'NFC is unavailable on this device.',
        );
        return;
      }
      setState(() {
        _listening = true;
        _error = null;
      });
      await nfc.startSession(
        pollingOptions: const {
          NfcPollingOption.iso14443,
          NfcPollingOption.iso15693,
        },
        alertMessageIos: widget.initialize
            ? 'Hold near a blank sticker until writing finishes.'
            : 'Hold near ${widget.name}.',
        onSessionErrorIos: (_) {
          if (!mounted || op != _operation) return;
          _operation++;
          setState(() {
            _listening = false;
            _error = 'Session ended. Try scanning again.';
          });
        },
        onDiscovered: (tag) async {
          if (!mounted || op != _operation || _busy || _finished) return;
          _busy = true;
          String? issue;
          try {
            final ndef = Ndef.from(tag);
            if (ndef == null) {
              throw const ScanIssue('Use a compatible NDEF sticker.');
            }
            final data = await readTag(ndef, initialize: widget.initialize);
            if (!mounted || op != _operation) return;
            if (await widget.onRead(data)) {
              _finished = true;
            } else {
              issue = 'Try again with ${widget.name}.';
            }
          } on ScanIssue catch (e) {
            issue = e.message;
          } catch (_) {
            issue = 'Couldn’t read the sticker. Unlock your phone and hold it closer.';
          } finally {
            _busy = false;
          }
          if (!mounted || op != _operation) return;
          await _stopNfc(error: issue);
          if (mounted && issue != null) setState(() => _error = issue);
        },
      );
    } catch (_) {
      if (!mounted || op != _operation) return;
      _listening = false;
      setState(
        () => _error = 'Could not start NFC. Unlock your phone and try again.',
      );
    }
  }

  Future<void> _detected(BarcodeCapture capture) async {
    if (_busy || _finished || !mounted) return;
    _busy = true;
    try {
      for (final code in capture.barcodes) {
        final data = normalizedCode(code.format, code.rawValue ?? '');
        if (data == null || !mounted) continue;
        if (await widget.onRead(data)) {
          _finished = true;
          return;
        }
      }
      if (mounted) {
        setState(
          () => _error = 'Looking for ${widget.name}. Try another code.',
        );
      }
    } on ScanIssue catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not check this code. Unlock the phone and try again.',
        );
      }
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final camera = _camera;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          if (camera != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: SizedBox(
                width: double.infinity,
                height: 250,
                child: MobileScanner(
                  controller: camera,
                  onDetect: _detected,
                  tapToFocus: true,
                  errorBuilder: (_, error) => ColoredBox(
                    color: theme.colorScheme.surfaceContainer,
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.all(18),
                      children: [
                        const Text(
                          'Camera unavailable. Allow camera access in Settings, then retry.',
                          textAlign: TextAlign.center,
                        ),
                        TextButton(
                          onPressed: () => _cameraAction(camera.start),
                          child: const Text('Retry camera'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Center the code. Tap to focus.',
              textAlign: TextAlign.center,
            ),
            ValueListenableBuilder(
              valueListenable: camera,
              builder: (context, state, _) =>
                  state.torchState == TorchState.unavailable || !state.isRunning
                  ? const SizedBox.shrink()
                  : TextButton.icon(
                      onPressed: () => _cameraAction(camera.toggleTorch),
                      icon: const Icon(Icons.flashlight_on_outlined),
                      label: Text(
                        state.torchState == TorchState.on
                            ? 'Turn off light'
                            : 'Turn on light',
                      ),
                    ),
            ),
          ] else ...[
            CircleAvatar(
              radius: 52,
              backgroundColor: theme.colorScheme.surfaceContainer,
              child: Icon(
                Icons.contactless_outlined,
                size: 60,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 22),
            Text(
              widget.name,
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            if (_listening)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Hold the back of your phone against the sticker.',
                  textAlign: TextAlign.center,
                ),
              ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(color: theme.colorScheme.primary),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          if (camera == null && !_listening && _error != null)
            FilledButton(onPressed: _beginNfc, child: const Text('Retry NFC')),
        ],
      ),
    );
  }
}
