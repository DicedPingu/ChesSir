import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/core.dart';
import '../engine/variants.dart';
import '../game/test_log.dart';
import 'board_view.dart';
import 'briefing_screen.dart';
import 'campaign_home_screen.dart';
import 'theme.dart';

class MenuScreen extends StatelessWidget {
  const MenuScreen({super.key, required this.log});

  final TestLog log;

  static final Map<int, Position> _previews = {};

  static Position _preview(Variant v) =>
      _previews.putIfAbsent(v.id, () => v.start(v.id * 7 + 1));

  Future<void> _copyReport(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: log.report()));
    messenger.showSnackBar(const SnackBar(content: Text('Test report copied')));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: log,
        builder: (context, _) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView.builder(
              padding: EdgeInsets.fromLTRB(
                16,
                20,
                16,
                16 + MediaQuery.paddingOf(context).bottom,
              ),
              itemCount: variants.length + 1,
              itemBuilder: (context, i) =>
                  i == 0 ? _header(context) : _tile(context, variants[i - 1]),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _header(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('ChesSir', style: headingStyle.copyWith(fontSize: 34)),
        const SizedBox(height: 4),
        Text(
          '17 chessboard battlefields. Each has its own style and rules.',
          style: const TextStyle(color: Palette.muted, fontSize: 15),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => CampaignHomeScreen(log: log),
            ),
          ),
          icon: const Icon(Icons.explore_outlined),
          label: const Text('Try experimental campaign map'),
        ),
        if (!log.isEmpty) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _copyReport(context),
            icon: const Icon(Icons.copy_all_outlined),
            label: const Text('Copy test report'),
          ),
        ],
      ],
    ),
  );

  Widget _tile(BuildContext context, Variant v) {
    final r = log.of(v.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Palette.surface,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => BriefingScreen(variant: v, log: log),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                ExcludeSemantics(child: BoardThumb(_preview(v))),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${v.id}. ${v.name}',
                        style: headingStyle.copyWith(fontSize: 19),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        v.twist,
                        style: const TextStyle(
                          color: Palette.muted,
                          fontSize: 14,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 10,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text('${v.w}×${v.h}', style: _meta),
                          if (r.played > 0)
                            Text(
                              '${r.won} won, ${r.lost} lost, ${r.drawn} drawn',
                              style: _meta,
                            ),
                          if (r.verdict != null) VerdictTag(r.verdict!),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static const TextStyle _meta = TextStyle(color: Palette.text, fontSize: 13);
}

class VerdictTag extends StatelessWidget {
  const VerdictTag(this.verdict, {super.key});

  final Verdict verdict;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (verdict) {
      Verdict.keep => (Icons.check_circle, Palette.good),
      Verdict.maybe => (Icons.help, Palette.accent),
      Verdict.drop => (Icons.cancel, const Color(0xFFEF7F6E)),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 4),
        Text(
          verdict.label,
          style: TextStyle(
            color: color,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
