import 'package:flutter/widgets.dart';

/// A focused `SearchBar` does not reopen a dismissed keyboard on every tap.
void reopenKeyboard() => primaryFocus?.context
    ?.findAncestorStateOfType<EditableTextState>()
    ?.requestKeyboard();
