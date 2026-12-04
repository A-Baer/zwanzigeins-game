import 'package:flutter/material.dart';

import '../../app/app_theme.dart';

/// Shows typed digits in place-value slots, filled from left to right in the
/// order a number is written.
class DigitSlots extends StatelessWidget {
  const DigitSlots({
    super.key,
    required this.value,
    required this.labels,
    required this.enabled,
  });

  final String value;

  /// One label per slot, highest place value first.
  final List<String> labels;

  /// Marks the slot that receives the next digit.
  final bool enabled;

  @override
  Widget build(BuildContext context) => Semantics(
    label: value.isEmpty ? 'Noch keine Eingabe' : 'Eingabe $value',
    child: ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < labels.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: _Slot(
                key: Key('digit-slot-$i'),
                label: labels[i],
                digit: i < value.length ? value[i] : null,
                active: enabled && i == value.length,
              ),
            ),
        ],
      ),
    ),
  );
}

/// A number pad for [DigitSlots]. It holds no state: the owner keeps the
/// value and reacts to the callbacks, so hardware keys can drive the same
/// entry.
class DigitKeys extends StatelessWidget {
  const DigitKeys({
    super.key,
    required this.value,
    required this.length,
    required this.enabled,
    required this.onDigit,
    required this.onBackspace,
    required this.onSubmit,
  });

  final String value;

  /// Number of digits a complete entry has.
  final int length;
  final bool enabled;
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onSubmit;

  bool get _complete => value.length >= length;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final row in const [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
          ])
            _row([for (final digit in row) _digit(digit)]),
          _row([
            _PadButton(
              key: const Key('digit-back'),
              tooltip: 'Letzte Ziffer löschen',
              onPressed: enabled && value.isNotEmpty ? onBackspace : null,
              child: const Icon(Icons.backspace_outlined),
            ),
            _digit('0'),
            _PadButton(
              key: const Key('digit-submit'),
              tooltip: 'Ergebnis prüfen',
              filled: true,
              // Only a complete entry can be checked, so a slip on the
              // check key does not cost the task.
              onPressed: enabled && _complete ? onSubmit : null,
              child: const Icon(Icons.check_rounded),
            ),
          ]),
        ],
      ),
    ),
  );

  Widget _digit(String digit) => _PadButton(
    key: Key('digit-$digit'),
    onPressed: enabled && !_complete ? () => onDigit(digit) : null,
    child: Text(digit),
  );

  Widget _row(List<Widget> buttons) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      children: [
        for (var i = 0; i < buttons.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: buttons[i]),
        ],
      ],
    ),
  );
}

class _Slot extends StatelessWidget {
  const _Slot({
    super.key,
    required this.label,
    required this.digit,
    required this.active,
  });

  final String label;
  final String? digit;
  final bool active;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 64,
        height: 72,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: active ? AppColors.darkGreen : AppColors.border,
            width: active ? 2.4 : 1.4,
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            digit ?? '',
            style: const TextStyle(
              color: AppColors.ink,
              fontSize: 40,
              height: 1,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ),
      const SizedBox(height: 4),
      Text(
        label,
        style: const TextStyle(
          color: AppColors.muted,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

class _PadButton extends StatelessWidget {
  const _PadButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.tooltip,
    this.filled = false,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final String? tooltip;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    const text = TextStyle(fontSize: 22, fontWeight: FontWeight.w800);
    const size = Size(48, 50);
    final label = FittedBox(fit: BoxFit.scaleDown, child: child);
    final Widget button = filled
        ? ElevatedButton(
            onPressed: onPressed,
            style: ElevatedButton.styleFrom(
              minimumSize: size,
              fixedSize: const Size.fromHeight(50),
              padding: EdgeInsets.zero,
              textStyle: text,
            ),
            child: label,
          )
        : OutlinedButton(
            onPressed: onPressed,
            style: OutlinedButton.styleFrom(
              backgroundColor: Colors.white,
              minimumSize: size,
              fixedSize: const Size.fromHeight(50),
              padding: EdgeInsets.zero,
              textStyle: text,
            ),
            child: label,
          );
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }
}
