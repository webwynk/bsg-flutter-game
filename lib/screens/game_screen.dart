import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../providers/game_provider.dart';
import '../providers/auth_provider.dart';
import '../services/api_contract.dart';
import '../services/sound_service.dart';
import '../services/round_sync_service.dart';
import '../theme/app_colors.dart';
import '../utils/app_exit.dart';
import '../widgets/common/game_bottom_banner.dart';
import '../widgets/dialogs/action_dialog.dart';
import '../widgets/dialogs/popup_scale.dart';
import '../widgets/wheel/wheel_widget.dart';
import '../widgets/panels/left_tab_strip.dart';
import '../widgets/controls/right_panel.dart';
import '../widgets/controls/exit_corner_button.dart';
import '../widgets/desktop/desktop_coin_fountain.dart';
import '../widgets/desktop/desktop_game_layout.dart';
import '../widgets/desktop/desktop_result_overlay.dart';
import '../widgets/tablet/tablet_coin_fountain.dart';
import '../widgets/tablet/tablet_game_layout.dart';
import '../widgets/tablet/tablet_result_overlay.dart';
import '../utils/device_type.dart';
import '../widgets/overlays/coin_fountain.dart';
import '../widgets/overlays/result_overlay.dart';
import '../models/play_limits_config.dart';
import '../print_ticket/print_settings_store.dart';
import '../print_ticket/printer_readiness.dart';
import '../print_ticket/tc_print_controller.dart';
import '../print_ticket/tc_print_service.dart';
import '../print_ticket/ticket_pdf.dart';
import '../print_ticket/ticket_renderer.dart';
import '../utils/desktop_window.dart';
import '../widgets/desktop/tc_print_bar.dart';
import '../widgets/desktop/tc_tickets_dialog.dart';

class GameScreen extends StatefulWidget {
  const GameScreen({super.key});
  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  bool _allowPop = false;
  // F-7: nullable, not late. This is assigned in a post-frame callback, so
  // popping the screen before the first frame completed made dispose() throw
  // LateInitializationError and crash the app.
  GameProvider? _gameProvider;
  // Issue #10 fix: cached the same way as _gameProvider, for the same reason
  // -- context.read<AuthProvider>() inside dispose() (see below) is wrapped
  // in a try/catch specifically because it can fail there, which was
  // silently skipping the mid-round-exit refund this field exists to fix.
  AuthProvider? _authProvider;
  // Tracks which BetError reason the connection-lost dialog was last shown
  // for, so it's shown once per distinct disconnection rather than once per
  // rebuild (RoundSyncService can notify repeatedly while still down).
  bool _connectionDialogShowing = false;
  // The wheel's key. The same wheel is used by the phone, tablet and desktop
  // layouts; keeping one key lets it keep its state (a spin in progress, the
  // landed result) when a resized window switches from one layout to another.
  final GlobalKey _wheelKey = GlobalKey();
  TcPrintController? _print;
  Future<TicketRenderer>? _renderer;
  final PrinterStatusReader _printerStatus = PrinterStatusReader();
  final PrintSettingsStore _printSettings = PrintSettingsStore();

