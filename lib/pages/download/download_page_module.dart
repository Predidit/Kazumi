import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/pages/download/download_detail_page.dart';
import 'package:kazumi/pages/download/download_page.dart';
import 'package:kazumi/pages/download/download_controller.dart';
import 'package:kazumi/pages/route_error_page.dart';

final downloadModule = createModule(
  path: '/download',
  register: (c) {
    c
      ..route(
        '/',
        child: (context, state) => DownloadPage(
          controller: inject<DownloadController>(),
        ),
      )
      ..route(
        '/detail',
        child: (context, state) {
          final recordKey = state.arguments;
          final controller = inject<DownloadController>();
          if (recordKey is! String ||
              controller.getRecordSnapshot(recordKey) == null) {
            return const RouteErrorPage(message: '下载记录不存在，请返回后重试。');
          }
          return DownloadDetailPage(
            recordKey: recordKey,
            controller: controller,
          );
        },
      );
  },
);
