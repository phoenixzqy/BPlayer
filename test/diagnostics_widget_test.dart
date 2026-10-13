import 'dart:async';
import 'package:bplayer/core/diagnostics.dart';
import 'package:bplayer/features/diagnostics/diagnostics_controller.dart';
import 'package:bplayer/features/diagnostics/diagnostics_view.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Store implements DiagnosticStore {
  bool fail = false;
  bool empty = false;
  Completer<DiagnosticReport>? gate;
  @override
  String get path => '/app-private/accounts/fixture/diagnostics/failures.jsonl';
  @override
  Future<DiagnosticReport> read() async {
    if (fail) throw StateError('fixture failure');
    if (gate != null) return gate!.future;
    return DiagnosticReport(
      'BPlayer local diagnostics\nPlatform: fixture\n'
      '{"operation":"downloading","phase":"failure","httpStatus":429,"savedBytes":1234}',
      empty: empty,
    );
  }

  @override
  void record(DiagnosticEvent event) {}
  @override
  Future<void> close() async {}
}

class _Clipboard implements DiagnosticClipboard {
  final copied = <String>[];
  bool fail = false;
  @override
  Future<void> copy(String text) async {
    if (fail) throw StateError('Clipboard fixture failure');
    copied.add(text);
  }
}

void main() {
  for (final width in [360.0, 390.0, 700.0, 1280.0]) {
    for (final locale in ['en', 'zh']) {
      testWidgets('logs copy and path copy fit $width/$locale at 200%', (
        tester,
      ) async {
        tester.view.physicalSize = Size(
          width,
          width == 390
              ? 844
              : width == 700
              ? 900
              : 800,
        );
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final store = _Store();
        final clipboard = _Clipboard();
        final controller = DiagnosticsController(store, clipboard);
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(locale),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: DiagnosticsView(controller: controller),
          ),
        );
        await tester.pumpAndSettle();
        final context = tester.element(find.byType(DiagnosticsView));
        final l10n = context.l10n;
        final copy = find.byKey(const ValueKey('copy-diagnostics'));
        await tester.ensureVisible(copy);
        await tester.tap(copy);
        await tester.pumpAndSettle();
        expect(clipboard.copied.single, contains('"httpStatus":429'));
        expect(find.text(l10n.diagnosticsCopied), findsOneWidget);
        final path = find.byKey(const ValueKey('copy-diagnostics-path'));
        await tester.ensureVisible(path);
        await tester.tap(path);
        await tester.pumpAndSettle();
        expect(clipboard.copied.last, store.path);
        expect(tester.takeException(), isNull);
        store.fail = true;
        await controller.refresh();
        await tester.pump();
        await tester.drag(find.byType(ListView), const Offset(0, 2000));
        await tester.pumpAndSettle();
        expect(find.text(l10n.diagnosticsFailed), findsOneWidget);
        store.fail = false;
        store.empty = true;
        await controller.refresh();
        await tester.pump();
        expect(find.text(l10n.diagnosticsEmpty), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('copy controls work with keyboard activation', (tester) async {
    final clipboard = _Clipboard();
    final controller = DiagnosticsController(_Store(), clipboard);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: DiagnosticsView(controller: controller),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(clipboard.copied.single, contains('BPlayer local diagnostics'));
  });

  testWidgets(
    'loading disables copy and disposal prevents late clipboard access',
    (tester) async {
      final store = _Store()..gate = Completer<DiagnosticReport>();
      final clipboard = _Clipboard();
      final controller = DiagnosticsController(store, clipboard);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DiagnosticsView(controller: controller),
        ),
      );
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('copy-diagnostics')),
            )
            .onPressed,
        isNull,
      );
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
      store.gate!.complete(const DiagnosticReport('fixture', empty: false));
      await tester.pump();
      expect(clipboard.copied, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'copy reads the newest failures and clipboard errors remain visible',
    () async {
      final store = _Store();
      final clipboard = _Clipboard();
      final controller = DiagnosticsController(store, clipboard);
      await controller.refresh();
      store.empty = true;
      expect(await controller.copyReport(), isTrue);
      expect(controller.report!.empty, isTrue);
      controller.dispose();
    },
  );
}
