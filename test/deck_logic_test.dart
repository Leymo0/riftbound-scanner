import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riftbound_scanner/cards.dart';
import 'package:riftbound_scanner/model.dart';
import 'package:riftbound_scanner/pickers.dart';

late CardDb db;

/// A fresh app with one or two bulks. The real card list is used.
(AppState, Bulk, Bulk) setUpApp(Map<String, int> one, [Map<String, int> two = const {}]) {
  final app = AppState(db);
  final a = Bulk('a', 'Binder')..cards.addAll(one);
  final b = Bulk('b', 'Box')..cards.addAll(two);
  app.bulks.addAll([a, b]);
  return (app, a, b);
}

Map<String, int> picks(AppState app, Deck d) => app.reports[d.id]!.picks['main|OGN-066'] ?? {};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => db = await CardDb.load());

  test('versions are recognised', () {
    expect(artOf(db.byKey['OGN-066']), Art.base);
    expect(artOf(db.byKey['OGN-066a']), Art.alt);
    expect(artOf(db.byKey['OGN-303']), Art.over);
    expect(artOf(db.byKey['OGN-303*']), Art.signed);
    expect(artOf(db.byKey['UNL-238']), Art.signed); // Baron Nashor, Ultimate
  });

  test('base cards first by default, alt art fills the rest', () {
    final (app, _, _) = setUpApp({'OGN-066': 2, 'OGN-066a': 2});
    final d = Deck('d', 'Ahri', main: {'OGN-066': 3}, sources: ['a']);
    app.addDeck(d);
    expect(picks(app, d), {'OGN-066': 2, 'OGN-066a': 1});
    expect(app.reports['d']!.missingTotal, 0);
    expect(app.reports['d']!.artCount, {Art.base: 2, Art.alt: 1});
  });

  test('changing the order changes the pick', () {
    final (app, _, _) = setUpApp({'OGN-066': 2, 'OGN-066a': 2});
    final d = Deck('d', 'Ahri', main: {'OGN-066': 3}, sources: ['a'], artOrder: [Art.alt]);
    app.addDeck(d);
    expect(d.artOrder, [Art.alt, Art.base, Art.over, Art.signed]);
    expect(picks(app, d), {'OGN-066a': 2, 'OGN-066': 1});
  });

  test('version order beats bulk order', () {
    final (app, _, _) = setUpApp({'OGN-066a': 3}, {'OGN-066': 1});
    final d = Deck('d', 'Ahri', main: {'OGN-066': 2}, sources: ['a', 'b']);
    app.addDeck(d);
    expect(picks(app, d), {'OGN-066': 1, 'OGN-066a': 1});
  });

  test('free copies come before shared ones, and a deck never counts a copy twice', () {
    final (app, _, _) = setUpApp({'OGN-066': 1, 'OGN-066a': 1});
    final one = Deck('1', 'One', main: {'OGN-066': 1}, sources: ['a']);
    final two = Deck('2', 'Two', main: {'OGN-066': 3}, sources: ['a']);
    app.addDeck(one);
    app.addDeck(two);
    expect(picks(app, one), {'OGN-066': 1});
    expect(app.reports['2']!.alloc.values.first, 2);
    expect(app.reports['2']!.missingTotal, 1);
    two.allowShared = false;
    app.changed();
    expect(picks(app, two), {'OGN-066a': 1});
  });

  test('main deck and sideboard split the copies', () {
    final (app, _, _) = setUpApp({'OGN-066': 2, 'OGN-066a': 1});
    final d = Deck('d', 'Ahri', main: {'OGN-066': 2}, side: {'OGN-066': 1}, sources: ['a']);
    app.addDeck(d);
    expect(picks(app, d), {'OGN-066': 2});
    expect(app.reports['d']!.picks['side|OGN-066'], {'OGN-066a': 1});
  });

  test('the order is saved, and old decks still load', () {
    final d = Deck('d', 'x', artOrder: [Art.signed, Art.over, Art.alt, Art.base]);
    expect(Deck.fromJson(d.toJson()).artOrder, d.artOrder);
    final old = d.toJson()..remove('art');
    expect(Deck.fromJson(old).artOrder, Art.values);
  });

  test('suggestions while typing', () {
    List<String> s(String q) => [for (final c in db.suggest(q)) c.name];
    expect(s('a'), isEmpty);
    expect(s('ahri').length, lessThanOrEqualTo(5));
    expect(s('ahri').first, startsWith('Ahri'));
    expect(s('ahri, all').first, 'Ahri, Alluring');
    expect(s('allur').first, 'Ahri, Alluring');
    expect(s('baron nashr'), contains('Baron Nashor')); // typo
    expect(db.suggest('ogn-066a').first.code, 'OGN-066a');
    expect(db.suggest('ahri', types: {'Legend'}).every((c) => c.type == 'Legend'), isTrue);
  });

  test('tapping a suggestion fills in the line and it reads back as the same card', () {
    for (final code in ['OGN-066', 'OGN-066a', 'OGN-303*']) {
      final c = db.byKey[code]!;
      final (text, cursor) = fillLine('2 Defy\n3 ahr', 12, c);
      expect(text, '2 Defy\n3 ${c.name} ($code)\n');
      expect(cursor, text.length);
      final r = AppState(db).parseImport(text);
      expect(r.cards[code], 3);
      expect(r.unmatched, isEmpty);
    }
    final (mid, at) = fillLine('ahr\n2 Defy', 3, db.byKey['OGN-066']!);
    expect(mid, '1 Ahri, Alluring (OGN-066)\n2 Defy');
    expect(at, mid.indexOf('2 Defy'));
  });

  testWidgets('the order bar fits a small phone and can be dragged', (t) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var order = List<Art>.of(Art.values);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (_, set) => ArtOrderBar(
              order: order, used: const {Art.base: 38, Art.alt: 2}, onChanged: (l) => set(() => order = l)),
        ),
      ),
    ));
    expect(t.takeException(), isNull);
    final g = await t.startGesture(t.getCenter(find.text('Alt art')));
    await t.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 6; i++) {
      await g.moveBy(const Offset(-18, 0));
      await t.pump(const Duration(milliseconds: 60));
    }
    await g.up();
    await t.pumpAndSettle();
    expect(order.first, Art.alt);
    expect(t.takeException(), isNull);
  });

  testWidgets('typing in the add box shows suggestions and tapping one fills it in', (t) async {
    final ctl = TextEditingController();
    await t.pumpWidget(MaterialApp(
      // the same pop-up shape the app uses
      home: Scaffold(
        body: AlertDialog(
          scrollable: true,
          title: const Text('Add or import cards'),
          content: SizedBox(width: double.maxFinite, child: CardListField(app: AppState(db), controller: ctl)),
        ),
      ),
    ));
    await t.enterText(find.byType(TextField), '2 ahri, all');
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.byIcon(Icons.add_circle), findsWidgets);
    await t.tap(find.byIcon(Icons.add_circle).first);
    await t.pumpAndSettle();
    expect(ctl.text, '2 Ahri, Alluring (OGN-066)\n');
    expect(t.takeException(), isNull);
  });
}
