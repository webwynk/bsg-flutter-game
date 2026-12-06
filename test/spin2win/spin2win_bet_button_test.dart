// BET in the Spin2Win betting panel (2026-12-06: the top bar's PRINT, renamed and moved after
// CLEAR). Checks the frame on a large board (BET after CLEAR, same row, same width as DOUBLE and
// CLEAR, never dimmed, tappable only when ready) and on a phone (never shown, as PRINT was not);
// then, with the real provider on the fake clock and the real print controller, that BET follows
// the controller and a tap is its own press, and that the top bar keeps TICKETS without PRINT.
// No images are compared.
import 'package:best_smart_game/models/spin2win_board.dart';
import 'package:best_smart_game/print_ticket/print_settings_store.dart';
import 'package:best_smart_game/print_ticket/printer_readiness.dart';
import 'package:best_smart_game/print_ticket/spin2win_print_controller.dart';
import 'package:best_smart_game/print_ticket/spin2win_tickets.dart';
import 'package:best_smart_game/print_ticket/ticket_model.dart';
import 'package:best_smart_game/widgets/spin2win/spin2win_frame.dart';
import 'package:best_smart_game/widgets/spin2win/spin2win_frame_binding.dart';
import 'package:best_smart_game/widgets/spin2win/spin2win_print_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'provider_rig.dart';
import 'sim_server.dart';

const Size _large = Size(1920, 1080);
const Size _phone = Size(844, 390);

Finder _key(String k) => find.byKey(ValueKey(k));

void _screen(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _frame(WidgetTester tester, Size size, {Spin2WinPrintLook? look, VoidCallback? onBet}) async {
  _screen(tester, size);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Spin2WinViewport(
        child: Spin2WinFrame(data: Spin2WinFrameData.sample, animate: false, betLook: look, onBet: onBet),
      ),
    ),
  ));
}

/// The opacity BET is drawn at (its tap wrapper fades a button that cannot be used).
double _betOpacity(WidgetTester tester) => tester
    .widget<AnimatedOpacity>(find.ancestor(of: _key('spin2win-bet'), matching: find.byType(AnimatedOpacity)).first)
    .opacity;

/// Print on or off for this account; never sells a ticket (the tap test stops before that).
class _Api implements Spin2WinPrintApi {
  Spin2WinPrintState current = const Spin2WinPrintState(printOn: true, activeNow: true, activeNext: true);
  int printCalls = 0;

  @override
  Future<Spin2WinPrintState> state() async => current;

  @override
  Future<Spin2WinTicketSold> printTicket({
    required String roundId,
    required Map<int, int> bets,
    required String requestId,
  }) async {
    printCalls++;
    throw const Spin2WinPrintException(Spin2WinPrintRefusal.other);
  }

  @override
  Future<List<Spin2WinTicket>> tickets({String? roundId, DateTime? since}) async => const [];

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

Spin2WinPrintController _controller(BetRig rig, _Api api) => Spin2WinPrintController(
      game: rig.provider,
      api: api,
      renderer: () async => throw UnimplementedError('nothing is printed in this test'),
      status: PrinterStatusReader(run: (_) async => '{"found":true,"offline":false,"jobs":0,"oldest":0}'),
      settings: _NoPrinter(),
      player: 'raj',
      sessionStart: () => null,
    );

void main() {
  group('the frame', () {
    testWidgets('no BET look (a player who does not print): no BET', (tester) async {
      await _frame(tester, _large);
      expect(_key('spin2win-clear'), findsOneWidget);
      expect(_key('spin2win-bet'), findsNothing);
    });

    testWidgets('large board, ready: BET after CLEAR, same row and width, and a tap is the press', (tester) async {
      var taps = 0;
      await _frame(tester, _large, look: Spin2WinPrintLook.ready, onBet: () => taps++);
      expect(find.text('BET'), findsWidgets);
      final bet = tester.getRect(_key('spin2win-bet'));
      final clear = tester.getRect(_key('spin2win-clear'));
      final double = tester.getRect(_key('spin2win-double'));
      expect(bet.left, greaterThan(clear.right - 0.5));
      expect(bet.center.dy, closeTo(clear.center.dy, 0.5));
      expect(bet.width, closeTo(clear.width, 0.5));
      expect(bet.width, closeTo(double.width, 0.5));
      expect(_betOpacity(tester), 1.0);

      await tester.tap(_key('spin2win-bet'));
      await tester.pump();
      expect(taps, 1);
    });

    testWidgets('large board, idle and printing: shown at full strength, taps ignored', (tester) async {
      for (final look in [Spin2WinPrintLook.idle, Spin2WinPrintLook.printing]) {
        var taps = 0;
        await _frame(tester, _large, look: look, onBet: () => taps++);
        expect(_key('spin2win-bet'), findsOneWidget, reason: look.name);
        expect(_betOpacity(tester), 1.0, reason: look.name);
        await tester.tap(_key('spin2win-bet'));
        await tester.pump();
        expect(taps, 0, reason: look.name);
      }
    });

    testWidgets('phone board: never BET, as PRINT was never on the phone board', (tester) async {
      await _frame(tester, _phone, look: Spin2WinPrintLook.ready, onBet: () {});
      expect(_key('spin2win-clear'), findsOneWidget);
      expect(_key('spin2win-bet'), findsNothing);
    });
  });

  group('with the real print controller', () {
    Future<void> close(BetRig rig, Spin2WinPrintController c) async {
      c.dispose();
      rig.provider.leave();
      await rig.world.run(const Duration(seconds: 1));
    }

    testWidgets('BET follows the controller, and a tap with chips is its press', (tester) async {
      final rig = BetRig(tester);
      await rig.open();
      final api = _Api();
      final c = _controller(rig, api);
      await c.refresh();
      _screen(tester, _large);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Spin2WinViewport(
            child: Spin2WinFrameBinding(provider: rig.provider, muted: true, animateIdle: false, printController: c),
          ),
        ),
      ));
      expect(_key('spin2win-bet'), findsOneWidget);
      expect(c.look, Spin2WinPrintLook.idle);

      rig.provider.selectChip(Spin2WinChip.ten);
      rig.provider.tapNumber(SimulatedSpin2WinServer.winnerOf(cycle));
      await tester.pump();
      expect(c.look, Spin2WinPrintLook.ready);
      await tester.tap(_key('spin2win-bet'));
      await tester.pump();
      await tester.pump();
      // The press ran: with no printer chosen it stops there, before any server call.
      expect(c.takeMessage(), 'Choose a printer in Printer settings. No coins were taken.');
      expect(api.printCalls, 0);

      // Print turned off for the account: BET goes.
      api.current = const Spin2WinPrintState();
      await c.refresh();
      await tester.pump();
      expect(_key('spin2win-bet'), findsNothing);
      await tester.pumpWidget(const SizedBox());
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
          child: SizedBox(width: 205, height: 34, child: Spin2WinPrintBar(controller: c, onTickets: () {})),
        ),
      ));
      expect(find.text('TICKETS'), findsOneWidget);
      expect(find.text('PRINT'), findsNothing);
      expect(find.text('PRINTING'), findsNothing);
      expect(tester.getCenter(find.text('TICKETS')).dx, lessThan(102.5));
      await close(rig, c);
    });
  });
}
