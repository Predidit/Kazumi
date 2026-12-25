import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/pages/my/my_controller.dart';
import 'package:kazumi/pages/my/my_page.dart';
import 'package:kazumi/plugins/plugins_controller.dart';

final myModule = createModule(
  path: '/my',
  register: (c) {
    c.route(
      '/',
      transition: TransitionType.none,
      child: (context, state) => MyPage(
        controller: inject<MyController>(),
        pluginsController: inject<PluginsController>(),
      ),
    );
  },
);
