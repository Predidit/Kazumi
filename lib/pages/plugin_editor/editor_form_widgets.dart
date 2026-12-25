import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/connected_button_group.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';

class EditorTextField extends StatelessWidget {
  const EditorTextField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.helper,
    this.maxLines = 1,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final String? helper;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(bottom: helper == null ? 0 : 12),
      child: TextField(
        controller: controller,
        statesController: SplitListRow.statesOf(context),
        minLines: 1,
        maxLines: maxLines,
        autocorrect: false,
        enableSuggestions: false,
        style: maxLines > 1
            ? text.bodyMedium?.copyWith(fontFamily: 'monospace')
            : text.bodyLarge,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint ?? '未填写',
          helperText: helper,
          helperMaxLines: 4,
          filled: false,
          border: InputBorder.none,
          visualDensity: VisualDensity.standard,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          contentPadding:
              EdgeInsets.fromLTRB(16, 12, 16, helper == null ? 12 : 4),
        ),
      ),
    );
  }
}

class EditorSegmentedField<T> extends StatelessWidget {
  const EditorSegmentedField({
    super.key,
    required this.label,
    required this.value,
    required this.segments,
    required this.onChanged,
    this.description,
  });

  final String label;
  final T value;
  final List<ButtonSegment<T>> segments;
  final ValueChanged<T> onChanged;
  final String Function(T value)? description;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text(label,
              style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
          _buildSegments(context),
          if (description != null)
            Text(description!(value),
                style:
                    text.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
        ],
      ),
    );
  }

  Widget _buildSegments(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) {
        final wrap = constraints.maxWidth <
            segments.length * MediaQuery.textScalerOf(context).scale(76);
        final color = Theme.of(context).colorScheme.surfaceContainerHighest;
        if (!wrap) {
          return ConnectedButtonGroup<T>(
            segments: segments,
            selected: value,
            color: color,
            onSelected: onChanged,
          );
        }
        return Wrap(spacing: 4, runSpacing: 4, children: [
          for (final segment in segments)
            ConnectedButtonGroup<T>(
              expanded: false,
              segments: [segment],
              selected: value,
              color: color,
              onSelected: onChanged,
            ),
        ]);
      });
}

class EditorSwitchField extends StatelessWidget {
  const EditorSwitchField({
    super.key,
    required this.title,
    required this.description,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String description;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
        statesController: SplitListRow.statesOf(context),
        title: Text(title),
        subtitle: Text(description),
        value: value,
        onChanged: onChanged,
      );
}
