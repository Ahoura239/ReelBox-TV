import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const reelboxTv = bool.fromEnvironment('REELBOX_TV');

/// The TV build uses the same routes and data as the phone build, but opts
/// into remote interactions at the app boundary, including in pushed routes.
class TvMode extends InheritedWidget {
  const TvMode({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TvMode>() != null;

  @override
  bool updateShouldNotify(TvMode oldWidget) => false;
}

/// InkWell's ink is behind opaque artwork. Paint TV focus over the content
/// and track the actual control rather than any nested action it contains.
class TvInkWell extends StatefulWidget {
  const TvInkWell({
    super.key,
    required this.onTap,
    required this.child,
    this.borderRadius,
    this.label,
    this.autofocus = false,
  });

  final VoidCallback? onTap;
  final Widget child;
  final BorderRadius? borderRadius;
  final String? label;
  final bool autofocus;

  @override
  State<TvInkWell> createState() => _TvInkWellState();
}

class _TvInkWellState extends State<TvInkWell> {
  late final FocusNode _focus = FocusNode(debugLabel: widget.label)
    ..addListener(_onFocusChange);
  bool _focused = false;

  void _onFocusChange() {
    if (_focused != _focus.hasPrimaryFocus) {
      setState(() => _focused = _focus.hasPrimaryFocus);
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tv = TvMode.of(context);
    if (!tv) {
      return InkWell(
        onTap: widget.onTap,
        borderRadius: widget.borderRadius,
        child: widget.child,
      );
    }
    final radius = widget.borderRadius ?? BorderRadius.circular(8);
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: _focused
            ? Border.all(color: Theme.of(context).colorScheme.primary, width: 3)
            : null,
      ),
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: widget.borderRadius,
        autofocus: widget.autofocus,
        focusNode: _focus,
        child: widget.child,
      ),
    );
  }
}

/// Traversing a search field should not open the keyboard. OK opens a short
/// editing dialog, whose focused field is then owned by Android's TV IME.
class TvTextEntry extends StatelessWidget {
  const TvTextEntry({
    super.key,
    required this.hint,
    required this.value,
    required this.onSubmitted,
  });

  final String hint;
  final String value;
  final ValueChanged<String> onSubmitted;

  Future<void> _edit(BuildContext context) async {
    var draft = value;
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(hint),
        content: TextFormField(
          autofocus: true,
          initialValue: value,
          textInputAction: TextInputAction.search,
          onChanged: (value) => draft = value,
          onFieldSubmitted: (value) => Navigator.pop(dialog, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, draft),
            child: Text(MaterialLocalizations.of(dialog).okButtonLabel),
          ),
        ],
      ),
    );
    if (context.mounted && result != null) onSubmitted(result);
  }

  @override
  Widget build(BuildContext context) => TvInkWell(
    label: 'TV text entry',
    onTap: () => _edit(context),
    child: InputDecorator(
      decoration: InputDecoration(
        prefixIcon: const Icon(Icons.search),
        hintText: hint,
      ),
      child: Text(value.isEmpty ? hint : value),
    ),
  );
}

/// Reading panes can contain pages of text without a focusable descendant.
/// Give them a single stop so the arrows can scroll instead of skipping text.
class TvReadingPane extends StatelessWidget {
  const TvReadingPane({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final tv = TvMode.of(context);
    final view = ListView(
      primary: tv ? true : null,
      padding: const EdgeInsets.all(20),
      children: children,
    );
    if (!tv) return view;
    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.arrowDown): ScrollIntent(
          direction: AxisDirection.down,
        ),
        SingleActivator(LogicalKeyboardKey.arrowUp): ScrollIntent(
          direction: AxisDirection.up,
        ),
      },
      child: Focus(autofocus: true, child: view),
    );
  }
}
