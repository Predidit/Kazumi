import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/widget/embedded_native_control_area.dart';
import 'package:kazumi/navigation.dart';
import 'package:kazumi/pages/menu/route_visibility.dart';
import 'package:kazumi/pages/router.dart';
import 'package:material_new_shapes/material_new_shapes.dart';

class ScaffoldMenu extends StatefulWidget {
  const ScaffoldMenu({super.key, required this.location});

  final String location;

  @override
  State<ScaffoldMenu> createState() => _ScaffoldMenu();
}

class _ScaffoldMenu extends State<ScaffoldMenu> with RouteAware {
  final _outletKey = GlobalKey<RouterOutletState>();
  late int _selectedIndex = menu.indexForPath(widget.location);
  DateTime? _lastExitPromptAt;

  /// The shell sits at the bottom of the root stack and stays mounted while
  /// other pages cover it, so it publishes that state for its subtree.
  bool _isCovered = false;

  @override
  void didUpdateWidget(covariant ScaffoldMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.location != widget.location) {
      _selectedIndex = menu.indexForPath(widget.location);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<void>) {
      rootRouteObserver.subscribe(this, route);
    }
  }

  @override
  void dispose() {
    rootRouteObserver.unsubscribe(this);
    super.dispose();
  }

  @override
  void didPushNext() => _setCovered(true);

  @override
  void didPopNext() => _setCovered(false);

  void _setCovered(bool value) {
    if (!mounted || _isCovered == value) {
      return;
    }
    setState(() => _isCovered = value);
  }

  void _selectDestination(int index) {
    _lastExitPromptAt = null;
    if (index == _selectedIndex) {
      return;
    }
    final outlet = _outletKey.currentState;
    if (outlet == null) return;
    outlet.navigate('/tab${menu.getPath(index)}/');
    setState(() => _selectedIndex = index);
  }

  void _handleSystemBack(BuildContext context) {
    if (_outletKey.currentState?.maybePop() ?? false) {
      _lastExitPromptAt = null;
      return;
    }

    if (_selectedIndex != 0) {
      _selectDestination(0);
      return;
    }

    final now = DateTime.now();
    final lastPromptAt = _lastExitPromptAt;
    if (lastPromptAt == null ||
        now.difference(lastPromptAt) > const Duration(seconds: 2)) {
      _lastExitPromptAt = now;
      KazumiDialog.showToast(message: '再按一次退出应用', context: context);
      return;
    }

    _lastExitPromptAt = null;
    SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    return RouteVisibility(
      isCovered: _isCovered,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            _handleSystemBack(context);
          }
        },
        child: OrientationBuilder(
          builder: (context, orientation) {
            return orientation == Orientation.portrait
                ? _bottomMenu(context, _selectedIndex)
                : _sideMenu(context, _selectedIndex);
          },
        ),
      ),
    );
  }

  Widget _outlet(BuildContext context, {BorderRadius? borderRadius}) {
    Widget child = NotificationListener<NavigationNotification>(
      // A non-poppable outlet must not override the shell's PopScope state.
      onNotification: (notification) => !notification.canHandlePop,
      child: RouterOutlet(key: _outletKey),
    );
    if (borderRadius != null) {
      child = ClipRRect(borderRadius: borderRadius, child: child);
    }
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer,
        borderRadius: borderRadius,
      ),
      child: child,
    );
  }

  static const _destinations = [
    (label: '推荐', icon: Icons.home_outlined, selectedIcon: Icons.home),
    (label: '时间表', icon: Icons.timeline_outlined, selectedIcon: Icons.timeline),
    (label: '追番', icon: Icons.favorite_border, selectedIcon: Icons.favorite),
    (label: '我的', icon: Icons.settings_outlined, selectedIcon: Icons.settings),
  ];

  static const _railIndicatorSize = Size(56, 32);
  static const _railIndicatorTop = 4.0;

  Widget _destinationGroup(Axis axis, int selectedIndex) {
    final vertical = axis == Axis.vertical;
    final count = _destinations.length;
    Widget buildGroup(Size size) {
      final radius = size.shortestSide / 2;
      if (radius <= 0) return const SizedBox.shrink();
      final morph = Morph(
        RoundedPolygon.circle(radius: radius),
        RoundedPolygon.rectangle(
          width: size.width,
          height: size.height,
          rounding: CornerRounding(radius: radius),
        ),
      );
      final rtl = !vertical && Directionality.of(context) == TextDirection.rtl;
      final target = rtl ? count - 1 - selectedIndex : selectedIndex;
      return TweenAnimationBuilder<double>(
        tween: Tween(end: target.toDouble()),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 300),
        curve: Curves.easeInOutCubic,
        builder: (context, position, child) {
          return CustomPaint(
            painter: _SelectionPainter(
              axis,
              position,
              Theme.of(context).colorScheme.secondaryContainer,
              morph,
            ),
            child: child,
          );
        },
        child: Semantics(
          role: SemanticsRole.tabBar,
          container: true,
          explicitChildNodes: true,
          child: Flex(
            direction: axis,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < count; i++)
                if (vertical)
                  _destination(i, selectedIndex, vertical: true)
                else
                  Expanded(
                    child: _destination(i, selectedIndex, vertical: false),
                  ),
            ],
          ),
        ),
      );
    }

    if (vertical) return buildGroup(_railIndicatorSize);
    final height =
        40 +
        MediaQuery.textScalerOf(context).scale(12).clamp(16.0, double.infinity);
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) =>
            buildGroup(Size(constraints.maxWidth / count, height)),
      ),
    );
  }

  Widget _capsule(BuildContext context, Widget child) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerHigh,
    borderRadius: BorderRadius.circular(28),
    clipBehavior: Clip.antiAlias,
    child: child,
  );

  Widget _bottomMenu(BuildContext context, int selectedIndex) {
    final safe = MediaQuery.paddingOf(context);
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      extendBody: true,
      body: _outlet(context),
      bottomNavigationBar: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      colors.surface.withValues(alpha: .90),
                      colors.surface.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            minimum: EdgeInsets.fromLTRB(
              safe.left > 0 ? 0 : 12,
              4,
              safe.right > 0 ? 0 : 12,
              safe.bottom > 0 ? 0 : 8,
            ),
            child: _capsule(
              context,
              Padding(
                padding: const EdgeInsets.all(4),
                child: _destinationGroup(Axis.horizontal, selectedIndex),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _destination(int index, int selectedIndex, {required bool vertical}) {
    final destination = _destinations[index];
    final selected = index == selectedIndex;
    final positionLabel = MaterialLocalizations.of(
      context,
    ).tabLabel(tabIndex: index + 1, tabCount: _destinations.length);
    final colors = Theme.of(context).colorScheme;
    final foreground = selected
        ? colors.onSecondaryContainer
        : colors.onSurfaceVariant;
    final icon = Icon(
      selected ? destination.selectedIcon : destination.icon,
      color: foreground,
      size: 24,
    );
    final content = Column(
      mainAxisAlignment: vertical
          ? MainAxisAlignment.start
          : MainAxisAlignment.center,
      children: [
        if (vertical) const SizedBox(height: _railIndicatorTop),
        if (vertical)
          SizedBox.fromSize(
            size: _railIndicatorSize,
            child: Center(child: icon),
          )
        else
          icon,
        const SizedBox(height: 2.0),
        Text(
          destination.label,
          semanticsLabel: '${destination.label}\n$positionLabel',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: vertical && selected ? colors.onSurface : foreground,
          ),
        ),
        if (vertical) const SizedBox(height: 2),
      ],
    );
    void select() => _selectDestination(index);
    return MergeSemantics(
      child: Semantics(
        role: SemanticsRole.tab,
        selected: selected,
        child: Material(
          type: MaterialType.transparency,
          child: vertical
              ? _RailInkResponse(onTap: select, child: content)
              : InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: select,
                  child: content,
                ),
        ),
      ),
    );
  }

  Widget _sideMenu(BuildContext context, int selectedIndex) {
    final safe = MediaQuery.paddingOf(context);
    const borderRadius = BorderRadius.only(
      topLeft: Radius.circular(16),
      bottomLeft: Radius.circular(16),
    );
    return Scaffold(
      body: Row(
        children: [
          EmbeddedNativeControlArea(
            child: SafeArea(
              right: false,
              minimum: EdgeInsets.fromLTRB(
                safe.left > 0 ? 0 : 12,
                safe.top > 0 ? 0 : 12,
                8,
                safe.bottom > 0 ? 0 : 8,
              ),
              child: _capsule(
                context,
                IntrinsicWidth(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Column(
                      children: [
                        FloatingActionButton(
                          elevation: 0,
                          heroTag: null,
                          tooltip: '搜索',
                          onPressed: () => context.pushNamed('/search/'),
                          child: const Icon(Icons.search),
                        ),
                        Expanded(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: SingleChildScrollView(
                              child: _destinationGroup(
                                Axis.vertical,
                                selectedIndex,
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
          Expanded(child: _outlet(context, borderRadius: borderRadius)),
        ],
      ),
    );
  }
}

// Keep the whole destination tappable, with Material rail feedback around the icon.
class _RailInkResponse extends InkResponse {
  const _RailInkResponse({required super.onTap, required super.child})
    : super(
        containedInkWell: true,
        highlightShape: BoxShape.rectangle,
        customBorder: const StadiumBorder(),
      );

  @override
  RectCallback getRectCallback(RenderBox referenceBox) => () {
    const size = _ScaffoldMenu._railIndicatorSize;
    return Offset(
          (referenceBox.size.width - size.width) / 2,
          _ScaffoldMenu._railIndicatorTop,
        ) &
        size;
  };
}

class _SelectionPainter extends CustomPainter {
  const _SelectionPainter(this.axis, this.position, this.color, this.morph);

  final Axis axis;
  final double position;
  final Color color;

  final Morph morph;

  @override
  void paint(Canvas canvas, Size size) {
    final betweenItems = (position - position.round()).abs();
    final count = _ScaffoldMenu._destinations.length;
    final center = axis == Axis.vertical
        ? Offset(
            size.width / 2,
            size.height / count * position +
                _ScaffoldMenu._railIndicatorTop +
                _ScaffoldMenu._railIndicatorSize.height / 2,
          )
        : Offset(size.width / count * (position + .5), size.height / 2);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.drawPath(
      morph.toPath(progress: 1 - .3 * betweenItems),
      Paint()..color = color,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SelectionPainter oldDelegate) =>
      oldDelegate.axis != axis ||
      oldDelegate.position != position ||
      oldDelegate.color != color ||
      oldDelegate.morph != morph;
}
