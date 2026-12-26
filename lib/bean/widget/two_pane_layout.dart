import 'package:flutter/material.dart';

/// List-detail layout for panes that [fits] accepts.
class TwoPaneLayout extends StatelessWidget {
  const TwoPaneLayout({super.key, required this.leading, required this.detail});

  final Widget leading;
  final Widget detail;

  static bool fits(BoxConstraints constraints) => constraints.maxWidth >= 720;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: LayoutBuilder(
          builder: (context, constraints) => Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: (constraints.maxWidth * 0.42).clamp(320, 420),
                child: leading,
              ),
              Expanded(child: detail),
            ],
          ),
        ),
      );
}
