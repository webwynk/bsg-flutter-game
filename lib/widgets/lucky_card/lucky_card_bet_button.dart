// BET: the print press for a player who plays with printed tickets, in the Windows app's desktop
// layout. It is the last button in the action bar's row, after DOUBLE (or REBET) and CLEAR
// (lucky_card_controls_binding.dart). Until 2026-12-06 this was PRINT in the top bar
// (lucky_card_print_bar.dart); only its name and place changed. A tap is
// LuckyCardPrintController.press, exactly as before: printer check, then the server's charge, then
// the paper.
//
//   * PRINT's colours, in the shape of the buttons beside it (lucky_card_action_buttons.dart):
//     green while there are chips to print and betting is open, grey otherwise, gold while printing.
//   * The word stays BET in every state. Never dimmed: grey already says "not now", and gold must
//     stay bright while a ticket prints.
//   * No click sound, as PRINT had none.
//
// Belongs to Lucky Card only.

import 'package:flutter/widgets.dart';

import '../../print_ticket/lucky_card_print_controller.dart';
import 'lucky_card_action_buttons.dart';
import 'lucky_card_layout.dart';
import 'lucky_card_palette.dart';
import 'lucky_card_stake_text.dart';

/// The word on the button.
const String kLuckyCardBetLabel = 'BET';

/// BET's colours for each look of the print controller: PRINT's green, gold and grey fills, with a
/// rim, an edge under it and a glow chosen like the other buttons' (lucky_card_palette.dart).
LuckyCardButtonLook luckyCardBetLook(LuckyCardPrintLook look) => switch (look) {
      LuckyCardPrintLook.ready => const LuckyCardButtonLook(
          fill: [Color(0xFF55FF55), Color(0xFF00AA00), Color(0xFF005500)],
          stops: [0.0, 0.45, 1.0],
          border: Color(0xFFC4FFC4),
          shadow: Color(0xFF003A00),
          glow: Color(0x7300CC00),
          textShadow: Color(0xFF003A00),
        ),
      LuckyCardPrintLook.printing => const LuckyCardButtonLook(
          fill: [Color(0xFFFFE066), Color(0xFFD4AF37), Color(0xFF8B6914)],
          stops: [0.0, 0.45, 1.0],
          border: Color(0xFFFFF3A8),
          shadow: Color(0xFF5A3F00),
          glow: Color(0x80FFC400),
          textShadow: Color(0xFF5A3F00),
        ),
      LuckyCardPrintLook.idle => const LuckyCardButtonLook(
          fill: [Color(0xFF8A8A8A), Color(0xFF5C5C5C), Color(0xFF3A3A3A)],
          stops: [0.0, 0.45, 1.0],
          border: Color(0xFFC8C8C8),
          shadow: Color(0xFF222222),
          glow: Color(0x00000000),
          textShadow: Color(0xFF222222),
        ),
    };

class LuckyCardBetButton extends StatefulWidget {
  const LuckyCardBetButton({super.key, required this.controller, required this.layout, required this.size});

  final LuckyCardPrintController controller;
  final LuckyCardLayout layout;

  /// The whole tappable area, in dp (its slot in the row).
  final Size size;

  @override
  State<LuckyCardBetButton> createState() => _LuckyCardBetButtonState();
}

class _LuckyCardBetButtonState extends State<LuckyCardBetButton> {
  bool _pressed = false;

  void _setPressed(bool pressed) {
    if (_pressed != pressed && mounted) setState(() => _pressed = pressed);
  }

  @override
  Widget build(BuildContext context) {
    // The look follows the controller: the board, the lock and a print in progress.
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        final look = controller.look;
        final ready = look == LuckyCardPrintLook.ready;
        final colours = luckyCardBetLook(look);
        final layout = widget.layout;
        final radius = BorderRadius.circular(layout.buttonRadius);

        // The same face as LuckyCardActionButton's, without the red flash (BET's refusals come as
        // the screen's "BET" popup, from the controller).
        final face = DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colours.fill,
              stops: colours.stops,
            ),
            border: Border.all(color: colours.border, width: 2),
            boxShadow: [
              BoxShadow(color: colours.shadow, offset: const Offset(0, 4)),
              BoxShadow(color: colours.glow, offset: const Offset(0, 6), blurRadius: 14),
              const BoxShadow(color: Color(0x2E000000), offset: Offset(0, -3)),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: widget.size.height * 0.47,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: kDesignButtonGlossStops,
                        colors: kDesignButtonGloss,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Center(
                    child: LayoutBuilder(
                      builder: (context, c) {
                        final fontSize = fitLuckyCardFontSize(
                          text: kLuckyCardBetLabel,
                          style: const TextStyle(fontFamily: 'Oswald', fontWeight: FontWeight.w700, letterSpacing: 0.5),
                          maxWidth: c.maxWidth,
                          preferred: layout.designButtonFont,
                        );
                        return Text(
                          kLuckyCardBetLabel,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.visible,
                          textScaler: TextScaler.noScaling,
                          style: TextStyle(
                            fontFamily: 'Oswald',
                            fontWeight: FontWeight.w700,
                            fontSize: fontSize,
                            letterSpacing: 0.5,
                            color: colours.textColor,
                            shadows: [Shadow(color: colours.textShadow, offset: const Offset(0, 2))],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

        return Semantics(
          container: true,
          button: true,
          enabled: ready,
          excludeSemantics: true,
          label: 'Bet: buy and print a ticket for the chips on the board',
          onTap: ready ? controller.press : null,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: ready ? controller.press : null,
            onTapDown: ready ? (_) => _setPressed(true) : null,
            onTapUp: (_) => _setPressed(false),
            onTapCancel: () => _setPressed(false),
            child: SizedBox(
              width: widget.size.width,
              height: widget.size.height,
              child: AnimatedScale(
                scale: _pressed ? 0.94 : 1.0,
                duration: const Duration(milliseconds: 90),
                child: face,
              ),
            ),
          ),
        );
      },
    );
  }
}