  @override
  void initState() {
    super.initState();
    SoundService().setInGameScreen(true);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final game = context.read<GameProvider>();
      _gameProvider = game;
      final auth = context.read<AuthProvider>();
      _authProvider = auth;
      // M-5: the heartbeat timer itself is no longer suspended here (that used
      // to use a lock that could leak and freeze the balance forever).
      // Ordering is handled by ledger_version instead; the getter below stays
      // because chips on the board are deducted locally and have no
      // counterpart in the database until betting closes.
      auth.setUncommittedStakeGetter(() => _gameProvider?.uncommittedStake ?? 0);
      // Issue #48 amendment: the heartbeat still runs every 15s (including its
      // blocked-account check, never skipped), but won't *apply* a balance it
      // fetches while a spin is actively revealing -- stateless read each
      // tick, not a lock, so a skipped tick just tries again next time.
      auth.setIsSpinningGetter(() => _gameProvider?.isSpinning ?? false);
      game.setAutoSpinCallback(_handleSpin, noBetsCallback: _handleEarlyBetSubmission);
      // Attach RoundSyncService — syncs timer to server and listens for results
      RoundSyncService().attach(game, auth);
      _startPrint(game, auth);
    });
  }

  /// The Windows app only: a phone has no print controller, so nothing below
  /// changes for it.
  void _startPrint(GameProvider game, AuthProvider auth) {
    if (!isWindowsApp) return;
    final controller = TcPrintController(
      game: game,
      auth: auth,
      api: SupabaseTcPrintApi(),
      renderer: _ticketRenderer,
      status: _printerStatus,
      settings: _printSettings,
      player: auth.username,
      sessionStart: () => auth.sessionStartAt,
    );
    controller.addListener(_onPrintChange);
    controller.attach();
    setState(() => _print = controller);
  }

  Future<TicketRenderer> _ticketRenderer() =>
      _renderer ??= TicketFonts.load().then<TicketRenderer>(PdfTicketRenderer.new);

  void _onPrintChange() {
    final message = _print?.takeMessage();
    if (message == null || !mounted) return;
    showActionDialog(
      context,
      icon: Icons.print_rounded,
      title: 'BET',
      message: message,
      barrierDismissible: true,
      autoDismissAfter: const Duration(seconds: 5),
    );
  }

  void _showTickets() => TcTicketsDialog.show(
        context,
        controller: _print!,
        renderer: _ticketRenderer,
        settings: _printSettings,
        status: _printerStatus,
      );

  /// Chips still on the board when a print round closes were never a bet.
  void _returnUnprintedChips(GameProvider game, AuthProvider auth) {
    if (game.board.isEmpty) return;
    game.refundRejectedBets(auth);
    if (!mounted) return;
    showActionDialog(
      context,
      icon: Icons.print_disabled_rounded,
      title: 'NOT PRINTED',
      message: 'Betting closed before these chips were printed. Your chips were returned.',
      barrierDismissible: true,
      autoDismissAfter: const Duration(seconds: 5),
    );
  }

  Future<void> _handleEarlyBetSubmission() async {
    final game = context.read<GameProvider>();
    final auth = context.read<AuthProvider>();

    if (game.isSpinning || game.board.isEmpty) return;
    if (game.printMode) {
      _returnUnprintedChips(game, auth);
      return;
    }

    // Issue #110 (defence in depth): never auto-submit a board whose bet was
    // already submitted for a DIFFERENT round. submitBets()'s own idempotency
    // check only recognises "already submitted for THIS round", so chips left
    // over from a round that ended -- most plausibly one that failed to
    // resolve -- would sail through as a brand-new bet and be charged again.
    // The failed-delivery branch in _handleSpin() clears the board at the
    // source; this is the second lock at the one place money actually moves.
    // Discards without a refund: that stake was genuinely taken.
    if (game.isBoardFromOlderRound(RoundSyncService().currentRound?.roundId)) {
      game.discardUnresolvedBoard();
      return;
    }

    game.closeDrawer();
    game.markBetsSubmitted();

    final sync = RoundSyncService();

    final minViolation = game.validateMinimums();
    if (minViolation != null) {
      game.refundRejectedBets(auth);
      if (mounted) _showBetRejectedDialog(context, 'BELOW_MIN');
      return;
    }

    final singleBets = Map<String, int>.from(game.board.single);
    final doubleBets = Map<String, int>.from(game.board.double_);
    final tripleBets = Map<String, int>.from(game.board.triple);

    final accepted = await sync.submitBets(
      singleBets: singleBets,
      doubleBets: doubleBets,
      tripleBets: tripleBets,
      auth:       auth,
      game:       game,
    );

    if (!accepted) {
      // Refund unconditionally here, same as always -- if this turns out to
      // be a connectivity failure and routes to the severe dialog below, its
      // own OK-button abortSpin() will find the board already empty and
      // simply no-op the refund it would otherwise attempt (it only refunds
      // when !submittedBets, which markBetsSubmitted() already set true
      // before this call ran, so it can't be relied on alone here).
      game.refundRejectedBets(auth);
      if (mounted) {
        final reason = sync.lastSubmitError;
        // Issue #57: accountBlocked must route here too -- it's a real
        // account-status fact, not a connectivity problem, and this is the
        // dialog that already renders it correctly (see
        // _showConnectionLostDialog's own accountBlocked case below).
        // Falling through to _showBetRejectedDialog's generic fallback
        // showed "Bet Not Placed" instead of telling the player why.
        if (reason == BetError.offline ||
            reason == BetError.unauthenticated ||
            reason == BetError.accountBlocked) {
          _showConnectionLostDialogGuarded(context, reason!);
        } else {
          _showBetRejectedDialog(context, reason);
        }
      }
    }
  }

  Future<void> _handleSpin() async {
    final game = context.read<GameProvider>();
    final auth = context.read<AuthProvider>();

    if (game.isSpinning) return;

    game.closeDrawer();

    final sync = RoundSyncService();

    if (game.printMode) _returnUnprintedChips(game, auth);

    // 1. Submit bets to server if player placed any that haven't been submitted yet
    if (!game.board.isEmpty && game.betStatus != BetSubmissionStatus.submitted) {
      game.markBetsSubmitted();

      final minViolation = game.validateMinimums();
      if (minViolation != null) {
        game.refundRejectedBets(auth);
        if (mounted) _showBetRejectedDialog(context, 'BELOW_MIN');
        // Still fetches the round's result for the wheel animation (this
        // player is now a spectator for this round) -- but deliberately
        // doesn't react to a false return with a second dialog on top of
        // the BELOW_MIN one just shown above; nothing was staked here to
        // refund a second time.
        await sync.fetchAndDeliverResult(game, auth);
        return;
      }

      final singleBets = Map<String, int>.from(game.board.single);
      final doubleBets = Map<String, int>.from(game.board.double_);
      final tripleBets = Map<String, int>.from(game.board.triple);

      final accepted = await sync.submitBets(
        singleBets: singleBets,
        doubleBets: doubleBets,
        tripleBets: tripleBets,
        auth:       auth,
        game:       game,
      );

      if (!accepted) {
        // See _handleEarlyBetSubmission for why refund is unconditional here.
        game.refundRejectedBets(auth);
        if (mounted) {
          final reason = sync.lastSubmitError;
          // Issue #57: same fix as _handleEarlyBetSubmission -- see its
          // comment for why accountBlocked must route here too.
          if (reason == BetError.offline ||
              reason == BetError.unauthenticated ||
              reason == BetError.accountBlocked) {
            _showConnectionLostDialogGuarded(context, reason!);
          } else {
            _showBetRejectedDialog(context, reason);
          }
        }
      }
    }

    // 2. FETCH RESULT EXACTLY ONCE! (For both bettors and spectators)
    final delivered = await sync.fetchAndDeliverResult(game, auth);
    // Issue #14: the round genuinely never resolved server-side within the
    // retry budget. Deliberately does NOT call refundRejectedBets here --
    // that only changes the on-screen number, not the server's real
    // balance, and place_bet already deducted the stake for real the moment
    // this bet was accepted. Claiming a refund that hasn't actually happened
    // would be reversed a few seconds later by the next honest balance
    // sync, with no explanation. Just tell the player the truth instead:
    // the round is unresolved, their real balance will catch up
    // automatically via the normal sync path once it's ready.
    //
    // Issue #110: but the BOARD must still be cleared. onGlobalResult() never
    // ran, so its end-of-round cleanup never did either -- and a board left
    // holding an already-submitted bet gets auto-submitted into the NEXT
    // round at countdown 05, charging the player a second time. Still no
    // refund (same reasoning as above); and REBET is untouched, see
    // discardUnresolvedBoard()'s doc.
    if (!delivered && mounted) {
      game.discardUnresolvedBoard();
      _showServerErrorDialog(context);
    }
  }


  @override
  void dispose() {
    _print?.removeListener(_onPrintChange);
    _print?.dispose();
    SoundService().setInGameScreen(false);
    SoundService().stopAll();
    RoundSyncService().detach();
    // Issue #10 fix: use the cached reference (set in initState's post-frame
    // callback, same pattern as _gameProvider below) instead of
    // context.read<AuthProvider>() here -- that call was wrapped in a
    // try/catch specifically because it can fail at this exact point in the
    // widget lifecycle, which was silently skipping the refund below.
    final auth = _authProvider;
    if (auth != null) {
      auth.setUncommittedStakeGetter(null);
      auth.setIsSpinningGetter(null);
    }
    final game = _gameProvider;
    if (game != null) {
      game.abortSpin(auth);
      game.stopCountdown();
      game.setAutoSpinCallback(null);
      game.clearRebetSnapshot();
    }
    super.dispose();
  }


  Future<bool?> _showExitConfirmation(BuildContext context) {
    bool isClosed = false;
    // Drawn bigger on tablet and desktop-sized screens (1.0 on a phone).
    final scale = popupScaleFor(MediaQuery.of(context).size);
    SoundService().playNotification();
    return showGeneralDialog<bool>(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'ExitConfirmation',
      barrierColor: Colors.black.withValues(alpha: 0.75),
      transitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (ctx, anim1, anim2) {
        Future.delayed(const Duration(seconds: 5), () {
          if (ctx.mounted && !isClosed && Navigator.of(ctx).canPop()) {
            isClosed = true;
            Navigator.of(ctx).pop(false);
          }
        });

        return Transform.scale(
          scale: scale,
          child: Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
              child: Container(
                width: 320,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF220500), Color(0xFF0C0200)],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: AppColors.goldPrimary.withValues(alpha: 0.45),
                    width: 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.goldPrimary.withValues(alpha: 0.12),
                      blurRadius: 20,
                      spreadRadius: 1,
                    ),
                    const BoxShadow(
                      color: Colors.black87,
                      blurRadius: 25,
                      offset: Offset(0, 10),
                    ),
                  ],
                ),
                child: Material(
                  color: Colors.transparent,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Warning icon
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: const BoxDecoration(
                          color: Color(0xFF3E0800),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.warning_amber_rounded,
                          color: AppColors.goldBright,
                          size: 32,
                        ),
                      ),
                      const SizedBox(height: 12),
                      
                      // Title
                      const Text(
                        'EXIT GAME',
                        style: TextStyle(
                          fontFamily: 'DMSans',
                          fontWeight: FontWeight.w900,
                          fontSize: 18,
                          color: AppColors.goldBright,
                          letterSpacing: 1.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      
                      // Message
                      const Text(
                        'Do you want to exit?',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'DMSans',
                          fontWeight: FontWeight.w400,
                          fontSize: 14,
                          color: Colors.white70,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 20),
                      
                      // Actions (YES / NO buttons side-by-side)
                      Row(
                        children: [
                          // NO button (Stay) - Green 3D Button
                          Expanded(
                            child: GestureDetector(
                              onTap: () {
                                if (!isClosed) {
                                  isClosed = true;
                                  Navigator.of(ctx).pop(false);
                                }
                              },
                              child: Container(
                                height: 38,
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [Color(0xFF55FF55), Color(0xFF00AA00), Color(0xFF005500)],
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: const Color(0xFF99FF99), width: 1.2),
                                  boxShadow: const [
                                    BoxShadow(color: Colors.black38, blurRadius: 3, offset: Offset(0, 2)),
                                  ],
                                ),
                                child: const Center(
                                  child: Text(
                                    'NO',
                                    style: TextStyle(
                                      fontFamily: 'DMSans',
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                      color: Colors.white,
                                      letterSpacing: 1.0,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          
                          // YES button (Exit) - Red 3D Button
                          Expanded(
                            child: GestureDetector(
                              onTap: () {
                                if (!isClosed) {
                                  isClosed = true;
                                  Navigator.of(ctx).pop(true);
                                }
                              },
                              child: Container(
                                height: 38,
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [Color(0xFFFF5555), Color(0xFFCC0000), Color(0xFF660000)],
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: const Color(0xFFFFAAAA), width: 1.2),
                                  boxShadow: const [
                                    BoxShadow(color: Colors.black38, blurRadius: 3, offset: Offset(0, 2)),
                                  ],
                                ),
                                child: const Center(
                                  child: Text(
                                    'YES',
                                    style: TextStyle(
                                      fontFamily: 'DMSans',
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                      color: Colors.white,
                                      letterSpacing: 1.0,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          ),
        );
      },
      transitionBuilder: (ctx, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutBack);
        return ScaleTransition(
          scale: Tween<double>(begin: 0.85, end: 1.0).animate(curved),
          child: FadeTransition(opacity: anim, child: child),
        );
      },
    );
  }

  /// M-3 FIX: explains why a bet the player already "paid" for was not accepted.
  /// [reason] is a sentinel from RoundApiService._mapSubmitError.
  /// BELOW_MIN and EXCEEDS_MAX deliberately have no case here anymore --
  /// both fall to the generic fallback below. Every direct chip-placement
  /// path (confirmed: all 4 of them) already hard-blocks a chip before it
  /// can go under the board minimum or over its maximum, and the in-game
  /// "PLAY LIMIT REACHED" snackbar already covers the max side live as it
  /// happens. The one remaining gap -- REBET restoring a stale snapshot
  /// against limits that changed since the previous round -- was confirmed
  /// and explicitly accepted: coins are still correctly refunded either way,
  /// only the specific wording differs. Issue #46 later disabled the REBET
  /// button itself when unaffordable, which narrows but doesn't fully close
  /// this specific gap.
  ///
  /// OFFLINE and UNAUTHENTICATED deliberately have no case here either --
  /// both are now intercepted at the call site (see
  /// `_handleEarlyBetSubmission`/`_handleSpin`) after all retries are
  /// exhausted, and routed to the merged, severe `_showConnectionLostDialog`
  /// instead: those two reasons mean a real connectivity/session problem,
  /// which deserves the "you'll be logged out" treatment, not this dialog's
  /// "stay in the game" one.
  void _showBetRejectedDialog(BuildContext context, String? reason) {
    final (title, message) = switch (reason) {
      'INSUFFICIENT_COINS' => (
        'INSUFFICIENT COINS',
        'You did not have enough coins for this bet when the round closed. Your coins have been returned.'
      ),
      'ROUND_CLOSED' => (
        'ROUND CLOSED',
        'Betting for that round closed before your bet arrived. Your coins have been returned — please try the next round.'
      ),
      // Issue #23: NOT_A_PLAYER means the server rejected this bet before
      // touching the balance at all (place_bet's role check runs before any
      // apply_coin_movement call -- verified directly against the live SQL),
      // so there is nothing to "return" here, unlike the other cases above.
      // A genuine account/permissions problem, not a transient one -- worth
      // telling the player to contact support rather than "try next round".
      // This account plays with printed tickets: the server refused the bet
      // before touching the balance, and retrying can not change the answer.
      'PRINT_REQUIRED' => (
        'USE THE DESKTOP APP',
        'Your account plays with printed tickets. Please open BSG on your Windows computer.'
      ),
      'NOT_A_PLAYER' => (
        'ACCOUNT NOT ELIGIBLE',
        'This account cannot place bets. Please contact your agent or support.'
      ),
      // Issue #23: the honest catch-all for a genuinely unrecognized server
      // error, after retries already failed -- kept deliberately separate
      // from the default message below so a future bespoke case can be added
      // here without disturbing UNKNOWN's own wording.
      'UNKNOWN' => (
        'BET NOT PLACED',
        'Something went wrong on our end and your bet could not be placed. Your coins have been returned — please try the next round.'
      ),
      _ => (
        'BET NOT PLACED',
        'Your bet could not be sent to the server. Your coins have been returned — please try the next round.'
      ),
    };

    showActionDialog(
      context,
      icon: Icons.report_gmailerrorred_rounded,
      title: title,
      message: message,
      barrierDismissible: true,
      autoDismissAfter: const Duration(seconds: 5),
      scale: popupScaleFor(MediaQuery.of(context).size),
    );
  }

  /// Issue #14: shown when a round genuinely fails to resolve server-side
  /// (the draw itself never completed, not a connectivity/session problem --
  /// those still go to the severe _showConnectionLostDialog). One honest,
  /// reusable message for "the server had a problem, not you, not your
  /// wifi" -- rather than a bespoke message per failure mode. Same
  /// stay-in-the-game treatment as _showBetRejectedDialog: this doesn't end
  /// the session, the player just continues to the next round.
  ///
  /// Deliberately does NOT claim coins were refunded: place_bet deducts the
  /// stake from the server-side balance the moment a bet is accepted, well
  /// before the round is ever drawn. If this round never resolved, that
  /// deduction is still real and hasn't been reversed by anything -- saying
  /// otherwise here would be an outright false statement that the very next
  /// heartbeat/round-poll balance sync would silently contradict a few
  /// seconds later. The truthful state is "unresolved, will update once
  /// it's ready" -- the server's own authoritative balance is always what
  /// actually displays, via the normal sync path, whatever that turns out
  /// to be.
  void _showServerErrorDialog(BuildContext context) {
    showActionDialog(
      context,
      icon: Icons.sync_problem_rounded,
      title: 'SERVER ERROR',
      message: 'This round is taking longer than expected to resolve. Your balance will update automatically once it\'s ready.',
      barrierDismissible: true,
      autoDismissAfter: const Duration(seconds: 5),
      scale: popupScaleFor(MediaQuery.of(context).size),
    );
  }

  /// Shared entry point for [_showConnectionLostDialog], reused by both the
  /// background poll (via the ListenableBuilder below) and a failed bet
  /// submission (see `_handleEarlyBetSubmission`/`_handleSpin`) -- the two
  /// can plausibly fire around the same moment during a real outage (the
  /// background poll keeps failing every 2s while a submission is retrying),
  /// so both routes go through this one guard rather than each tracking
  /// "showing" independently, which would let them stack a duplicate dialog.
  void _showConnectionLostDialogGuarded(BuildContext context, String reason) {
    if (_connectionDialogShowing) return;
    _connectionDialogShowing = true;
    _showConnectionLostDialog(context, reason);
  }

  /// Shown whenever RoundSyncService can't reach the server for any reason.
  /// Replaces the old top-of-screen banner. Every connectivity/server reason
  /// (offline, session expired, unrecognized server error) now shares one
  /// merged message -- the player doesn't need to diagnose *why*, only that
  /// they'll be logged out for their safety and can sign back in. The one
  /// deliberate exception is accountBlocked: that's a real account-status
  /// fact ("your agent blocked you"), not a connectivity problem, so folding
  /// it into the generic message would mislead the player into thinking
  /// it's a network issue rather than something to contact their agent
  /// about -- same reasoning as why ROUND_CLOSED stays out of the merged
  /// Bet Rejected message. Every reason still ends the same way -- a full,
  /// clean logout. Not dismissible by tapping outside, by the system back
  /// button/gesture (see the PopScope in showActionDialog), or by an
  /// auto-timeout -- this needs a conscious tap on OK.
  void _showConnectionLostDialog(BuildContext context, String reason) {
    final (icon, title, message) = switch (reason) {
      BetError.accountBlocked => (
        Icons.error_outline_rounded,
        'ACCOUNT BLOCKED',
        'Your account has been blocked. Please contact your agent. You will be logged out.'
      ),
      _ => (
        Icons.wifi_off_rounded,
        'CONNECTION LOST',
        'Could not stay connected to the server. For your safety you will be logged out — please sign back in once reconnected.'
      ),
    };

    showActionDialog(
      context,
      icon: icon,
      title: title,
      message: message,
      barrierDismissible: false,
      scale: popupScaleFor(MediaQuery.of(context).size),
      onPressed: () async {
        // Order matters: refund/clear the board FIRST, while auth still has
        // a real, non-null user -- logging out first would silently defeat
        // any refund, since AuthProvider.updateBalance() no-ops once the
        // user is null. Handles all three of the user's described cases at
        // once: unsubmitted bet -> refunded and cleared; already-submitted
        // bet -> left alone to settle normally, board still cleared; no bet
        // at all -> nothing to do, straight through to logout.
        final game = context.read<GameProvider>();
        final auth = context.read<AuthProvider>();
        game.abortSpin(auth);
        // Awaited so the session is genuinely torn down (local storage
        // cleared, server notified) before the app closes -- closing first
        // would risk killing the process mid-cleanup.
        await auth.logout();
        closeApp();
      },
    );
  }

  void _showInsufficientCoinsDialog(BuildContext context) {
    bool isClosed = false;
    // Drawn bigger on tablet and desktop-sized screens (1.0 on a phone).
    final scale = popupScaleFor(MediaQuery.of(context).size);
    SoundService().playNotification();
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'InsufficientCoins',
      barrierColor: Colors.black.withValues(alpha: 0.75),
      transitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (ctx, anim1, anim2) {
        Future.delayed(const Duration(seconds: 5), () {
          if (ctx.mounted && !isClosed && Navigator.of(ctx).canPop()) {
            isClosed = true;
            Navigator.of(ctx).pop();
          }
        });

        return Transform.scale(
          scale: scale,
          child: Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
              child: Container(
                width: 320,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF220500), Color(0xFF0C0200)],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: AppColors.goldPrimary.withValues(alpha: 0.45),
                    width: 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.goldPrimary.withValues(alpha: 0.12),
                      blurRadius: 20,
                      spreadRadius: 1,
                    ),
                    const BoxShadow(
                      color: Colors.black87,
                      blurRadius: 25,
                      offset: Offset(0, 10),
                    ),
                  ],
                ),
                child: Material(
                  color: Colors.transparent,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Glowing Warning Icon
                      Image.asset(
                        'assets/images/bsg_coin.webp',
                        width: 64,
                        height: 64,
                      ),
                      const SizedBox(height: 14),

                      // Title (DMSans)
                      const Text(
                        'INSUFFICIENT COINS',
                        style: TextStyle(
                          fontFamily: 'DMSans',
                          fontWeight: FontWeight.w900,
                          fontSize: 18,
                          color: Color(0xFFFFD54F), // Gold yellow
                          letterSpacing: 1.2,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 10),

                      // Subtitle
                      const Text(
                        'You do not have enough coins to place this bet. Please top up your balance or choose a lower chip amount.',
                        style: TextStyle(
                          fontFamily: 'DMSans',
                          fontSize: 12,
                          color: Colors.white70,
                          height: 1.4,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 20),

                      // OK Button (not full width, premium green gradient)
                      GestureDetector(
                        onTap: () {
                          if (!isClosed) {
                            isClosed = true;
                            SoundService().playButtonClick();
                            Navigator.of(ctx).pop();
                          }
                        },
                        child: Container(
                          height: 38,
                          width: 140, // Reduced width (not full width)
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF55FF55), Color(0xFF00AA00), Color(0xFF005500)], // Green 3D gradient
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                            ),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFF99FF99), width: 1.2),
                            boxShadow: const [
                              BoxShadow(color: Colors.black38, blurRadius: 3, offset: Offset(0, 2)),
                            ],
                          ),
                          child: const Center(
                            child: Text(
                              'OK',
                              style: TextStyle(
                                fontFamily: 'DMSans',
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                                color: Colors.white, // White text color
                                letterSpacing: 1.0,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          ),
        );
      },
      transitionBuilder: (ctx, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutBack);
        return ScaleTransition(
          scale: Tween<double>(begin: 0.85, end: 1.0).animate(curved),
          child: FadeTransition(opacity: anim, child: child),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final game = Provider.of<GameProvider>(context);
    if (game.error == 'INSUFFICIENT_COINS') {
      game.clearError();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _showInsufficientCoinsDialog(context);
      });
    }

    if (game.lastRejection.reason == BetRejectReason.cellMaxExceeded) {
      final boardName = game.lastRejection.board?.name.replaceAll('_', '').toUpperCase() ?? '';
      final cap = game.lastRejection.cap;
      game.clearRejection();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ScaffoldMessenger.of(context).clearSnackBars();
        // The shared bottom banner: edge to edge (no blank strip beside a camera cut-out) and
        // sized for the device (Hasan, 2026-10-25). Same colours, words and 3 seconds as before.
        ScaffoldMessenger.of(context).showSnackBar(
          gameBottomBanner(
            icon: Icons.warning_amber_rounded,
            text: '$boardName PLAY LIMIT REACHED',
            detail: 'Max $cap / number',
            iconColor: AppColors.goldBright,
            textColor: AppColors.goldBright,
            gradient: const [AppColors.deepRed, AppColors.bgBase],
            edge: AppColors.goldPrimary,
            glow: AppColors.casinoRed.withValues(alpha: 0.4),
            duration: const Duration(seconds: 3),
          ),
        );
      });
    }

    // Bug #7 fix: show a non-blocking warning if balance sync failed after spin.
    if (game.balanceSyncFailed) {
      game.clearBalanceSyncFailed();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).clearSnackBars();
        // The shared bottom banner (see the PLAY LIMIT REACHED bar above). Same colours, words
        // and 6 seconds as before.
        ScaffoldMessenger.of(context).showSnackBar(
          gameBottomBanner(
            icon: Icons.sync_problem_rounded,
            text: 'Balance sync failed — your balance will update on the next round.',
            iconColor: const Color(0xFFFFA500),
            textColor: const Color(0xFFFFA500),
            gradient: const [Color(0xFF4A3000), Color(0xFF1A1000)],
            edge: const Color(0xFFFFA500),
            glow: Colors.orange.withValues(alpha: 0.3),
            textWeight: FontWeight.w700,
            letterSpacing: 0.4,
            duration: const Duration(seconds: 6),
          ),
        );
      });
    }

    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final exit = await _showExitConfirmation(context);
        if (exit == true && context.mounted) {
          setState(() => _allowPop = true);
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          // Tap outside drawer to close it
          onTap: () {
            final game = context.read<GameProvider>();
            if (game.isDrawerOpen) game.closeDrawer();
          },
          behavior: HitTestBehavior.translucent,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // ── Background ──────────────────────────────────────────
              Image.asset('assets/images/bg_lobby.webp', fit: BoxFit.cover),
  
              // ── Dark gradient overlay (top + bottom) ────────────────
              Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0x66000000), Colors.transparent, Color(0x66000000)],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
              ),
  
              // ── Main game layout ────────────────────────────────────
              // Tablet-sized screens get the tablet arrangement of the same
              // parts; every other screen gets the phone layout below,
              // unchanged. All game logic stays in this State.
              if (isDesktopScreen(MediaQuery.of(context).size))
                DesktopGameLayout(
                  onSpin: _handleSpin,
                  wheelKey: _wheelKey,
                  printSlot: _print == null ? null : TcPrintBar(controller: _print!, onTickets: _showTickets),
                  printController: _print,
                )
              else if (isTabletScreen(MediaQuery.of(context).size))
                TabletGameLayout(onSpin: _handleSpin, wheelKey: _wheelKey)
              else
              Stack(
                fit: StackFit.expand,
                children: [
                  // Center — wheel (stationary, filling space between tabs and right panel, drawn UNDER panels)
                  Positioned(
                    left: 158.0, // Fixed width of the closed tabs
                    top: 0,
                    bottom: 0,
                    right: MediaQuery.of(context).size.width * 0.28,
                    child: Consumer<GameProvider>(
                      builder: (context, game, child) {
                        return ClipRect(
                          child: GestureDetector(
                            onTap: () {
                              if (game.isDrawerOpen) game.closeDrawer();
                            },
                            child: WheelWidget(key: _wheelKey),
                          ),
                        );
                      },
                    ),
                  ),

                  // Exit (X) button in the wheel area's top-right corner (it
                  // used to be in the right panel's header; same exit call).
                  // Drawn UNDER the left accordion panel on purpose: a wide
                  // open Double/Triple grid covers it, so it can never sit on
                  // top of a betting control. The back button/gesture still
                  // opens the same exit confirmation then.
                  Positioned(
                    top: 5,
                    right: MediaQuery.of(context).size.width * 0.28 + 5,
                    child: const ExitCornerButton(),
                  ),

                  // Left accordion panel (expands ON TOP of the wheel)
                  const Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    child: LeftAccordionPanel(),
                  ),

                  // Right control panel (Fixed 28% width)
                  Positioned(
                    right: 0,
                    top: 0,
                    bottom: 0,
                    width: MediaQuery.of(context).size.width * 0.28,
                    child: RightControlPanel(onSpin: _handleSpin),
                  ),
                ],
              ),

              // ── Big-win coin fountain (Issue #106) ───────────────────
              // Sits above the wheel and both control panels but BELOW the
              // result overlay, so if the two ever did overlap the popup
              // covers the coins rather than the other way round.
              //
              // Mounted only while showCoinFx is true (wheel-stop +0.300s to
              // +1.800s, wins of 900+ only), and autoPlays on mount — the
              // provider has no widget key to call play() through, and the
              // widget only exists while it should be running. Unmounting is
              // the teardown: dispose() stops the ticker, so leaving the
              // screen mid-animation needs no extra handling.
              //
              // originFraction is computed rather than the widget's default
              // (0.5, 0.5): this is a landscape layout with a fixed 158px
              // left panel and a 28%-width right panel, so the wheel's centre
              // sits left of the screen's by up to ~100px on wide devices.
              // dx = (158 + 0.72W) / 2 / W, simplified to 79/W + 0.36.
              Consumer<GameProvider>(
                builder: (_, game, __) {
                  if (!game.showCoinFx) return const SizedBox.shrink();
                  // Desktop-sized windows burst from the desktop wheel's centre;
                  // tablet-sized screens use their own centring and size.
                  if (isDesktopScreen(MediaQuery.of(context).size)) {
                    return const DesktopCoinFountain();
                  }
                  if (isTabletScreen(MediaQuery.of(context).size)) {
                    return const TabletCoinFountain();
                  }
                  final w = MediaQuery.of(context).size.width;
                  return CoinFountain(
                    autoPlay: true,
                    coinsPerSecond: 60,
                    originFraction: Offset(79 / w + 0.36, 0.5),
                  );
                },
              ),

              // ── Result overlay ───────────────────────────────────────
              Consumer<GameProvider>(
                builder: (_, game, __) =>
                  (game.lastResult != null && game.lastResult!.won)
                    ? (isDesktopScreen(MediaQuery.of(context).size)
                        ? const DesktopResultOverlay()
                        : isTabletScreen(MediaQuery.of(context).size)
                            ? const TabletResultOverlay()
                            : const ResultOverlay())
                    : const SizedBox.shrink(),
              ),

              // ── No Connection / Session dialog ───────────────────────
              // Replaces the old thin top banner (which offered "RETRY" for
              // a dropped connection, only forcing logout for session/
              // account issues). Every disconnection reason except a genuine
              // account block now shows the same one merged "CONNECTION
              // LOST" popup and always ends in a full, clean logout -- no
              // ambiguous "maybe still connected" state to leave a
              // real-money session sitting in.
              ListenableBuilder(
                listenable: RoundSyncService(),
                builder: (context, _) {
                  final sync = RoundSyncService();
                  final reason = sync.connectionError;
                  if (sync.isConnected || reason == null) {
                    _connectionDialogShowing = false;
                    return const SizedBox.shrink();
                  }
                  // Show at most once per outage, regardless of how many
                  // times the reason changes while still disconnected (e.g.
                  // offline -> unauthenticated) or how many times
                  // RoundSyncService notifies (each failed poll) -- a
                  // reason-keyed guard would let those cases stack a second
                  // dialog on top of the first. Also skip entirely if the
                  // away-too-long flow is already closing the app -- showing
                  // a second, redundant popup right as the app is on its way
                  // out would be pointless and confusing.
                  if (!isClosingApp.value) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _showConnectionLostDialogGuarded(context, reason);
                    });
                  }
                  return const SizedBox.shrink();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

