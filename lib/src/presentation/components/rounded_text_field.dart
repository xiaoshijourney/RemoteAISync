import 'package:flutter/material.dart';

import '../shad_theme.dart';

class RoundedTextField extends StatelessWidget {
  const RoundedTextField({
    super.key,
    this.controller,
    this.focusNode,
    this.enabled = true,
    this.obscureText = false,
    this.autofocus = false,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.readOnly = false,
    this.keyboardType,
    this.textInputAction,
    this.minLines = 1,
    this.maxLines = 1,
    this.maxLength,
    this.minHeight,
    this.hintText,
    this.hintMaxLines = 1,
    this.labelText,
    this.prefixIcon,
    this.suffixIcon,
    this.onChanged,
    this.onSubmitted,
    this.onEditingComplete,
    this.textCapitalization = TextCapitalization.none,
    this.textAlignVertical,
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final bool enabled;
  final bool obscureText;
  final bool autofocus;
  final bool autocorrect;
  final bool enableSuggestions;
  final bool readOnly;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final int minLines;
  final int? maxLines;
  final int? maxLength;
  final double? minHeight;
  final String? hintText;
  final int? hintMaxLines;
  final String? labelText;
  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onEditingComplete;
  final TextCapitalization textCapitalization;
  final TextAlignVertical? textAlignVertical;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(clientCornerRadius(context, 12));
    final theme = Theme.of(context);
    final decoration = InputDecoration(
      hintText: hintText,
      hintMaxLines: hintMaxLines,
      labelText: labelText,
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
      isDense: true,
      filled: true,
      fillColor: theme.colorScheme.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      constraints: minHeight == null
          ? null
          : BoxConstraints(minHeight: minHeight!),
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: shadLine),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: shadLine),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: shadPrimary, width: 1.4),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: shadError),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: shadError, width: 1.4),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: shadLine),
      ),
    );
    return TextField(
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      enabled: enabled,
      obscureText: obscureText,
      readOnly: readOnly,
      autocorrect: autocorrect,
      enableSuggestions: enableSuggestions,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      minLines: minLines,
      maxLines: maxLines,
      maxLength: maxLength,
      textCapitalization: textCapitalization,
      textAlignVertical: textAlignVertical ?? TextAlignVertical.center,
      decoration: decoration,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      onEditingComplete: onEditingComplete,
    );
  }
}

class RoundedTextFormField extends StatelessWidget {
  const RoundedTextFormField({
    super.key,
    required this.controller,
    required this.labelText,
    required this.validator,
    this.keyboardType,
    this.obscureText = false,
    this.autofocus = false,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.readOnly = false,
    this.hintText,
    this.hintMaxLines = 1,
    this.textInputAction,
    this.maxLength,
    this.onChanged,
    this.onSubmitted,
    this.prefixIcon,
    this.suffixIcon,
  });

  final TextEditingController controller;
  final String labelText;
  final String? Function(String value) validator;
  final TextInputType? keyboardType;
  final bool obscureText;
  final bool autofocus;
  final bool autocorrect;
  final bool enableSuggestions;
  final bool readOnly;
  final String? hintText;
  final int? hintMaxLines;
  final TextInputAction? textInputAction;
  final int? maxLength;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Widget? prefixIcon;
  final Widget? suffixIcon;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(clientCornerRadius(context, 12));
    final theme = Theme.of(context);
    InputBorder border(Color color, [double width = 1]) => OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: color, width: width),
    );
    return TextFormField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      obscureText: obscureText,
      readOnly: readOnly,
      autocorrect: autocorrect,
      enableSuggestions: enableSuggestions,
      maxLength: maxLength,
      textAlignVertical: TextAlignVertical.center,
      decoration: InputDecoration(
        labelText: labelText,
        hintText: hintText,
        hintMaxLines: hintMaxLines,
        prefixIcon: prefixIcon,
        suffixIcon: suffixIcon,
        isDense: true,
        filled: true,
        fillColor: theme.colorScheme.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 11,
        ),
        border: border(shadLine),
        enabledBorder: border(shadLine),
        focusedBorder: border(shadPrimary, 1.4),
        errorBorder: border(shadError),
        focusedErrorBorder: border(shadError, 1.4),
      ),
      validator: (value) => validator(value ?? ''),
      onChanged: onChanged,
      onFieldSubmitted: onSubmitted,
    );
  }
}
