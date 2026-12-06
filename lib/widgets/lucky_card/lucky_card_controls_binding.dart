// Connects the chip rail and the three buttons to the Lucky Card provider, and puts
// the whole side column together.
//
//   LuckyCardCanvas(
//     side: (context, layout) => LuckyCardSideColumn(provider: p, layout: layout, art: art),
//   )
//
// Like the other bindings, each piece reads only what it shows into a small value and
// redraws only when that value changes: a tick of the countdown redraws none of them;
// a chip placed redraws the buttons (their "is there a bet" state) and nothing else.
//
// What the buttons do, exactly as Triple Chance's:
//   * DOUBLE doubles every stake; shown while there is a bet or no earlier bet to repeat.
//   * REBET takes DOUBLE's place when the board is empty and an earlier bet exists; it
//     keeps its name when the player cannot afford it, and is then dimmed.
//   * CLEAR gives every chip back.
//   * REMOVE puts the chip in hand down; taps on the board then take chips back. It
//     is not an undo (spec §17Y). On the Windows desktop app (`isWindowsApp`), REMOVE
//     is hidden and mouse right-click removes chips directly while keeping the held
//     chip selected.
//   * BET (desktop action bar, Windows app, print players only; since 2026-12-06): the
//     print press that was PRINT in the top bar, at the end of the row
//     (lucky_card_bet_button.dart). The row's buttons share its width equally, so it is
//     DOUBLE | CLEAR | BET while BET shows and DOUBLE | CLEAR otherwise.
//
// Belongs to Lucky Card only.

import 'package:flutter/widgets.dart';

import '../../models/lucky_card_board.dart';
import '../../print_ticket/lucky_card_print_controller.dart';
import '../../providers/lucky_card_provider.dart';
import '../../utils/desktop_window.dart';
import 'lucky_card_action_buttons.dart';
import 'lucky_card_art.dart';
import 'lucky_card_bet_button.dart';
import 'lucky_card_bet_panel.dart';
import 'lucky_card_chip_rail.dart';
import 'lucky_card_layout.dart';
import 'lucky_card_readouts.dart';
import 'lucky_card_readouts_binding.dart';

/// What the chip rail shows.
@immutable
class LuckyCardChipRailSnapshot {
  const LuckyCardChipRailSnapshot({required this.activeChip, required this.isLocked});

  factory LuckyCardChipRailSnapshot.of(LuckyCardProvider p) =>
      LuckyCardChipRailSnapshot(activeChip: p.activeChip, isLocked: p.isLocked);

  final LuckyCardChip? activeChip;
  final bool isLocked;

  @override
  bool operator ==(Object other) =>
      other is LuckyCardChipRailSnapshot && other.activeChip == activeChip && other.isLocked == isLocked;

  @override
  int get hashCode => Object.hash(activeChip, isLocked);
}

/// What the three buttons show.
@immutable
class LuckyCardButtonsSnapshot {
  const LuckyCardButtonsSnapshot({
    required this.isLocked,
    required this.hasBets,
    required this.showRebet,
    required this.canAffordRebet,
  });

  factory LuckyCardButtonsSnapshot.of(LuckyCardProvider p) => LuckyCardButtonsSnapshot(
        isLocked: p.isLocked,
        hasBets: !p.isBoardEmpty,
        showRebet: p.canRebet,
        canAffordRebet: p.canRebet && p.canAffordRebet,
      );

  final bool isLocked;
  final bool hasBets;

  /// REBET is shown in DOUBLE's place.
  final bool showRebet;

  /// Only meaningful while [showRebet].
  final bool canAffordRebet;

  @override
  bool operator ==(Object other) =>
      other is LuckyCardButtonsSnapshot &&
      other.isLocked == isLocked &&
      other.hasBets == hasBets &&
      other.showRebet == showRebet &&
      other.canAffordRebet == canAffordRebet;

  @override
  int get hashCode => Object.hash(isLocked, hasBets, showRebet, canAffordRebet);
}

