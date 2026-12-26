import 'dart:async';
import 'dart:ffi' show Abi;

import 'package:material_ui/material_ui.dart';
import 'package:ota_update/ota_update.dart';

import 'api.dart';
import 'widgets.dart';

Future<void> checkForUpdates(BuildContext context) async {
  final v = await Session.I.checkUpdate();
  if (!context.mounted) return;
  if (v == null) {
    showMsg(context, 'You have the latest version ($appVersion)');
    return;
  }
  final size = Session.I.latest?['size'];
  if (await confirmDialog(
    context,
    title: 'Update to version $v?',
    body:
        'The new version${size == null ? '' : ' ($size)'} downloads inside the app, then Android asks you to install it. '
        'You stay logged in and keep all your data.',
    action: 'Update now',
  )) {
    if (context.mounted) await installUpdate(context);
  }
}

Future<void> installUpdate(BuildContext context) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => const _UpdateDialog(),
);

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog();
  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  double? progress;
  String status = 'Starting download…';
  String? error;
  bool done = false;
  StreamSubscription<OtaEvent>? sub;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    // 32 bit phones need the armv7 apk
    final old = Abi.current() == Abi.androidArm;
    final file = old ? 'bloodbank-armv7.apk' : 'bloodbank.apk';
    final sha = Session.I.latest?[old ? 'sha256_armv7' : 'sha256'] as String?;
    setState(() {
      error = null;
      done = false;
      progress = null;
      status = 'Starting download…';
    });
    try {
      sub = OtaUpdate()
          .execute(
            '$siteUrl/downloads/$file',
            destinationFilename: 'bloodbank-update.apk',
            sha256checksum: sha,
          )
          .listen(_onEvent, onError: (Object e) => _fail('$e'));
    } catch (e) {
      _fail('$e');
    }
  }

  void _onEvent(OtaEvent e) {
    if (!mounted) return;
    switch (e.status) {
      case OtaStatus.DOWNLOADING:
        final p = double.tryParse(e.value ?? '');
        setState(() {
          progress = p == null ? null : p / 100;
          status = p == null ? 'Downloading…' : 'Downloading… ${p.round()}%';
        });
      case OtaStatus.INSTALLING:
      case OtaStatus.INSTALLATION_DONE:
        setState(() {
          done = true;
          progress = 1;
          status = 'Downloaded. Tap "Install" on the next screen.';
        });
      case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
        _fail(
          'Android needs your OK to install updates. Allow "Install unknown apps" for Blood Bank, then try again.',
        );
      case OtaStatus.CHECKSUM_ERROR:
        _fail('The download was damaged. Please try again.');
      case OtaStatus.DOWNLOAD_ERROR:
        _fail('Download failed. Check your internet and try again.');
      case OtaStatus.CANCELED:
        Navigator.of(context).pop();
      default:
        _fail('Could not update: ${e.value ?? e.status.name}');
    }
  }

  void _fail(String msg) {
    if (!mounted) return;
    setState(() {
      error = msg;
      progress = null;
    });
  }

  @override
  void dispose() {
    sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        error != null ? 'Update not finished' : 'Updating Blood Bank',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (error == null) ...[
            LinearProgressIndicator(
              value: progress,
              color: brandRed,
              backgroundColor: brandRed.withValues(alpha: .12),
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
            ),
            const SizedBox(height: 12),
            Text(status),
          ] else
            Text(error!),
        ],
      ),
      actions: [
        if (error != null) ...[
          TextButton(
            onPressed: () => openSite(context),
            child: const Text('Use website'),
          ),
          FilledButton(onPressed: _start, child: const Text('Try again')),
        ] else if (done)
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          )
        else
          TextButton(
            onPressed: () async {
              await OtaUpdate().cancel();
              if (context.mounted) Navigator.of(context).pop();
            },
            child: const Text('Cancel'),
          ),
      ],
    );
  }
}

class AppUpdateCard extends StatefulWidget {
  const AppUpdateCard({super.key});
  @override
  State<AppUpdateCard> createState() => _AppUpdateCardState();
}

class _AppUpdateCardState extends State<AppUpdateCard> {
  late Future<String?> check = Session.I.checkUpdate();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: check,
      builder: (context, snap) {
        final v = snap.data;
        final checking = snap.connectionState != ConnectionState.done;
        return Card(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: v != null ? okGreen : Colors.grey.shade300,
              width: v != null ? 1.5 : 1,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: Row(
              children: [
                Icon(
                  v != null ? Icons.system_update : Icons.verified_outlined,
                  color: v != null ? okGreen : Colors.grey.shade700,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'App update',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        checking
                            ? 'Version $appVersion · checking…'
                            : v != null
                            ? 'Version $v is ready (you have $appVersion)'
                            : 'Version $appVersion · up to date',
                        style: TextStyle(color: Colors.grey.shade700),
                      ),
                    ],
                  ),
                ),
                if (v != null)
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: okGreen),
                    onPressed: () => installUpdate(context),
                    child: const Text('Update'),
                  )
                else
                  TextButton(
                    onPressed: checking
                        ? null
                        : () => setState(() => check = Session.I.checkUpdate()),
                    child: const Text('Check'),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
