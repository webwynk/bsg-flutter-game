// BET in the Lucky 16 Card desktop action bar (2026-12-06: the top bar's PRINT, renamed and moved to
// the end of the DOUBLE / CLEAR row). The real provider on the fake clock and the real print
// controller, with a stand-in for the server's print state. Checks that BET shows only while the
// print controller says so, takes the row's last slot with all buttons sharing the width equally,
// is grey with an empty board and green with chips, that a tap is the print controller's own press,
// and that the top bar keeps TICKETS without PRINT. No images are compared.
//
// Copied from test/lucky_card/lucky_card_bet_button_test.dart (Lucky Card); only the names changed.
import 'package:best_smart_game/models/lucky16_board.dart';
import 'package:best_smart_game/models/lucky16_models.dart';
import 'package:best_smart_game/print_ticket/lucky16_print_controller.dart';
import 'package:best_smart_game/print_ticket/lucky16_tickets.dart';
import 'package:best_smart_game/print_ticket/print_settings_store.dart';
import 'package:best_smart_game/print_ticket/printer_readiness.dart';
import 'package:best_smart_game/print_ticket/ticket_model.dart';
import 'package:best_smart_game/providers/lucky16_provider.dart';
import 'package:best_smart_game/widgets/lucky16/lucky16_controls_binding.dart';
import 'package:best_smart_game/widgets/lucky16/lucky16_layout.dart';
import 'package:best_smart_game/widgets/lucky16/lucky16_print_bar.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'provider_rig.dart';
import 'sim_server.dart';

const Size _screen = Size(1920, 1080);

/// Print on or off for this account; never sells a ticket (the tap tests stop before that).
class _Api implements Lucky16PrintApi {
  Lucky16PrintState current = const Lucky16PrintState(printOn: true, activeNow: true, activeNext: true);
  int printCalls = 0;

  @override
  Future<Lucky16PrintState> state() async => current;

  @override
  Future<Lucky16TicketSold> printTicket({
    required String roundId,
    required Map<Lucky16Card, int> bets,
    required String requestId,
  }) async {
    printCalls++;
    throw const Lucky16PrintException(Lucky16PrintRefusal.other);
  }

  @override
  Future<List<Lucky16Ticket>> tickets({String? roundId, DateTime? since}) async => const [];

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

Lucky16PrintController _controller(BetRig rig, _Api api) => Lucky16PrintController(
      game: rig.provider,
      api: api,
      renderer: () async => throw UnimplementedError('nothing is printed in this test'),
      status: PrinterStatusReader(run: (_) async => '{"found":true,"offline":false,"jobs":0,"oldest":0}'),
      settings: _NoPrinter(),
      player: 'raj',
      sessionStart: () => null,
    );

/// The desktop action bar's buttons alone, in the bar's own box.
Widget _row(Lucky16Provider p, Lucky16Layout layout, Lucky16PrintController? c) => MediaQuery(
      data: MediaQueryData(size: _screen),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: layout.actionBar.size,
            child: Lucky16ActionButtonsBinding(provider: p, layout: layout, zone: layout.actionBar, printController: c),
          ),
        ),
      ),
    );

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  final layout = Lucky16Layout.of(_screen, desktopPlatform: true);

  setUp(() {
    final view = TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = _screen;
    view.devicePixelRatio = 1.0;
  });

  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher.views.first
      ..resetPhysicalSize()
      ..resetDevicePixelRatio();
  });

  Future<void> close(BetRig rig, Lucky16PrintController? c) async {
    c?.dispose();
    rig.provider.leave();
    await rig.world.run(const Duration(seconds: 1));
  }

  testWidgets('no print controller (phone, tablet, a player who does not print): no BET', (tester) async {
    expect(layout.isDesktop, isTrue);
    final rig = BetRig(tester);
    await rig.open();
    await tester.pumpWidget(_row(rig.provider, layout, null));
    expect(_key('button-doubleBet'), findsOneWidget);
    expect(_key('button-clear'), findsOneWidget);
    expect(_key('button-bet'), findsNothing);
    expect(find.text('BET'), findsNothing);
    await close(rig, null);
  });

  testWidgets('Print on: BET is the last slot, every button the same width; grey and ignored when empty',
      (tester) async {
    final rig = BetRig(tester);
    await rig.open();
    final api = _Api();
    final c = _controller(rig, api);
    await c.refresh();
    await tester.pumpWidget(_row(rig.provider, layout, c));
    expect(c.showButtons, isTrue);
    expect(c.look, Lucky16PrintLook.idle);
    expect(find.text('BET'), findsOneWidget);

    final bet = tester.getRect(_key('button-bet'));
    final others = [
      tester.getRect(_key('button-doubleBet')),
      tester.getRect(_key('button-clear')),
      // REMOVE shows outside the Windows app (as in this test); on Windows it is hidden.
      if (_key('button-remove').evaluate().isNotEmpty) tester.getRect(_key('button-remove')),
    ];
    for (final r in others) {
      expect(bet.left, greaterThan(r.right - 0.5));
      expect(bet.center.dy, closeTo(r.center.dy, 0.5));
      expect(bet.width, closeTo(r.width, 0.5));
    }

    await tester.tap(_key('button-bet'));
    await tester.pump();
    expect(c.takeMessage(), isNull);
    expect(api.printCalls, 0);
    await close(rig, c);
  });

  testWidgets('Print on with chips: BET is usable and a tap is the print press', (tester) async {
    final rig = BetRig(tester);
    await rig.open();
    final api = _Api();
    final c = _controller(rig, api);
    await c.refresh();
    rig.provider.selectChip(Lucky16Chip.ten);
    rig.provider.tapCard(SimulatedLucky16Server.winnerOf(cycle));
    await tester.pumpWidget(_row(rig.provider, layout, c));
    expect(c.look, Lucky16PrintLook.ready);

    await tester.tap(_key('button-bet'));
    await tester.pump();
    await tester.pump();
    // The press ran: with no printer chosen it stops there, before any server call.
    expect(c.takeMessage(), 'Choose a printer in Printer settings. No coins were taken.');
    expect(api.printCalls, 0);
    await close(rig, c);
  });

  testWidgets('Print turned off: BET goes and DOUBLE and CLEAR widen again', (tester) async {
    final rig = BetRig(tester);
    await rig.open();
    final api = _Api();
    final c = _controller(rig, api);
    await c.refresh();
    await tester.pumpWidget(_row(rig.provider, layout, c));
    final narrow = tester.getSize(_key('button-clear')).width;
    expect(_key('button-bet'), findsOneWidget);

    api.current = const Lucky16PrintState();
    await c.refresh();
    await tester.pump();
    expect(_key('button-bet'), findsNothing);
    expect(tester.getSize(_key('button-clear')).width, greaterThan(narrow));
    await close(rig, c);
  });

  testWidgets('top bar: TICKETS stays in the left half, PRINT is gone', (tester) async {
    final rig = BetRig(tester);
    await rig.open();
    final c = _controller(rig, _Api());
    await c.refresh();
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child:
            SizedBox(width: 300, height: 40, child: Lucky16PrintBar(controller: c, layout: layout, onTickets: () {})),
      ),
    ));
    expect(find.text('TICKETS'), findsOneWidget);
    expect(find.text('PRINT'), findsNothing);
    expect(find.text('PRINTING'), findsNothing);
    expect(tester.getCenter(find.text('TICKETS')).dx, lessThan(150));
    await close(rig, c);
  });
}
