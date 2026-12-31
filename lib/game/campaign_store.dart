import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../engine/variants.dart';
import 'campaign.dart';

class CampaignStore {
  const CampaignStore();

  String _key(int mapId) => 'campaign.$mapId';

  Future<CampaignGame?> load(Variant variant) async {
    final text = await SharedPreferencesAsync().getString(_key(variant.id));
    if (text == null) return null;
    final decoded = jsonDecode(text);
    if (decoded is! Map) {
      throw const FormatException('Invalid campaign save.');
    }
    final game = CampaignGame.fromJson(Map<String, Object?>.from(decoded));
    if (game.variant.id != variant.id) {
      throw const FormatException('Campaign save belongs to another map.');
    }
    return game;
  }

  Future<void> save(CampaignGame game) => SharedPreferencesAsync().setString(
    _key(game.variant.id),
    jsonEncode(game.toJson()),
  );

  Future<void> delete(Variant variant) =>
      SharedPreferencesAsync().remove(_key(variant.id));
}
