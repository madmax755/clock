import 'dart:convert';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'scan_data.dart';
import 'scanner.dart';
import 'tasks.dart';

class ScanTarget {
  final String id, type, name;
  final String _digest;
  final DateTime lastTested;

  const ScanTarget._(
    this.id,
    this.type,
    this.name,
    this._digest,
    this.lastTested,
  );

  factory ScanTarget._fromJson(Map<String, dynamic> data) => ScanTarget._(
    data['id'],
    data['type'],
    data['name'],
    data['digest'],
    DateTime.fromMillisecondsSinceEpoch(data['tested']),
  );

  Map<String, dynamic> _toJson() => {
    'id': id,
    'type': type,
    'name': name,
    'digest': _digest,
    'tested': lastTested.millisecondsSinceEpoch,
  };
}

class TargetLibrary extends ChangeNotifier {
  static const _index = 'daybreak.targets.v1';
  static const _keyName = 'daybreak.scanKey.v1';
  static const _vault = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  List<ScanTarget> _targets = const [];
  List<ScanTarget> get targets => _targets;
  List<int>? _key;
  String? storageError;

  ScanTarget? find(String id) => _targets.where((e) => e.id == id).firstOrNull;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final data = jsonDecode(prefs.getString(_index) ?? '[]') as List;
      _targets = List.unmodifiable(data.map((e) => ScanTarget._fromJson(e)));
      if (_targets.isNotEmpty) {
        final saved = await _vault.read(key: _keyName);
        _key = saved == null ? null : base64Decode(saved);
        if (_key == null) {
          storageError =
              'The scan key is missing. Unlink your old targets and pair them again.';
          notifyListeners();
          return;
        }
      }
      storageError = null;
    } catch (_) {
      storageError =
          'Could not load scan targets. Unlock your phone and try again.';
    }
    notifyListeners();
  }

  Future<void> _save(List<ScanTarget> next) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(
      _index,
      jsonEncode(next.map((e) => e._toJson()).toList()),
    )) {
      throw const ScanIssue('No space to save the target.');
    }
    _targets = List.unmodifiable(next);
    if (next.isEmpty) storageError = null;
    notifyListeners();
  }

  Future<String> _digest(String value) async {
    if (_key == null) {
      if (_targets.isNotEmpty || storageError != null) {
        throw const ScanIssue(
          'Unlock this phone and check your targets in Challenges.',
        );
      }
      final key = randomBytes(32);
      await _vault.write(key: _keyName, value: base64Encode(key));
      final stored = await _vault.read(key: _keyName);
      if (stored != base64Encode(key)) {
        throw const ScanIssue(
          'Could not secure the scan key. Try again after unlocking.',
        );
      }
      _key = key;
    }
    return fingerprint(_key!, value);
  }

  /// A missing device key must never turn a failed check into a match.
  Future<bool> verify(ScanTarget target, String value) async {
    if (await _digest(value) != target._digest || find(target.id) != target) {
      return false;
    }
    final checked = ScanTarget._(
      target.id,
      target.type,
      target.name,
      target._digest,
      DateTime.now(),
    );
    try {
      await _save([
        for (final item in targets) item == target ? checked : item,
      ]);
    } catch (_) {
      // Losing a test timestamp must never block a successful dismissal.
    }
    return true;
  }

  Future<ScanTarget?> enroll(BuildContext context) async {
    if (storageError != null) {
      _notify(context, storageError!);
      return null;
    }
    return Navigator.push<ScanTarget>(
      context,
      MaterialPageRoute(builder: (_) => _Enrollment(library: this)),
    );
  }

  Future<ScanTarget> _add(String name, String type, String digest) async {
    final match = _targets.where((t) => t._digest == digest).firstOrNull;
    if (match != null) return match;
    final target = ScanTarget._(
      const Uuid().v4(),
      type,
      name,
      digest,
      DateTime.now(),
    );
    await _save([...targets, target]);
    return target;
  }
}

