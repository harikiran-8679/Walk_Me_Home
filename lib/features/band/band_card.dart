import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/time_format.dart';
import '../../core/providers/app_providers.dart';
import '../../core/widgets/app_card.dart';
import '../../domain/services/cloud_service.dart';

class BandCard extends ConsumerWidget {
  const BandCard({super.key, required this.active});
  final bool active;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final band =
        ref.watch(bandStatusProvider).asData?.value ??
        ref.read(bandLinkProvider).currentStatus;
    final seen = band.updatedAt?.toLocal();
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'GSM + GNSS band',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (!active) const Text('Start a Live journey to pair a band.'),
          if (active && band.bandId == null)
            OutlinedButton.icon(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(builder: (_) => const PairBandScreen()),
              ),
              icon: const Icon(Icons.cell_tower),
              label: const Text('Pair band'),
            ),
          if (active && band.bandId != null) ...[
            if (band.lat != null)
              Text(
                '${band.simulated ? "Simulator coordinates" : "Band GNSS"} · ${fixLabel(band.fixAt, stale: !band.isConnected)}',
              ),
            Text('${band.bandId} · ${band.monitorStatus}'),
            Text(
              seen == null ? 'Waiting for first packet' : 'Last seen · $seen',
            ),
            Text(
              'Battery ${band.batteryPercent ?? "—"}% · Signal ${band.signal ?? "—"} dBm',
            ),
            Text(
              band.lat == null
                  ? 'GNSS unavailable'
                  : 'GNSS · ${band.lat!.toStringAsFixed(5)}, ${band.lng!.toStringAsFixed(5)}',
            ),
          ],
        ],
      ),
    );
  }
}

class PairBandScreen extends ConsumerStatefulWidget {
  const PairBandScreen({super.key});
  @override
  ConsumerState<PairBandScreen> createState() => _PairBandState();
}

class _PairBandState extends ConsumerState<PairBandScreen> {
  final id = TextEditingController();
  final code = TextEditingController();
  String? error;
  bool busy = false;
  @override
  void dispose() {
    id.dispose();
    code.dispose();
    super.dispose();
  }

  Future<void> pair() async {
    if (id.text.trim().isEmpty ||
        !RegExp(r'^[a-fA-F0-9]{16}$').hasMatch(code.text.trim())) {
      setState(
        () => error = 'Enter the band ID and 16-character pairing code.',
      );
      return;
    }
    setState(() => busy = true);
    try {
      await ref
          .read(cloudServiceProvider)
          .pairBand(id.text.trim(), code.text.trim().toLowerCase());
      if (mounted) Navigator.pop(context);
    } on CloudFailure {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Pairing failed. Check the connection, ID and code. A band can join only one active journey.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Pair band')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Pair for this journey. Monitoring starts with the first packet. Use the pairing code from your band or simulator.',
        ),
        const SizedBox(height: 20),
        TextField(
          controller: id,
          decoration: const InputDecoration(labelText: 'Band ID'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: code,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'Pairing code'),
        ),
        if (error != null) Text(error!),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: busy ? null : pair,
          child: Text(busy ? 'Connecting…' : 'Pair for this journey'),
        ),
      ],
    ),
  );
}
