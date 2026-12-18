import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../emergency/emergency_controller.dart';
import '../journey/journey_controller.dart';

class BackendStatus extends ConsumerStatefulWidget {
  const BackendStatus({super.key});

  @override
  ConsumerState<BackendStatus> createState() => _BackendStatusState();
}

class _BackendStatusState extends ConsumerState<BackendStatus> {
  Timer? _timer;
  bool _checked = false;

  @override
  void initState() {
    super.initState();
    if (ref.read(appModeProvider) == AppMode.live) {
      _probe();
      _timer = Timer.periodic(const Duration(seconds: 15), (_) => _probe());
    }
  }

  Future<void> _probe() async {
    final cloud = ref.read(cloudServiceProvider);
    final ok = await cloud.healthy();
    if (!mounted || cloud != ref.read(cloudServiceProvider)) return;
    final journey = ref.read(journeyControllerProvider);
    if (!journey.isActive) {
      ref.read(backendOfflineProvider.notifier).setOffline(!ok);
      if (!ok &&
          ModalRoute.of(context)?.isCurrent == true &&
          ref.read(emergencyControllerProvider).phase == EmergencyPhase.idle) {
        ref.read(appModeProvider.notifier).select(AppMode.demo);
      }
    }
    if (mounted) setState(() => _checked = true);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final demo = ref.watch(appModeProvider) == AppMode.demo;
    if (ref.watch(backendOfflineProvider)) {
      return Container(
        color: AppColors.orangeSoft,
        padding: const EdgeInsets.all(10),
        child: Text(
          demo
              ? 'Backend unreachable. Switched to Demo (simulated). Select Live to retry.'
              : 'Backend unreachable. Monitoring is unconfirmed. Retrying…',
        ),
      );
    }
    if (demo) return const SizedBox.shrink();
    return Text(_checked ? 'Backend online' : 'Checking backend…');
  }
}

class BackendSettingsButton extends StatelessWidget {
  const BackendSettingsButton({super.key});

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: IconButton(
      onPressed: () =>
          showDialog<void>(context: context, builder: (_) => const _Settings()),
      icon: const Icon(Icons.settings_outlined, size: 18),
      tooltip: 'Backend URL',
    ),
  );
}

class _Settings extends ConsumerStatefulWidget {
  const _Settings();
  @override
  ConsumerState<_Settings> createState() => _SettingsState();
}

class _SettingsState extends ConsumerState<_Settings> {
  late final url = TextEditingController(text: ref.read(backendUrlProvider));
  bool busy = false;
  String? message;
  bool valid = false;

  @override
  void dispose() {
    url.dispose();
    super.dispose();
  }

  Future<void> testConnection() async {
    final uri = Uri.tryParse(url.text.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      setState(
        () => message = 'Enter an HTTPS origin without a path or credentials.',
      );
      return;
    }
    setState(() => busy = true);
    final ok = await ref.read(backendProbeProvider)(uri.origin);
    if (!mounted) return;
    setState(() {
      busy = false;
      valid = ok;
      message = ok
          ? 'Backend online'
          : 'Connection failed. Check the URL and worker.';
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Backend URL'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Only use a trusted server. Live GPS and battery data will be sent here.',
        ),
        TextField(
          controller: url,
          enabled: !busy,
          keyboardType: TextInputType.url,
          autocorrect: false,
          onChanged: (_) => setState(() {
            valid = false;
            message = null;
          }),
        ),
        if (message != null) Text(message!),
        TextButton(
          onPressed: busy ? null : testConnection,
          child: Text(busy ? 'Checking…' : 'Test connection'),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: !valid || busy
            ? null
            : () async {
                if (ref.read(journeyControllerProvider).isActive ||
                    ref.read(emergencyControllerProvider).phase !=
                        EmergencyPhase.idle) {
                  return;
                }
                await ref
                    .read(backendUrlProvider.notifier)
                    .save(Uri.parse(url.text.trim()).origin);
                if (!mounted) return;
                ref.read(backendOfflineProvider.notifier).setOffline(false);
                ref.read(appModeProvider.notifier).select(AppMode.live);
                if (context.mounted) Navigator.pop(context);
              },
        child: const Text('Save and use Live'),
      ),
    ],
  );
}
