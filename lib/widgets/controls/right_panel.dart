import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../models/bet_model.dart';
import '../../providers/game_provider.dart';
import '../../providers/auth_provider.dart';
import '../../print_ticket/tc_print_controller.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text_styles.dart';
import '../../theme/app_decorations.dart';
import '../../services/sound_service.dart';
import '../../utils/desktop_window.dart';
import '../overlays/info_dialog.dart';

class RightControlPanel extends StatelessWidget {
  final VoidCallback onSpin;
  const RightControlPanel({super.key, required this.onSpin});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: AppDecorations.rightPanel,
      child: Column(
        children: [
          _PanelHeader(),
          _StatsPanel(),
          _HistoryGrid(),
          _ControlArea(onSpin: onSpin),
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}

/// Pieces of the control panel that the tablet layout (`TabletRightPanel`)
/// arranges in its own positions. They are the very same widgets the phone
/// panel uses; only their visibility changed, so the phone panel and the
/// tablet panel show the same numbers and behave the same way.
class RightPanelParts {
  RightPanelParts._();

  /// Play, win and balance.
  static Widget stats() => _StatsPanel();

  /// The last ten results, three rows (red, green, black). The tablet passes
  /// a taller [cellHeight] and bigger [fontSize] than the phone's 12 and 8.5.
  static Widget history({double cellHeight = 12, double fontSize = 8.5}) =>
      _HistoryGrid(cellHeight: cellHeight, fontSize: fontSize);

  /// The four action buttons and the countdown box. By default the buttons
  /// are stacked over a small countdown box (the phone); with [twoByTwo] they
  /// are a 2 x 2 block over a countdown box that fills the rest of the height
  /// (the tablet).
  static Widget actions(VoidCallback onSpin, {bool twoByTwo = false}) =>
      _ActionColumn(onSpin: onSpin, twoByTwo: twoByTwo);

  /// The desktop screen's buttons: DOUBLE UP, REPEAT, CLEAR and REMOVE as a
  /// 2 x 2 block (see `_DesktopButtonBlock`). [printController] is the Windows
  /// app's print controller (null everywhere else); with it, a print player also
  /// gets BET beside CLEAR.
  static Widget desktopButtons({TcPrintController? printController}) =>
      _DesktopButtonBlock(printController: printController);
}

class _PanelHeader extends StatefulWidget {
  @override
  State<_PanelHeader> createState() => _PanelHeaderState();
}

class _PanelHeaderState extends State<_PanelHeader> with SingleTickerProviderStateMixin {
  late AnimationController _flashCtrl;
  late Animation<Color?> _colorAnim;

  @override
  void initState() {
    super.initState();
    _flashCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    )..repeat(reverse: true);
    _colorAnim = ColorTween(
      begin: AppColors.goldBright,
      end: AppColors.dangerRed,
    ).animate(_flashCtrl);
  }

  @override
  void dispose() {
    _flashCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 28,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF6B0000), Color(0xFF2A0000)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        border: Border(bottom: BorderSide(color: AppColors.goldPrimary, width: 1.5)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          const Spacer(),
          Consumer<GameProvider>(
            builder: (_, game, __) {
              if (game.countdown <= 5 && !game.isSpinning && game.countdown > 0) {
                return AnimatedBuilder(
                  animation: _colorAnim,
                  builder: (_, __) => Text(
                    'No More Play',
                    style: AppTextStyles.label(size: 10, color: _colorAnim.value)
                        .copyWith(fontWeight: FontWeight.w800),
                  ),
                );
              }
              return Text(
                'Place your chips',
                style: AppTextStyles.label(size: 10, color: AppColors.goldBright)
                    .copyWith(fontWeight: FontWeight.w800),
              );
            },
          ),
          // The exit (X) button no longer lives in this header; it moved to
          // the top-right corner of the wheel area (see ExitCornerButton in
          // exit_corner_button.dart, placed by game_screen.dart).
          const Spacer(),
        ],
      ),
    );
  }
}

