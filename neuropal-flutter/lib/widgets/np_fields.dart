// Text fields with their name above them, always in sight, and what is wrong
// below. A tap on the name goes to the field, too.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/np_style.dart';
import 'np_controls.dart';

class NpTextField extends StatefulWidget {
  const NpTextField({
    super.key,
    required this.label,
    required this.controller,
    this.focusNode,
    this.hint,
    this.helper,
    this.problem,
    this.keyboard,
    this.action,
    this.autofill,
    this.capitalization = TextCapitalization.none,
    this.formatters,
    this.corrects = true,
    this.obscure = false,
    this.trailing,
    this.lines = 1,
    this.onChanged,
    this.onSubmitted,
  });

  final String label;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final String? hint;
  final String? helper;

  /// What is wrong with what was typed; read out where it appears.
  final String? problem;
  final TextInputType? keyboard;
  final TextInputAction? action;
  final Iterable<String>? autofill;
  final TextCapitalization capitalization;
  final List<TextInputFormatter>? formatters;

  /// Words, not an address or a code.
  final bool corrects;
  final bool obscure;
  final Widget? trailing;

  /// It grows to this many.
  final int lines;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<NpTextField> createState() => _NpTextFieldState();
}

class _NpTextFieldState extends State<NpTextField> {
  FocusNode? _own;
  FocusNode get _focus => widget.focusNode ?? (_own ??= FocusNode());

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _focus.requestFocus,
          child: NpFieldLabel(widget.label),
        ),
        Semantics(
          label: widget.label,
          child: TextField(
            controller: widget.controller,
            focusNode: _focus,
            keyboardType: widget.keyboard,
            textInputAction: widget.action,
            autofillHints: widget.autofill,
            textCapitalization: widget.capitalization,
            inputFormatters: widget.formatters,
            autocorrect: widget.corrects,
            enableSuggestions: widget.corrects,
            obscureText: widget.obscure,
            minLines: 1,
            maxLines: widget.lines,
            style: s.bodyText,
            decoration: InputDecoration(
              hintText: widget.hint,
              helperText: widget.helper,
              helperStyle: s.second,
              helperMaxLines: 3,
              errorText: widget.problem,
              errorStyle: s.second.copyWith(color: s.error),
              errorMaxLines: 4,
              suffixIcon: widget.trailing,
            ),
            onChanged: widget.onChanged,
            onSubmitted: widget.onSubmitted,
          ),
        ),
      ],
    );
  }
}

/// A password, with an eye to look at it.
class NpPasswordField extends StatefulWidget {
  const NpPasswordField({
    super.key,
    this.label = 'Password',
    required this.controller,
    this.focusNode,
    this.helper,
    this.problem,
    this.action,
    this.isNew = false,
    this.onChanged,
    this.onSubmitted,
  });

  final String label;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final String? helper;
  final String? problem;
  final TextInputAction? action;

  /// Being chosen now: the phone may suggest one.
  final bool isNew;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<NpPasswordField> createState() => _NpPasswordFieldState();
}

class _NpPasswordFieldState extends State<NpPasswordField> {
  bool _seen = false;

  @override
  Widget build(BuildContext context) => NpTextField(
    label: widget.label,
    controller: widget.controller,
    focusNode: widget.focusNode,
    helper: widget.helper,
    problem: widget.problem,
    action: widget.action,
    autofill: [
      widget.isNew ? AutofillHints.newPassword : AutofillHints.password,
    ],
    corrects: false,
    obscure: !_seen,
    onChanged: widget.onChanged,
    onSubmitted: widget.onSubmitted,
    trailing: IconButton(
      icon: Icon(
        _seen ? Icons.visibility_off_outlined : Icons.visibility_outlined,
      ),
      tooltip: _seen ? 'Hide the password' : 'Show the password',
      color: NpStyle.of(context).textMuted,
      onPressed: () => setState(() => _seen = !_seen),
    ),
  );
}
