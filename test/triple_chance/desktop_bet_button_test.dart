// BET in the Triple Chance desktop buttons (2026-12-06: the top bar's PRINT, renamed and moved
// beside CLEAR). Checks that BET shows only while the print controller says so, sits to the right
// of CLEAR in the bottom row, is grey with an empty board and green with chips, that a tap is the
// print controller's own press, and that the top bar keeps TICKETS (same place) without PRINT.
// No images are compared.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
// Reached through supabase_flutter, which the app depends on; the test only
// needs its in-memory stand-in so the Supabase client can start.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:best_smart_game/print_ticket/print_settings_store.dart';
import 'package:best_smart_game/print_ticket/printer_readiness.dart';
import 'package:best_smart_game/print_ticket/tc_print_controller.dart';
import 'package:best_smart_game/print_ticket/tc_tickets.dart';
import 'package:best_smart_game/print_ticket/ticket_model.dart';
import 'package:best_smart_game/providers/auth_provider.dart';
import 'package:best_smart_game/providers/game_provider.dart';
import 'package:best_smart_game/widgets/controls/right_panel.dart';
import 'package:best_smart_game/widgets/desktop/tc_print_bar.dart';

Future<void> _loadFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(Future.value(ByteData.view(File(f).readAsBytesSync().buffer)));
  }
  await loader.load();
}

/// The real game, with betting open (countdown 60).
class _OpenGame extends GameProvider {
  @override
  int get countdown => 60;
}

/// Print on or off for this account; never sells a ticket (the tap test stops before that).
class _Api implements TcPrintApi {
  _Api({required this.on});
  final bool on;
  int printCalls = 0;

  @override
  Future<TcPrintState> state() async => TcPrintState(printOn: on, activeNow: on);

  @override
  Future<TcTicketSold> printTicket({
    required String roundId,
    required Map<String, Map<String, int>> bets,
    required String requestId,
  }) async {
    printCalls++;
    throw const TcPrintException(TcPrintRefusal.other);
  }

  @override
  Future<List<TcTicket>> tickets({String? roundId, DateTime? since}) async => const [];

  @override
  Future<void> mark(String ticketId, String status, {bool reprint = false}) async {}
}

/// No printer chosen: a press stops at "Choose a printer" before any server call.
class _NoPrinter extends PrintSettingsStore {
  @override
  Future<String?> printer() async => null;

  @override
  Future<TicketPaper> paper() async => TicketPaper.mm80;
}

TcPrintController _controller(GameProvider game, AuthProvider auth, _Api api) => TcPrintController(
      game: game,
      auth: auth,
      api: api,
      renderer: () async => throw UnimplementedError('nothing is printed in this test'),
      status: PrinterStatusReader(run: (_) async => '{"found":true,"offline":false,"jobs":0,"oldest":0}'),
      settings: _NoPrinter(),
      player: 'raj',
      sessionStart: () => null,
    );

Widget _app(GameProvider game, AuthProvider auth, Widget body) => MultiProvider(
      providers: [
        ChangeNotifierProvider<GameProvider>.value(value: game),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(backgroundColor: Colors.black, body: Center(child: body)),
      ),
    );

Widget _buttons(TcPrintController? c) =>
    SizedBox(width: 380, height: 128, child: RightPanelParts.desktopButtons(printController: c));

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    // A throwaway local address and key: the providers expect the Supabase
    // client to exist; nothing here talks to a real server.
    await Supabase.initialize(
      url: 'http://localhost:54321',
      // ignore: deprecated_member_use
      anonKey: 'test-key-not-real',
    );
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Future<void> fonts(WidgetTester tester) => tester.runAsync(() => _loadFont('Oswald', [
        'assets/fonts/Oswald-Regular.ttf',
        'assets/fonts/Oswald-Medium.ttf',
        'assets/fonts/Oswald-SemiBold.ttf',
        'assets/fonts/Oswald-Bold.ttf',
      ]));

  testWidgets('no print controller (phone, web, any non-print screen): no BET', (tester) async {
    await fonts(tester);
    await tester.pumpWidget(_app(_OpenGame(), AuthProvider(), _buttons(null)));
    expect(find.text('CLEAR'), findsOneWidget);
    expect(find.text('BET'), findsNothing);
  });

  testWidgets('Print off for this account: no BET', (tester) async {
    await fonts(tester);
    final game = _OpenGame();
    final auth = AuthProvider();
    final c = _controller(game, auth, _Api(on: false));
    await c.refresh();
    await tester.pumpWidget(_app(game, auth, _buttons(c)));
    expect(c.showButtons, isFalse);
    expect(find.text('BET'), findsNothing);
  });

  testWidgets('Print on: BET right of CLEAR in the bottom row; grey and ignored with an empty board',
      (tester) async {
    await fonts(tester);
    final game = _OpenGame();
    final auth = AuthProvider();
    final api = _Api(on: true);
    final c = _controller(game, auth, api);
    await c.refresh();
    await tester.pumpWidget(_app(game, auth, _buttons(c)));
    expect(c.look, TcPrintLook.idle);
    expect(find.text('BET'), findsOneWidget);
    final bet = tester.getCenter(find.text('BET'));
    final clear = tester.getCenter(find.text('CLEAR'));
    expect(bet.dx, greaterThan(clear.dx));
    expect(bet.dy, closeTo(clear.dy, 0.5));
    expect(tester.getCenter(find.text('DOUBLE UP')).dy, lessThan(bet.dy));

    await tester.tap(find.text('BET'));
    await tester.pump();
    expect(c.takeMessage(), isNull);
    expect(api.printCalls, 0);
  });

  testWidgets('Print on with chips: BET is usable and a tap is the print press', (tester) async {
    await fonts(tester);
    final game = _OpenGame();
    game.board.single['3'] = 10;
    final auth = AuthProvider();
    final api = _Api(on: true);
    final c = _controller(game, auth, api);
    await c.refresh();
    await tester.pumpWidget(_app(game, auth, _buttons(c)));
    expect(c.look, TcPrintLook.ready);

    await tester.tap(find.text('BET'));
    await tester.pump();
    await tester.pump();
    // The press ran: with no printer chosen it stops there, before any server call.
    expect(c.takeMessage(), 'Choose a printer in Printer settings. No coins were taken.');
    expect(api.printCalls, 0);
    expect(find.text('BET'), findsOneWidget);
  });

  testWidgets('top bar: TICKETS stays in the left half, PRINT is gone', (tester) async {
    await fonts(tester);
    final game = _OpenGame();
    final auth = AuthProvider();
    final c = _controller(game, auth, _Api(on: true));
    await c.refresh();
    await tester.pumpWidget(_app(
      game,
      auth,
      SizedBox(width: 230, height: 40, child: TcPrintBar(controller: c, onTickets: () {})),
    ));
    expect(find.text('TICKETS'), findsOneWidget);
    expect(find.text('PRINT'), findsNothing);
    expect(find.text('PRINTING'), findsNothing);
    final box = tester.getRect(find.byType(TcPrintBar));
    expect(tester.getCenter(find.text('TICKETS')).dx, lessThan(box.center.dx));
  });
}