void _notify(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

const _types = <String, (String, IconData)>{
  'qr': ('QR code', Icons.qr_code_rounded),
  'barcode': ('Barcode', Icons.view_week_rounded),
  'nfc': ('NFC sticker', Icons.contactless_outlined),
  'math': ('Mental math', Icons.calculate_outlined),
  'memory': ('Memory', Icons.grid_view_rounded),
  'taps': ('Paced taps', Icons.touch_app_outlined),
};

class ChallengeLibraryPage extends StatelessWidget {
  const ChallengeLibraryPage({
    super.key,
    required this.library,
    required this.linkedAlarms,
  });
  final TargetLibrary library;
  final List<String> Function(String targetId) linkedAlarms;

  Future<void> _try(BuildContext context, String task, String label) async {
    final passed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (ctx) => Scaffold(
          appBar: AppBar(title: Text(label)),
          body: SafeArea(
            child: ChallengeTask(
              task: task,
              library: library,
              onComplete: () => Navigator.pop(ctx, true),
            ),
          ),
        ),
      ),
    );
    if (passed == true && context.mounted) {
      _notify(context, 'Test passed · $label');
    }
  }

  Future<void> _remove(BuildContext context, ScanTarget target) async {
    final linked = linkedAlarms(target.id);
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(
          linked.isNotEmpty ? 'Target in use' : 'Remove ${target.name}?',
        ),
        content: Text(
          linked.isNotEmpty
              ? 'Change the challenge on these alarms before removing this target.\n\n${linked.join('\n')}'
              : 'You’ll need to scan it again to use it. This won’t change the original code or tag.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(linked.isEmpty ? 'Cancel' : 'Got it'),
          ),
          if (linked.isEmpty)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Remove'),
            ),
        ],
      ),
    );
    if (yes != true || linkedAlarms(target.id).isNotEmpty) return;
    try {
      await library._save([...library.targets]..remove(target));
    } catch (_) {
      if (context.mounted) {
        _notify(context, 'Could not remove the target. Try again.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Challenges')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: library,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            children: [
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xff453247), Color(0xff25243b)],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.wb_twilight_rounded,
                      size: 36,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Give yourself a reason to get up',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Pair a QR code, a product barcode or an NFC sticker in another room. Test it here before bed.',
                    ),
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('Add a target'),
                      onPressed: () async {
                        final target = await library.enroll(context);
                        if (context.mounted && target != null) {
                          _notify(context, 'Ready to use · ${target.name}');
                        }
                      },
                    ),
                  ],
                ),
              ),
              if (library.storageError case final String error)
                ListTile(
                  title: Text(error),
                  trailing: IconButton(
                    tooltip: 'Retry',
                    onPressed: library.load,
                    icon: const Icon(Icons.refresh),
                  ),
                ),
              if (library.targets.isNotEmpty) ...[
                _section(context, 'Saved targets'),
                for (final target in library.targets)
                  Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 5,
                      ),
                      leading: Icon(
                        _types[target.type]?.$2,
                        color: theme.colorScheme.primary,
                      ),
                      title: Text(target.name),
                      subtitle: Text(
                        '${_types[target.type]?.$1} · Last tested ${MaterialLocalizations.of(context).formatShortDate(target.lastTested)}${linkedAlarms(target.id).isEmpty ? '' : '\n${linkedAlarms(target.id).join(' · ')}'}',
                      ),
                      onTap: () => _try(context, target.id, target.name),
                      trailing: IconButton(
                        tooltip: 'Remove ${target.name}',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _remove(context, target),
                      ),
                    ),
                  ),
                const Text('Tap a target to scan it again.'),
              ],
              _section(context, 'No equipment'),
              Card(
                child: Column(
                  children: [
                    for (final type in ['math', 'memory', 'taps'])
                      ListTile(
                        leading: Icon(
                          _types[type]!.$2,
                          color: theme.colorScheme.primary,
                        ),
                        title: Text(_types[type]!.$1),
                        trailing: const Icon(Icons.play_circle_outline),
                        onTap: () => _try(context, type, _types[type]!.$1),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Tests are silent. Your camera images and tag contents aren’t saved.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _section(BuildContext context, String name) => Padding(
    padding: const EdgeInsets.only(top: 26, bottom: 10),
    child: Text(
      name,
      style: Theme.of(
        context,
      ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
    ),
  );
}

class _Enrollment extends StatefulWidget {
  const _Enrollment({required this.library});
  final TargetLibrary library;
  @override
  State<_Enrollment> createState() => _EnrollmentState();
}

class _EnrollmentState extends State<_Enrollment> {
  final _name = TextEditingController();
  final _card = GlobalKey();
  final _token = 'daybreak-${base64UrlEncode(randomBytes(18))}';
  String _type = 'qr';
  bool _generate = false;
  bool _write = false;
  bool _scanning = false;
  bool _busy = false;
  String? _expected;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _share() async {
    try {
      final box =
          _card.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final origin = box.localToGlobal(Offset.zero) & box.size;
      final image = await box.toImage(pixelRatio: 4);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (!mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(bytes!.buffer.asUint8List(), mimeType: 'image/png'),
          ],
          fileNameOverrides: ['daybreak.png'],
          sharePositionOrigin: origin,
        ),
      );
    } catch (_) {
      if (mounted) {
        _notify(
          context,
          'Could not share the card. Try again or use a screenshot.',
        );
      }
    }
  }

  Future<void> _start() async {
    if (_busy) return;
    if (_name.text.trim().isEmpty) {
      _notify(context, 'Give your target a name first.');
      return;
    }
    _busy = true;
    FocusScope.of(context).unfocus();
    try {
      if (_type == 'qr' && _generate) {
        _expected = await widget.library._digest('qr:$_token');
      }
      if (mounted) setState(() => _scanning = true);
    } catch (_) {
      if (mounted) {
        _notify(
          context,
          'Could not open secure storage. Unlock the phone and retry.',
        );
      }
    } finally {
      _busy = false;
    }
  }

  Future<bool> _read(String data) async {
    if (_busy) return false;
    final digest = await widget.library._digest(data);
    if (!mounted) return false;
    if (_expected == null) {
      setState(() {
        _expected = digest;
        _scanning = false;
      });
      return true;
    }
    if (_expected != digest) return false;
    _busy = true;
    try {
      final target = await widget.library._add(
        _name.text.trim(),
        _type,
        digest,
      );
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        Navigator.pop(context, target);
      }
      return true;
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final check = _expected != null;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(check ? 'Verify target' : 'New target')),
      body: SafeArea(
        child: _scanning
            ? ScanPanel(
                type: _type,
                name: _name.text.trim(),
                initialize: !check && _type == 'nfc' && _write,
                onRead: _read,
              )
            : ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 14,
                ),
                children: [
                  if (check) ...[
                    Icon(
                      Icons.check_circle_outline_rounded,
                      color: theme.colorScheme.primary,
                      size: 60,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'One more scan',
                      style: theme.textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Move your phone away from ${_name.text.trim()}. Scan it again to make sure it works before adding it to an alarm.',
                    ),
                  ] else ...[
                    Text(
                      'What will you scan?',
                      style: theme.textTheme.titleLarge,
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final key in ['qr', 'barcode', 'nfc'])
                          ChoiceChip(
                            avatar: Icon(_types[key]!.$2, size: 20),
                            label: Text(_types[key]!.$1),
                            selected: _type == key,
                            showCheckmark: false,
                            onSelected: (_) => setState(() {
                              _type = key;
                              _write = false;
                              _generate = false;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    TextField(
                      controller: _name,
                      maxLength: 40,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        labelText: 'Target name',
                        hintText: _type == 'barcode'
                            ? 'Toothpaste'
                            : 'Bathroom mirror',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    if (_type == 'qr') ...[
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Make a printable QR card'),
                        value: _generate,
                        onChanged: (v) => setState(() => _generate = v),
                      ),
                      if (_generate) ...[
                        const Text(
                          'Share or print the card now, then scan the copy. The original disappears when you leave this screen.',
                        ),
                        const SizedBox(height: 16),
                        Center(
                          child: RepaintBoundary(
                            key: _card,
                            child: QrImageView(
                              data: _token,
                              backgroundColor: Colors.white,
                              size: 220,
                              padding: const EdgeInsets.all(22),
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _share,
                          icon: const Icon(Icons.ios_share_rounded),
                          label: const Text('Share QR card'),
                        ),
                      ] else
                        const Text(
                          'Scan any printed QR code. Links stay closed.',
                        ),
                    ],
                    if (_type == 'barcode')
                      const Text(
                        'Choose an everyday product with an EAN, UPC-A or Code 128 barcode.',
                      ),
                    if (_type == 'nfc') ...[
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Set up blank sticker'),
                        value: _write,
                        onChanged: (v) => setState(() => _write = v),
                      ),
                      Text(
                        _write
                            ? 'This writes a random ID only to a blank, writable NDEF sticker. Keep your phone close until verified.'
                            : 'Read a sticker that already contains an NDEF message. Its contents stay unchanged.',
                      ),
                    ],
                  ],
                  const SizedBox(height: 26),
                  FilledButton(
                    onPressed: _start,
                    child: Text(
                      check || _generate
                          ? 'Scan to verify'
                          : _write
                          ? 'Write to blank sticker'
                          : _type == 'nfc'
                          ? 'Read sticker'
                          : 'Start scanning',
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
