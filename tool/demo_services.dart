import 'dart:io';

import 'package:bplayer/app/services.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:bplayer/infrastructure/demo/demo_catalog.dart';
import 'package:bplayer/infrastructure/demo/demo_resolver.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<AppServices> createDemoServices({Directory? dataDirectory}) async {
  final directory =
      dataDirectory ??
      Directory(
        p.join((await getApplicationSupportDirectory()).path, 'demo-build'),
      );
  final services = await AppServices.create(
    dataDirectory: directory,
    demoCatalog: DemoCatalog(),
    demoResolver: DemoResolver(Directory(p.join(directory.path, 'demo'))),
    sessionVault: SecureSessionVault(key: 'bplayer.demo.bilibili.session'),
  );
  services.discovery.provider(true);
  return services;
}