class _StatsPanel extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Consumer2<GameProvider, AuthProvider>(
      builder: (_, game, auth, __) {
        final lastWin = game.lastWinBoxResult?.won == true ? game.lastWinBoxResult!.winAmount : 0;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF2E0800), Color(0xFF150200)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.goldPrimary, width: 1.2),
              boxShadow: [
                BoxShadow(
                  color: AppColors.goldPrimary.withValues(alpha: 0.15),
                  blurRadius: 4,
                  spreadRadius: 0.5,
                ),
              ],
            ),
            child: Row(
              children: [
                // Left Column: Play & Win
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildStatRow('PLAY:', '${game.totalBet}', Colors.white),
                        const SizedBox(height: 4),
                        _buildStatRow('WIN:', '+$lastWin', AppColors.successGreen),
                      ],
                    ),
                  ),
                ),
                // Vertical divider line
                Container(
                  width: 1.2,
                  height: 38,
                  color: AppColors.goldPrimary.withValues(alpha: 0.3),
                ),
                // Right Column: Balance
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text(
                          'BALANCE',
                          style: TextStyle(
                            fontFamily: 'DMSans',
                            fontWeight: FontWeight.w700,
                            fontSize: 9.5,
                            color: AppColors.textGoldLight,
                          ),
                        ),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${auth.coinBalance}',
                            style: AppTextStyles.number(size: 15, color: AppColors.goldBright),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildStatRow(String label, String value, Color valColor) {
    return Row(
      children: [
        Text(
          label,
          style: const TextStyle(
            fontFamily: 'DMSans',
            fontWeight: FontWeight.w700,
            fontSize: 9.5,
            color: AppColors.textGoldLight,
            letterSpacing: 1.0,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontFamily: 'Oswald',
                fontWeight: FontWeight.w500,
                fontSize: 12,
                color: valColor,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _HistoryGrid extends StatelessWidget {
  /// Height of one digit cell and the digit's font size; the phone's values
  /// are the defaults.
  final double cellHeight;
  final double fontSize;
  const _HistoryGrid({this.cellHeight = 12, this.fontSize = 8.5});

  @override
  Widget build(BuildContext context) {
    return Consumer<GameProvider>(
      builder: (_, game, __) {
        final hist = game.globalHistory;
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [AppColors.historyStart, AppColors.historyEnd],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: AppColors.goldPrimary.withValues(alpha: 0.5), 
              width: 1.0,
            ),
            boxShadow: const [
              BoxShadow(color: Colors.black54, blurRadius: 4),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: List.generate(10, (col) {
                  // Index 0 of spinHistory is the most recent.
                  // We display the last 10 spins: newest on the left (col 0), oldest on the right.
                  final hasSpin = col < hist.length;
                  final spin = hasSpin ? hist[col] : null;
                  return Expanded(
                    child: Column(
                      children: [
                        _DigitCell(spin?.red, const Color(0xFFffbbbb), cellHeight, fontSize),
                        const SizedBox(height: 1),
                        _DigitCell(spin?.green, const Color(0xFFaaffcc), cellHeight, fontSize),
                        const SizedBox(height: 1),
                        _DigitCell(spin?.black, Colors.white, cellHeight, fontSize),
                      ],
                    ),
                  );
                }),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DigitCell extends StatelessWidget {
  final int? digit;
  final Color textColor;
  final double height;
  final double fontSize;
  const _DigitCell(this.digit, this.textColor, this.height, this.fontSize);

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: digit != null ? const Color(0xFF1E0400) : Colors.transparent,
        borderRadius: BorderRadius.circular(2),
      ),
      child: Text(
        digit != null ? '$digit' : '-',
        style: TextStyle(
          fontFamily: 'Oswald',
          fontWeight: FontWeight.bold,
          fontSize: fontSize,
          color: digit != null ? textColor : Colors.white24,
        ),
      ),
    );
  }
}

class _ControlArea extends StatelessWidget {
  final VoidCallback onSpin;
  const _ControlArea({required this.onSpin});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Left Column: Chips
            _VerticalChips(),
            const SizedBox(width: 12),
            // Right Column: Action Buttons & Countdown
            Expanded(
              child: _ActionColumn(onSpin: onSpin),
            ),
          ],
        ),
      ),
    );
  }
}

/// The column of chips (2, 5, 10, 50, 100) left of the action buttons.
/// Tapping a chip calls `game.selectChip(chip)`; the column ignores touches
/// while betting is locked (`countdown <= 5` or spinning).
///
/// Chip size: each chip is as big as the column's height allows, between
/// [_minChipSize] (the size it always was, so it is never smaller than before)
/// and [_maxChipSize]. The selected chip is [_selectedExtra] bigger. The column
/// is only as wide as the selected chip needs, so the buttons and countdown box
/// beside it get the rest of the panel width.
class _VerticalChips extends StatelessWidget {
  static const List<ChipValue> _chips = ChipValue.values;

  static const double _minChipSize = 36.0;
  static const double _maxChipSize = 42.0;
  static const double _selectedExtra = 8.0;
  // Height kept free for the gaps between chips and the selected chip's glow.
  static const double _verticalReserve = 18.0;

  @override
  Widget build(BuildContext context) {
    return Consumer2<GameProvider, AuthProvider>(
      builder: (_, game, auth, __) {
        final isLocked = game.countdown <= 5 || game.isSpinning;
        return Opacity(
          opacity: 1.0,
          child: IgnorePointer(
            ignoring: isLocked,
            child: LayoutBuilder(
              builder: (_, constraints) {
                // Biggest chip size at which all chips plus the selected
                // chip's extra size and the reserve still fit the height.
                final chipSize = ((constraints.maxHeight - _selectedExtra - _verticalReserve) /
                        _chips.length)
                    .clamp(_minChipSize, _maxChipSize);
                final selectedSize = chipSize + _selectedExtra;
                return SizedBox(
                  width: selectedSize + 2,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: _chips.map((chip) {
                      final isSelected = game.activeChip == chip;
                      final amount = chip.amount;
                      return GestureDetector(
                        onTap: () => game.selectChip(chip),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          width: isSelected ? selectedSize : chipSize,
                          height: isSelected ? selectedSize : chipSize,
                          decoration: isSelected
                            ? BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: AppColors.goldBright, width: 1.5),
                                boxShadow: const [
                                  BoxShadow(
                                    color: AppColors.goldBright,
                                    blurRadius: 12,
                                    spreadRadius: 2,
                                  ),
                                  BoxShadow(
                                    color: Colors.white,
                                    blurRadius: 4,
                                    spreadRadius: 1,
                                  ),
                                ],
                              )
                            : const BoxDecoration(
                                shape: BoxShape.circle,
                              ),
                          child: Image.asset(
                            'assets/images/chip_$amount.webp',
                            fit: BoxFit.contain,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _ActionColumn extends StatelessWidget {
  final VoidCallback onSpin;
  /// False on the phone: the four buttons stacked, over a small countdown box.
  /// True on the tablet: the buttons as a 2 x 2 block, over a countdown box
  /// that fills the rest of the height.
  final bool twoByTwo;
  const _ActionColumn({required this.onSpin, this.twoByTwo = false});

  static const _btns = [
    ('INFO',   [Color(0xFF4169E1), Color(0xFF000080)], Colors.white, Color(0xFF7B9BFF)),
    ('DOUBLE', [Color(0xFFFFD700), Color(0xFF8B6914)], Color(0xFF350000), AppColors.goldBright),
    ('CLEAR',  [Color(0xFF8B0000), Color(0xFF3E0000)], Colors.white, Color(0xFFFF6666)),
    ('REMOVE', [Color(0xFF8B0000), Color(0xFF3E0000)], Colors.white, Color(0xFFFF6666)),
  ];

  @override
  Widget build(BuildContext context) {
    return Consumer2<GameProvider, AuthProvider>(
      builder: (_, game, auth, __) {
        final hasBets = game.board.total > 0;
        final showRebet = game.canRebet;
        // Checked separately from showRebet so an unaffordable rebet still
        // shows the REBET label (just disabled) instead of silently
        // swapping to DOUBLE -- the board is empty whenever showRebet is
        // true, so DOUBLE would show up correctly disabled too, but as the
        // wrong button entirely.
        final canAffordRebet = showRebet && game.canAffordRebet(auth);

        final isButtonsLocked = game.countdown <= 5 || game.isSpinning;

        // REBET uses a distinct purple/violet color to stand out
        const rebetBtn = (
          'REBET',
          [Color(0xFF6A0DAD), Color(0xFF3A0060)],
          Colors.white,
          Color(0xFFCC88FF),
        );

        // The four buttons. They are the same on the phone and the tablet;
        // only how they are arranged below differs.
        // INFO — disabled when countdown ≤ 5 or spinning, but not dim
        final infoBtn = _ActionBtn(_btns[0],
            isEnabled: !isButtonsLocked,
            dimWhenDisabled: false,
            onTap: () => _showInfo(context, game));
        // DOUBLE / REBET — toggles based on game state. REBET stays
        // labeled REBET even when unaffordable -- only its enabled
        // state depends on balance, never which button shows.
        final doubleBtn = showRebet
            ? _ActionBtn(rebetBtn, isEnabled: !isButtonsLocked && canAffordRebet,
                onTap: () => game.rebet(auth))
            : _ActionBtn(_btns[1], isEnabled: hasBets && !isButtonsLocked,
                onTap: () => game.doDouble(auth));
        // CLEAR — only when board has bets
        final clearBtn = _ActionBtn(_btns[2], isEnabled: hasBets && !isButtonsLocked,
            onTap: () => game.clearBets(auth));
        // REMOVE — only when board has bets; deselects the chip to enter remove mode
        final removeBtn = _ActionBtn(_btns[3], isEnabled: hasBets && !isButtonsLocked,
            onTap: () => game.deselectChip());

        if (twoByTwo) {
          // Tablet: INFO and DOUBLE / REBET on one row, CLEAR and REMOVE on
          // the next, then a countdown box that takes the rest of the height.
          return Column(
            children: [
              SizedBox(
                height: 52,
                child: Row(children: [infoBtn, const SizedBox(width: 8), doubleBtn]),
              ),
              SizedBox(
                height: 52,
                child: Row(children: [clearBtn, const SizedBox(width: 8), removeBtn]),
              ),
              const SizedBox(height: 8),
              Expanded(child: _CountdownBox(onSpin: onSpin, fill: true, digitSize: 56)),
            ],
          );
        }

        return Column(
          children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [infoBtn, doubleBtn, clearBtn, removeBtn],
              ),
            ),
            const SizedBox(height: 6),
            _CountdownBox(onSpin: onSpin),
          ],
        );
      },
    );
  }

  void _showInfo(BuildContext context, GameProvider game) {
    InfoDialog.show(context);
  }
}

/// The action buttons of the desktop screen: DOUBLE UP and REPEAT on top, and
/// CLEAR + REMOVE below (or CLEAR spanning the full bottom row in the Windows
/// app, where `isWindowsApp` is true and mouse right-click removes chips directly).
/// (INFO is the icon in the desktop top bar.)
///  - DOUBLE UP (the phone's DOUBLE): usable when there are bets,
///    `game.doDouble(auth)`.
///  - REPEAT (the phone's REBET): usable when `game.canRebet` and the player
///    can afford it, `game.rebet(auth)`. The phone shows it in place of DOUBLE;
///    here both are always visible, and since `canRebet` needs an empty board
///    while DOUBLE UP needs bets, only one of them is usable at a time.
///  - CLEAR: usable when there are bets, `game.clearBets(auth)`.
///  - REMOVE (non-Windows desktop layout only): usable when there are bets,
///    `game.deselectChip()`.
///  - BET (Windows app, print players only, beside CLEAR): the print press,
///    `TcPrintController.press` -- the same button that was PRINT in the top bar
///    until 2026-12-06, renamed and moved here; what it does is unchanged. Shown
///    while `showButtons` (Print on this round, or tickets still listed); green
///    and usable while `look` is ready, grey otherwise, gold while printing. When
///    it is not shown, CLEAR fills the row as before.
/// DOUBLE UP, REPEAT and CLEAR are locked in the last 5 seconds and while
/// spinning; BET follows the print controller's own rule (`look`).
class _DesktopButtonBlock extends StatelessWidget {
  const _DesktopButtonBlock({this.printController});

  /// The Windows app's print controller; null on the web and in tests.
  final TcPrintController? printController;

  static const _doubleUp = (
    'DOUBLE UP',
    [Color(0xFFFFD700), Color(0xFF8B6914)],
    Color(0xFF350000),
    AppColors.goldBright,
  );
  static const _repeat = (
    'REPEAT',
    [Color(0xFF6A0DAD), Color(0xFF3A0060)],
    Colors.white,
    Color(0xFFCC88FF),
  );

  /// BET's colours for each look: PRINT's old green / gold / grey, in the
  /// shape of the buttons beside it. Gold takes DOUBLE UP's dark label.
  static (String, List<Color>, Color, Color) _bet(TcPrintLook look) => switch (look) {
        TcPrintLook.ready => const ('BET', [Color(0xFF00AA00), Color(0xFF005500)], Colors.white, Color(0xFF55FF55)),
        TcPrintLook.printing => const ('BET', [Color(0xFFD4AF37), Color(0xFF8B6914)], Color(0xFF350000), AppColors.goldBright),
        TcPrintLook.idle => const ('BET', [Color(0xFF5C5C5C), Color(0xFF3A3A3A)], Colors.white, Color(0xFF8A8A8A)),
      };

  @override
  Widget build(BuildContext context) {
    final bet = printController;
    // The print controller tells when Print turns on or off and when a print
    // starts or ends, none of which the game provider reports.
    if (bet == null) return _block(context, null);
    return ListenableBuilder(listenable: bet, builder: (context, _) => _block(context, bet));
  }

  Widget _block(BuildContext context, TcPrintController? bet) {
    final hideRemove = isWindowsApp;
    return Consumer2<GameProvider, AuthProvider>(
      builder: (_, game, auth, __) {
        final hasBets = game.board.total > 0;
        final isLocked = game.countdown <= 5 || game.isSpinning;
        final canRepeat = game.canRebet && game.canAffordRebet(auth);
        return Column(
          children: [
            SizedBox(
              height: 58,
              child: Row(
                children: [
                  _ActionBtn(_doubleUp,
                      isEnabled: hasBets && !isLocked,
                      onTap: () => game.doDouble(auth)),
                  const SizedBox(width: 14),
                  _ActionBtn(_repeat,
                      isEnabled: canRepeat && !isLocked,
                      onTap: () => game.rebet(auth)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 58,
              child: Row(
                children: [
                  _ActionBtn(_ActionColumn._btns[2],
                      isEnabled: hasBets && !isLocked,
                      onTap: () => game.clearBets(auth)),
                  if (!hideRemove) ...[
                    const SizedBox(width: 14),
                    _ActionBtn(_ActionColumn._btns[3],
                        isEnabled: hasBets && !isLocked,
                        onTap: () => game.deselectChip()),
                  ],
                  if (bet != null && bet.showButtons) ...[
                    const SizedBox(width: 14),
                    // Not dimmed when unusable: grey already says so, and gold
                    // must stay bright while printing. No click sound, as PRINT had none.
                    _ActionBtn(_bet(bet.look),
                        isEnabled: bet.look == TcPrintLook.ready,
                        dimWhenDisabled: false,
                        clickSound: false,
                        onTap: bet.press),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// One of the right-panel action buttons (INFO, DOUBLE / REBET, CLEAR, REMOVE).
///
/// [data] is (label, [topColor, bottomColor], textColor, borderColor).
/// Behaviour: a tap plays the click sound and calls [onTap], but only while
/// [isEnabled] (otherwise the tap is ignored). A disabled button fades to 40%
/// opacity unless [dimWhenDisabled] is false. [clickSound] false skips the
/// click (BET, which never had one as PRINT).
///
/// 3D redesign, Phase 1: only how the button is painted. It has a glossy raised
/// face (lighter top, darker bottom, a shine band), a solid edge under it plus a
/// soft drop shadow, a press-down effect, and an 18pt Oswald label (the app's
/// number / display font, via AppTextStyles.number) that shrinks to fit instead
/// of overflowing on a narrow panel.
class _ActionBtn extends StatelessWidget {
  final (String, List<Color>, Color, Color) data;
  final VoidCallback onTap;
  final bool isEnabled;
  final bool dimWhenDisabled;
  final bool clickSound;
  const _ActionBtn(this.data,
      {required this.onTap, this.isEnabled = true, this.dimWhenDisabled = true, this.clickSound = true});

  @override
  Widget build(BuildContext context) {
    final top = data.$2.first;
    final bottom = data.$2.last;
    final highlight = _depthShade(top, lightnessDelta: 0.20, saturationScale: 0.8);
    final middle = Color.lerp(top, bottom, 0.35)!;
    final edge = _depthShade(bottom, lightnessDelta: -0.15);
    // Light label colors get a dark shadow; dark label colors (the gold DOUBLE
    // button) get a light one, so the text stays readable on either face.
    final lightLabel = data.$3.computeLuminance() > 0.5;

    // Disabled = same color but faded to 40% opacity. The tap is ignored (onTap is null).
    return Expanded(
      child: Opacity(
        opacity: isEnabled ? 1.0 : (dimWhenDisabled ? 0.40 : 1.0),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 2.5),
          child: GestureDetector(
            onTap: isEnabled
                ? () {
                    if (clickSound) SoundService().playButtonClick();
                    onTap();
                  }
                : null,
            child: _PressDepth(
              enabled: isEnabled,
              builder: (pressed) => Container(
                decoration: AppDecorations.actionButton(data.$2).copyWith(
                  gradient: LinearGradient(
                    colors: [highlight, top, middle, bottom],
                    stops: const [0.0, 0.46, 0.54, 1.0],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                  border: Border.all(color: data.$4, width: 1.0),
                  boxShadow: [
                    BoxShadow(
                      color: edge,
                      offset: Offset(0, pressed ? 1 : 3),
                    ),
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.6),
                      blurRadius: pressed ? 3 : 7,
                      offset: Offset(0, pressed ? 2 : 5),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(7),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Shine band across the upper part of the face.
                      Positioned.fill(
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: FractionallySizedBox(
                              heightFactor: 0.38,
                              widthFactor: 0.92,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(6),
                                    bottom: Radius.circular(10),
                                  ),
                                  gradient: LinearGradient(
                                    colors: [
                                      Colors.white.withValues(alpha: 0.5),
                                      Colors.white.withValues(alpha: 0.06),
                                    ],
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Thin bright line along the top edge (light catching the bevel).
                      Positioned(
                        top: 0, left: 0, right: 0,
                        height: 1,
                        child: ColoredBox(color: Colors.white.withValues(alpha: 0.6)),
                      ),
                      // Soft dark band along the bottom (the face curving away).
                      Positioned(
                        bottom: 0, left: 0, right: 0,
                        height: 7,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.32),
                              ],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                            ),
                          ),
                        ),
                      ),
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              data.$1,
                              style: AppTextStyles.number(size: 18, color: data.$3).copyWith(
                                fontWeight: FontWeight.w600,
                                letterSpacing: 1.5,
                                shadows: [
                                  Shadow(
                                    color: lightLabel
                                        ? Colors.black.withValues(alpha: 0.5)
                                        : Colors.white.withValues(alpha: 0.45),
                                    offset: const Offset(0, 1),
                                  ),
                                ],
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
      ),
    );
  }
}

/// Returns [c] with its lightness moved by [lightnessDelta] and its saturation
/// multiplied by [saturationScale] (both results clamped to 0..1). Used only to
/// derive the lighter highlight and darker edge shades of the 3D action buttons
/// from each button's own two colors.
Color _depthShade(Color c, {double lightnessDelta = 0, double saturationScale = 1}) {
  final hsl = HSLColor.fromColor(c);
  return hsl
      .withLightness((hsl.lightness + lightnessDelta).clamp(0.0, 1.0))
      .withSaturation((hsl.saturation * saturationScale).clamp(0.0, 1.0))
      .toColor();
}

/// Tells its [builder] whether a finger is currently pressing down on it, so the
/// 3D button can sink 2px while held. It only watches raw pointer events (a
/// [Listener] does not take part in the tap gesture), so the button's own tap
/// handling is not affected. Does nothing when [enabled] is false.
class _PressDepth extends StatefulWidget {
  final bool enabled;
  final Widget Function(bool pressed) builder;
  const _PressDepth({required this.enabled, required this.builder});

  @override
  State<_PressDepth> createState() => _PressDepthState();
}

class _PressDepthState extends State<_PressDepth> {
  bool _pressed = false;

  void _set(bool value) {
    if (!widget.enabled && value) return;
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: Transform.translate(
        offset: Offset(0, _pressed ? 2 : 0),
        child: widget.builder(_pressed),
      ),
    );
  }
}

class _CountdownBox extends StatefulWidget {
  final VoidCallback onSpin;
  /// When true the box fills all the height it is given (the tablet); when
  /// false it is only as tall as its content (the phone).
  final bool fill;
  /// Font size of the number (28 on the phone).
  final double digitSize;
  const _CountdownBox({required this.onSpin, this.fill = false, this.digitSize = 28});

  @override
  State<_CountdownBox> createState() => _CountdownBoxState();
}

class _CountdownBoxState extends State<_CountdownBox> with SingleTickerProviderStateMixin {
  late AnimationController _pulseCtrl;
  late Animation<double> _pulseAnim;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    )..repeat(reverse: true);
    _pulseAnim = Tween<double>(begin: 1.0, end: 1.08).animate(
      CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  /// Places the number window in the box's column: as is when the box is only
  /// as tall as its content (the phone), or stretched to all the spare height
  /// when the box fills its space (the tablet).
  Widget _windowSlot(Widget window) => widget.fill ? Expanded(child: window) : window;

  @override
  Widget build(BuildContext context) {
    return Consumer<GameProvider>(
      builder: (_, game, __) {
        final isLow = game.countdown <= 8;
        // Glow and lower-edge colors for the digits: gold normally, red once
        // the countdown is low (the same isLow rule that already picks the
        // digit color below).
        final glow = isLow ? const Color(0xFFFF4632) : AppColors.goldBright;
        final digitEdge = isLow ? const Color(0xFF7A1208) : const Color(0xFF7A5A00);
        // 3D redesign, Phase 2: only how the box is painted. A raised plate
        // (glossy gold-edged frame, solid edge underneath, soft drop shadow)
        // holding a pressed-in window for the number, with glowing, embossed
        // digits. What the box shows (the digits, the 00 while spinning, the
        // red color and pulse when low) is unchanged.
        return Container(
          width: double.infinity,
          height: widget.fill ? double.infinity : null,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF6A2A0C), Color(0xFF3A1206), Color(0xFF1C0603), Color(0xFF0D0302)],
              stops: [0.0, 0.48, 0.52, 1.0],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: const Color(0xFFFFE27A),
              width: 1.5,
            ),
            boxShadow: [
              const BoxShadow(color: Color(0xFF120000), offset: Offset(0, 4)),
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.65),
                blurRadius: 9,
                offset: const Offset(0, 7),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6.5),
            child: Stack(
              fit: widget.fill ? StackFit.expand : StackFit.loose,
              children: [
                // Soft dark band along the bottom (the plate curving away).
                Positioned(
                  bottom: 0, left: 0, right: 0,
                  height: 8,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Colors.transparent, Colors.black.withValues(alpha: 0.4)],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 6),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // The pressed-in number window (when the box fills its
                      // space, the window takes all the height not used by the label).
                      _windowSlot(Container(
                        margin: const EdgeInsets.symmetric(horizontal: 7),
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF050100), Color(0xFF1F0803)],
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                          ),
                          borderRadius: BorderRadius.circular(7),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.white.withValues(alpha: 0.22),
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            // Shadow falling across the top of the window (it sits below the frame).
                            Positioned.fill(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(7),
                                child: Align(
                                  alignment: Alignment.topCenter,
                                  child: SizedBox(
                                    height: 9,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          colors: [
                                            Colors.black.withValues(alpha: 0.85),
                                            Colors.transparent,
                                          ],
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Center(
                              child: AnimatedBuilder(
                                animation: _pulseAnim,
                                builder: (_, child) => Transform.scale(
                                  scale: (isLow && game.board.total > 0) ? _pulseAnim.value : 1.0,
                                  child: child,
                                ),
                                child: Text(
                                  game.isSpinning ? '00' : game.countdown.toString().padLeft(2, '0'),
                                  style: GoogleFonts.oswald(
                                    fontSize: widget.digitSize,
                                    fontWeight: FontWeight.w700,
                                    height: 1.1,
                                    color: isLow ? AppColors.dangerRed : AppColors.goldBright,
                                    shadows: [
                                      Shadow(color: glow.withValues(alpha: 0.7), blurRadius: 9),
                                      Shadow(color: digitEdge, offset: const Offset(0, 2)),
                                      Shadow(
                                        color: Colors.black.withValues(alpha: 0.8),
                                        blurRadius: 3,
                                        offset: const Offset(0, 3),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      )),
                      const SizedBox(height: 3),
                      Text(
                        'SECONDS LEFT',
                        style: TextStyle(
                          fontFamily: 'DMSans',
                          fontWeight: FontWeight.w700,
                          fontSize: 8.0,
                          height: 1.0,
                          color: AppColors.textGold,
                          letterSpacing: 1.5,
                          shadows: [
                            Shadow(color: Colors.black.withValues(alpha: 0.9), offset: const Offset(0, -1)),
                            Shadow(color: Colors.white.withValues(alpha: 0.25), offset: const Offset(0, 1)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                // Light catching the top of the plate (shine band + thin bright line).
                Positioned(
                  top: 0, left: 0, right: 0,
                  height: 1,
                  child: ColoredBox(color: Colors.white.withValues(alpha: 0.45)),
                ),
                Positioned(
                  top: 2, left: 5, right: 5,
                  height: 6,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(6),
                          bottom: Radius.circular(10),
                        ),
                        gradient: LinearGradient(
                          colors: [
                            Colors.white.withValues(alpha: 0.3),
                            Colors.white.withValues(alpha: 0.0),
                          ],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
