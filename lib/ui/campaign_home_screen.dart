import 'package:material_ui/material_ui.dart';

import '../engine/variants.dart';
import '../game/campaign.dart';
import '../game/campaign_store.dart';
import '../game/test_log.dart';
import 'campaign_screen.dart';
import 'theme.dart';

class CampaignHomeScreen extends StatefulWidget {
  const CampaignHomeScreen({super.key, required this.log});

  final TestLog log;

  @override
  State<CampaignHomeScreen> createState() => _CampaignHomeScreenState();
}

class _CampaignHomeScreenState extends State<CampaignHomeScreen> {
  final CampaignStore _store = const CampaignStore();
  final Map<int, CampaignGame?> _campaigns = {};
  String? _loadError;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadCampaigns();
  }

  Future<void> _loadCampaigns() async {
    try {
      final games = await Future.wait(variants.map(_store.load));
      if (!mounted) return;
      setState(() {
        for (int i = 0; i < variants.length; i++) {
          _campaigns[variants[i].id] = games[i];
        }
        _loadError = null;
        _loading = false;
      });
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = 'Could not load campaign saves: $error';
        _loading = false;
      });
    }
  }

  Future<void> _open(Variant variant, {bool fresh = false}) async {
    final old = _campaigns[variant.id];
    if (fresh && old != null) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Start a new campaign?'),
          content: Text('This replaces your progress in ${variant.name}.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep progress'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Start new'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    final game = fresh || old == null ? CampaignGame.start(variant) : old;
    try {
      await _store.save(game);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              CampaignScreen(game: game, store: _store, log: widget.log),
        ),
      );
      await _loadCampaigns();
    } on Exception catch (error) {
      if (mounted) _showError('Could not open campaign: $error');
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text('ChesSir Campaigns', style: headingStyle),
      backgroundColor: Palette.ground,
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _loadError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_loadError!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _loadCampaigns,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: [
                    Text(
                      'Choose a map',
                      style: headingStyle.copyWith(fontSize: 28),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Conquer provinces, recruit chess armies, and fight for the realm.',
                      style: TextStyle(color: Palette.muted, height: 1.35),
                    ),
                    const SizedBox(height: 14),
                    for (final variant in variants) _mapCard(variant),
                  ],
                ),
        ),
      ),
    ),
  );

  Widget _mapCard(Variant variant) {
    final game = _campaigns[variant.id];
    return Card(
      color: Palette.surface,
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${variant.id}. ${variant.name}',
              style: headingStyle.copyWith(fontSize: 19),
            ),
            const SizedBox(height: 2),
            Text(
              variant.twist,
              style: const TextStyle(color: Palette.muted, fontSize: 13),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: () => _open(variant),
                    child: Text(
                      game == null
                          ? 'Start campaign'
                          : 'Continue · Turn ${game.turn}',
                    ),
                  ),
                ),
                if (game != null) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Start a new campaign',
                    onPressed: () => _open(variant, fresh: true),
                    icon: const Icon(Icons.restart_alt),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
