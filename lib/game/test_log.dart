import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine/ai.dart';
import '../engine/core.dart';
import '../engine/variants.dart';

enum Verdict {
  keep('Keep'),
  maybe('Maybe'),
  drop('Drop');

  const Verdict(this.label);
  final String label;
}

class VariantRecord {
  int won = 0, lost = 0, drawn = 0;
  Verdict? verdict;

  int get played => won + lost + drawn;
}

/// What the tester did and thought, kept on the device.
class TestLog extends ChangeNotifier {
  final Map<int, VariantRecord> _records = {};
  AiLevel level = AiLevel.normal;
  int side = kWhite;

  /// People playing: 0 watches the computer, 2 share the device.
  int players = 1;

  static const String _key = 'testlog';

  VariantRecord of(int id) => _records.putIfAbsent(id, VariantRecord.new);

  bool get isEmpty =>
      _records.values.every((r) => r.played == 0 && r.verdict == null);

  int get judged =>
      variants.where((v) => _records[v.id]?.verdict != null).length;

  Future<void> load() async {
    try {
      final text = await SharedPreferencesAsync().getString(_key);
      if (text == null) return;
      final data = jsonDecode(text) as Map<String, dynamic>;
      level = AiLevel.values.byName(data['level'] as String);
      side = data['side'] as int;
      players = data['players'] as int? ?? 1;
      (data['variants'] as Map<String, dynamic>).forEach((id, value) {
        final r = of(int.parse(id));
        final m = value as Map<String, dynamic>;
        r
          ..won = m['w'] as int
          ..lost = m['l'] as int
          ..drawn = m['d'] as int
          ..verdict = Verdict.values.asNameMap()[m['v']];
      });
    } on Exception catch (e) {
      // The game stays playable without its history.
      debugPrint('Could not read the test log: $e');
    }
    notifyListeners();
  }

  void setLevel(AiLevel value) {
    level = value;
    _save();
  }

  void setSide(int value) {
    side = value;
    _save();
  }

  void setPlayers(int value) {
    players = value;
    _save();
  }

  void addResult(int id, int winner, int player) {
    final r = of(id);
    if (winner == kDraw) {
      r.drawn++;
    } else if (winner == player) {
      r.won++;
    } else {
      r.lost++;
    }
    _save();
  }

  /// Sets the verdict, or clears it when it is chosen again.
  void judge(int id, Verdict verdict) {
    final r = of(id);
    r.verdict = r.verdict == verdict ? null : verdict;
    _save();
  }

  /// Plain text to paste into a chat or an issue.
  String report() {
    final lines = [
      for (final v in variants)
        if (of(v.id) case final r when r.played > 0 || r.verdict != null)
          '${v.id}. ${v.name}: ${r.verdict?.label ?? 'no verdict'}'
              ' (won ${r.won}, lost ${r.lost}, drawn ${r.drawn})',
    ];
    return ['ChesSir test report', ...lines].join('\n');
  }

  Future<void> _save() async {
    notifyListeners();
    final data = {
      'level': level.name,
      'side': side,
      'players': players,
      'variants': {
        for (final e in _records.entries)
          if (e.value.played > 0 || e.value.verdict != null)
            '${e.key}': {
              'w': e.value.won,
              'l': e.value.lost,
              'd': e.value.drawn,
              'v': e.value.verdict?.name,
            },
      },
    };
    try {
      await SharedPreferencesAsync().setString(_key, jsonEncode(data));
    } on Exception catch (e) {
      debugPrint('Could not save the test log: $e');
    }
  }
}