/// The chip rail, linked to the provider.
class LuckyCardChipRailBinding extends StatelessWidget {
  const LuckyCardChipRailBinding({
    super.key,
    required this.provider,
    required this.layout,
    required this.art,
    this.onChipSelected,
  });

  final LuckyCardProvider provider;
  final LuckyCardLayout layout;
  final LuckyCardArt art;

  /// A chip was picked up (the click sound).
  final void Function(LuckyCardChip chip)? onChipSelected;

  @override
  Widget build(BuildContext context) {
    return LuckyCardSelector<LuckyCardChipRailSnapshot>(
      provider: provider,
      select: LuckyCardChipRailSnapshot.of,
      builder: (context, s) => LuckyCardChipRail(
        layout: layout,
        art: art,
        activeChip: s.activeChip,
        isLocked: s.isLocked,
        onSelect: (chip) {
          final result = provider.selectChip(chip);
          if (result.isClean) onChipSelected?.call(chip);
          return result;
        },
      ),
    );
  }
}

/// DOUBLE (or REBET), CLEAR and REMOVE, linked to the provider; plus BET for a print player on the
/// desktop bar.
class LuckyCardActionButtonsBinding extends StatelessWidget {
  const LuckyCardActionButtonsBinding({
    super.key,
    required this.provider,
    required this.layout,
    this.zone,
    this.onPressed,
    this.onRefused,
    this.printController,
  });

  /// The Windows app's print controller, passed only by the desktop bar ([LuckyCardActionBar]);
  /// null everywhere else. With it, BET joins the end of the row while the controller shows its
  /// buttons (Print on this round, or tickets still listed).
  final LuckyCardPrintController? printController;

  final LuckyCardProvider provider;
  final LuckyCardLayout layout;

  /// The canvas zone the buttons are placed in, whose top-left corner their rects are measured from.
  /// Null means the bet panel ([LuckyCardLayout.side]); the desktop passes its bottom bar,
  /// [LuckyCardLayout.actionBar].
  final Rect? zone;

  /// A button was accepted (the click sound).
  final void Function(LuckyCardControl control)? onPressed;

  /// A button could not do all it was asked, and why.
  final LuckyCardControlRefused? onRefused;

  @override
  Widget build(BuildContext context) {
    final controller = printController;
    if (controller == null) return _row(context, null);
    // Redrawn only when BET appears or goes, not on every tick the controller reports.
    return _WhenPrintShown(
        controller: controller, builder: (context, shown) => _row(context, shown ? controller : null));
  }

  Widget _row(BuildContext context, LuckyCardPrintController? bet) {
    final side = zone ?? layout.side;
    final hideRemove = isWindowsApp;
    final buttonCount = (hideRemove ? 2 : LuckyCardLayout.actionButtonCount) + (bet == null ? 0 : 1);
    return LuckyCardSelector<LuckyCardButtonsSnapshot>(
      provider: provider,
      select: LuckyCardButtonsSnapshot.of,
      builder: (context, s) {
        Widget button(int slot, LuckyCardControl control, bool enabled, LuckyCardBoardResult Function() action) {
          final rect = layout.actionButton(slot, count: buttonCount);
          return Positioned.fromRect(
            rect: layout.within(side, rect),
            child: LuckyCardActionButton(
              key: ValueKey('button-${control.name}'),
              layout: layout,
              control: control,
              size: rect.size,
              enabled: enabled,
              isLocked: s.isLocked,
              onTap: action,
              onPressed: onPressed == null ? null : () => onPressed!(control),
              onRefused: onRefused,
            ),
          );
        }

        return Stack(
          clipBehavior: Clip.none,
          children: [
            s.showRebet
                ? button(0, LuckyCardControl.rebet, s.canAffordRebet, provider.rebet)
                : button(0, LuckyCardControl.doubleBet, s.hasBets, provider.doubleBet),
            button(1, LuckyCardControl.clear, s.hasBets, provider.clearBoard),
            if (!hideRemove)
              button(2, LuckyCardControl.remove, s.hasBets, () {
                provider.deselectChip();
                return const LuckyCardBoardResult();
              }),
            if (bet != null) _bet(side, bet, buttonCount),
          ],
        );
      },
    );
  }

