import 'package:chessir/engine/core.dart';
import 'package:chessir/engine/variants.dart';
import 'package:chessir/game/campaign.dart';
import 'package:chessir/game/campaign_store.dart';
import 'package:chessir/game/test_log.dart';
import 'package:chessir/ui/campaign_home_screen.dart';
import 'package:chessir/ui/campaign_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  group('campaign maps', () {
    test('every chess style starts as a fixed twelve-province campaign', () {
      for (final variant in variants) {
        final game = CampaignGame.start(variant);
        expect(game.provinces, hasLength(12), reason: variant.name);
        expect(
          game.provinces.where((p) => p.owner == CampaignOwner.player),
          hasLength(3),
          reason: variant.name,
        );
        expect(
          game.provinces.where((p) => p.owner == CampaignOwner.rival),
          hasLength(3),
          reason: variant.name,
        );
        expect(game.provinces.first.army, contains(kKing));
      }
    });

    test('map terrain reflects the chosen chess style', () {
      expect(
        CampaignGame.start(variants[3]).provinces.map((p) => p.terrain).toSet(),
        contains(Terrain.water),
      );
      expect(
        CampaignGame.start(variants[4]).provinces.map((p) => p.terrain).toSet(),
        contains(Terrain.mountain),
      );
      expect(
        CampaignGame.start(variants[5]).provinces.map((p) => p.terrain).toSet(),
        contains(Terrain.forest),
      );
      expect(
        CampaignGame.start(variants[14]).provinces
            .map((p) => p.terrain)
            .toSet(),
        contains(Terrain.bridge),
      );
      expect(
        CampaignGame.start(variants[16]).provinces
            .map((p) => p.terrain)
            .toSet(),
        contains(Terrain.hill),
      );
    });

    test('campaign store resumes saved progress', () async {
      final store = const CampaignStore();
      final game = CampaignGame.start(variants[2]);
      game.recruit(8);
      await store.save(game);
      final restored = await store.load(variants[2]);
      expect(restored?.variant.id, 3);
      expect(restored?.provinces[8].queuedUnit, kPawn);
      await store.delete(variants[2]);
    });

    test('campaign battles use the stationed units on all 17 maps', () {
      for (final variant in variants) {
        final battle = CampaignGame.start(variant).attack(0, 1);
        final position = battle.position;
        expect(
          position.sq.where((code) => code != 0 && sideOf(code) == kWhite),
          hasLength(battle.attackers.length),
          reason: variant.name,
        );
        expect(
          position.sq.where((code) => code != 0 && sideOf(code) == kBlack),
          hasLength(battle.defenders.length),
          reason: variant.name,
        );
      }
    });
  });

  group('campaign turns', () {
    test('recruits arrive on the next turn and cost settlement income', () {
      final game = CampaignGame.start(variants[0]);
      final village = game.provinces.firstWhere(
        (p) =>
            p.owner == CampaignOwner.player &&
            p.settlement == Settlement.village,
      );
      final before = game.playerGold;
      final unitCount = village.army.length;
      game.recruit(village.id);
      expect(game.playerGold, before - 1);
      expect(village.army, hasLength(unitCount));
      game.endTurn();
      expect(village.army, hasLength(unitCount + 1));
      expect(game.turn, 2);
      expect(game.rivalTerritories, greaterThan(3));
    });

    test('friendly marches move a fixed army across adjacent provinces', () {
      final game = CampaignGame.start(variants[0]);
      final from = game.provinces[0];
      final to = game.provinces[4];
      final army = List<int>.of(from.army);
      game.march(from.id, to.id);
      expect(from.army, isEmpty);
      expect(to.army, containsAll(army));
      expect(to.army.where((unit) => unit == kKing), hasLength(1));
      expect(
        game.variant.startWithArmies(to.army, [kKing, kPawn]).sq,
        isNotEmpty,
      );
      expect(() => game.march(4, 8), throwsStateError);
    });

    test(
      'hostile marches return a deterministic battle and can auto-resolve',
      () {
        final game = CampaignGame.start(variants[0]);
        final battle = game.attack(0, 1);
        expect(battle.position.sq.where((c) => c != 0), isNotEmpty);
        final result = game.autoResolve(battle);
        game.resolveBattle(battle, result);
        expect(game.provinces[0].army, isEmpty);
        expect(game.provinces[1].owner, CampaignOwner.player);
        expect(game.provinces[1].army, contains(kKing));
      },
    );

    test('an empty province can be occupied without inventing defenders', () {
      final game = CampaignGame.start(variants[0]);
      game.provinces[1].army.clear();
      final battle = game.attack(0, 1);
      expect(battle.defenders, isEmpty);
      game.resolveBattle(battle, game.autoResolve(battle));
      expect(game.provinces[1].owner, CampaignOwner.player);
    });

    test('campaign state survives serialization', () {
      final game = CampaignGame.start(variants[6]);
      final village = game.provinces.firstWhere(
        (p) =>
            p.owner == CampaignOwner.player &&
            p.settlement == Settlement.village,
      );
      game.recruit(village.id);
      final restored = CampaignGame.fromJson(game.toJson());
      expect(restored.variant.id, game.variant.id);
      expect(restored.playerGold, game.playerGold);
      expect(restored.provinces[village.id].queuedUnit, kPawn);
      expect(
        restored.provinces.map((p) => p.owner),
        game.provinces.map((p) => p.owner),
      );
    });
  });

  testWidgets('Android campaign home opens a named strategic map', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(400, 860);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: CampaignHomeScreen(log: TestLog())),
    );
    await tester.pumpAndSettle();
    expect(find.text('ChesSir Campaigns'), findsOneWidget);
    expect(find.text('1. Classic Field'), findsOneWidget);
    await tester.tap(find.text('Start campaign').first);
    await tester.pumpAndSettle();
    expect(find.text('Turn 1   •   8 gold'), findsOneWidget);
    expect(find.text('End turn'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('campaign UI recruits and resolves a province attack', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(400, 860);
    addTearDown(tester.view.reset);
    final game = CampaignGame.start(variants[0]);
    await tester.pumpWidget(
      MaterialApp(
        home: CampaignScreen(
          game: game,
          store: const CampaignStore(),
          log: TestLog(),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('province-8')));
    await tester.pump();
    await tester.tap(find.text('Recruit Pawn · 1g'));
    await tester.pumpAndSettle();
    expect(find.text('Pawn arrives next turn'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('province-0')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('province-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Auto-resolve'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Your province'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (label, size, textScale) in [
    ('small Android phone', const Size(320, 568), 1.0),
    ('large Android text', const Size(360, 640), 1.5),
    ('Android landscape', const Size(1366, 768), 1.0),
  ]) {
    testWidgets('campaign board fits $label', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = size;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpWidget(
        MaterialApp(
          home: CampaignScreen(
            game: CampaignGame.start(variants[0]),
            store: const CampaignStore(),
            log: TestLog(),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull, reason: label);
    });
  }
}
