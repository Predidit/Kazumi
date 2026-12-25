import 'package:flutter/material.dart';
import 'package:kazumi/pages/plugin_editor/plugin_catalog_view.dart';
import 'package:kazumi/plugins/plugins_controller.dart';

class PluginShopPage extends StatelessWidget {
  const PluginShopPage({super.key, required this.controller});
  final PluginsController controller;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: PluginCatalogView(controller: controller),
      );
}