  /// BET in the row's last slot.
  Widget _bet(Rect side, LuckyCardPrintController bet, int count) {
    final rect = layout.actionButton(count - 1, count: count);
    return Positioned.fromRect(
      rect: layout.within(side, rect),
      child: LuckyCardBetButton(key: const ValueKey('button-bet'), controller: bet, layout: layout, size: rect.size),
    );
  }
}

/// Builds with whether the print controller shows its buttons, and rebuilds only when that changes.
class _WhenPrintShown extends StatefulWidget {
  const _WhenPrintShown({required this.controller, required this.builder});

  final LuckyCardPrintController controller;
  final Widget Function(BuildContext context, bool shown) builder;

  @override
  State<_WhenPrintShown> createState() => _WhenPrintShownState();
}

class _WhenPrintShownState extends State<_WhenPrintShown> {
  late bool _shown;

  @override
  void initState() {
    super.initState();
    _shown = widget.controller.showButtons;
    widget.controller.addListener(_check);
  }

  @override
  void didUpdateWidget(_WhenPrintShown old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_check);
      widget.controller.addListener(_check);
      _shown = widget.controller.showButtons;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_check);
    super.dispose();
  }

  void _check() {
    final now = widget.controller.showButtons;
    if (now != _shown && mounted) setState(() => _shown = now);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _shown);
}

/// The tablet's chip bar, under the board (spec §17BN): the same purple box as the bet panel with
/// the five chips centred in it. On a phone the chips are in the panel, so this is not used there.
class LuckyCardChipBar extends StatelessWidget {
  const LuckyCardChipBar({
    super.key,
    required this.provider,
    required this.layout,
    required this.art,
    this.onChipSelected,
  });

  final LuckyCardProvider provider;
  final LuckyCardLayout layout;
  final LuckyCardArt art;
  final void Function(LuckyCardChip chip)? onChipSelected;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(child: LuckyCardBetPanelFrame(radius: layout.panelRadius)),
        Positioned.fromRect(
          rect: layout.within(layout.chipBar, layout.chipRail),
          child: LuckyCardChipRailBinding(
            provider: provider,
            layout: layout,
            art: art,
            onChipSelected: onChipSelected,
          ),
        ),
      ],
    );
  }
}

/// The whole bet panel: its frame, PLAY | WIN, the results, the three buttons and, on a phone, the
/// chip row (on a tablet the chips are in [LuckyCardChipBar]).
class LuckyCardSideColumn extends StatelessWidget {
  const LuckyCardSideColumn({
    super.key,
    required this.provider,
    required this.layout,
    required this.art,
    this.onChipSelected,
    this.onButtonPressed,
    this.onButtonRefused,
  });

  final LuckyCardProvider provider;
  final LuckyCardLayout layout;
  final LuckyCardArt art;
  final void Function(LuckyCardChip chip)? onChipSelected;
  final void Function(LuckyCardControl control)? onButtonPressed;
  final LuckyCardControlRefused? onButtonRefused;

  @override
  Widget build(BuildContext context) {
    final side = layout.side;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(child: LuckyCardBetPanelFrame(radius: layout.panelRadius)),
        Positioned.fill(child: LuckyCardSideReadouts(provider: provider, layout: layout, art: art)),
        if (!layout.isTablet)
          Positioned.fromRect(
            rect: layout.within(side, layout.chipRail),
            child: LuckyCardChipRailBinding(
              provider: provider,
              layout: layout,
              art: art,
              onChipSelected: onChipSelected,
            ),
          ),
        Positioned.fill(
          child: LuckyCardActionButtonsBinding(
            provider: provider,
            layout: layout,
            onPressed: onButtonPressed,
            onRefused: onButtonRefused,
          ),
        ),
      ],
    );
  }
}

/// Loads the chips and the suit icons into the image cache before the screen shows.
Future<void> precacheLuckyCardSideColumn(BuildContext context, LuckyCardLayout layout, LuckyCardArt art) =>
    Future.wait([precacheLuckyCardChips(context, layout, art), precacheLuckyCardResults(context, layout, art)]);
