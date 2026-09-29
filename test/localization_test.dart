import 'dart:io';
import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/core/preferences.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/features/player/player_view.dart';
import 'package:bplayer/features/settings/settings_controller.dart';
import 'package:bplayer/infrastructure/demo/demo_catalog.dart';
import 'package:bplayer/infrastructure/persistence/file_preferences.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/app_fixture.dart';

class FailingPreferences implements PreferencesStore {
  @override
  Future<String?> readLanguage() async => null;
  @override
  Future<void> writeLanguage(String languageCode) async {
    throw const FileSystemException('fixture');
  }
}

void main() {
  testWidgets(
    'a restarted application uses its saved language before the first screen',
    (tester) async {
      final directory = Directory(
        '.scratch/locale-restart-${DateTime.now().microsecondsSinceEpoch}',
      );
      final file = File('${directory.path}/language.preference');
      final firstSettings = SettingsController(store: FilePreferences(file));
      final first = fixture(settings: firstSettings);
      await tester.pumpWidget(BPlayerApp(services: first));
      await tester.pumpAndSettle();
      await tester.runAsync(() => firstSettings.setLanguage('zh'));
      await tester.pumpAndSettle();
      expect(find.text('留一点空间，静静聆听。'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(first.close);
      final secondSettings = SettingsController(store: FilePreferences(file));
      await tester.runAsync(secondSettings.load);
      final second = fixture(settings: secondSettings);
      await tester.pumpWidget(BPlayerApp(services: second));
      await tester.pumpAndSettle();
      expect(find.text('留一点空间，静静聆听。'), findsOneWidget);
      expect(find.text('A little space to listen.'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(second.close);
      await tester.runAsync(() => directory.delete(recursive: true));
    },
  );

  test(
    'language persists across restarts and rejects unsupported values',
    () async {
      final directory = Directory(
        '.scratch/language-${DateTime.now().microsecondsSinceEpoch}',
      );
      final file = File('${directory.path}/language.preference');
      addTearDown(() async {
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      final settings = SettingsController(store: FilePreferences(file));
      await settings.load();
      expect(settings.locale, const Locale('en'));
      await settings.setLanguage('zh');
      settings.dispose();
      final restarted = SettingsController(store: FilePreferences(file));
      await restarted.load();
      expect(restarted.locale, const Locale('zh'));
      await restarted.setLanguage('en');
      restarted.dispose();
      final english = SettingsController(store: FilePreferences(file));
      await english.load();
      expect(english.locale, const Locale('en'));
      await expectLater(english.setLanguage('fr'), throwsArgumentError);
      english.dispose();
      await file.writeAsString('unsupported');
      final invalid = SettingsController(store: FilePreferences(file));
      await invalid.load();
      expect(invalid.locale, const Locale('en'));
      invalid.dispose();
      expect(await File('${file.path}.new').exists(), isFalse);
    },
  );

  test(
    'failed preference writes do not pretend the choice was persisted',
    () async {
      final settings = SettingsController(store: FailingPreferences());
      await expectLater(
        settings.setLanguage('zh'),
        throwsA(
          isA<AppFailure>().having(
            (e) => e.presentation.key,
            'key',
            MessageKey.settingsSaveFailed,
          ),
        ),
      );
      expect(settings.locale, const Locale('en'));
      expect(settings.saving, isFalse);
      settings.dispose();
    },
  );

  testWidgets(
    'English defaults on a Chinese host; explicit Chinese localizes Material widgets',
    (tester) async {
      tester.platformDispatcher.localesTestValue = [const Locale('zh', 'CN')];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      final services = fixture();
      await tester.pumpWidget(BPlayerApp(services: services));
      await tester.pumpAndSettle();
      expect(find.text('A little space to listen.'), findsOneWidget);
      final context = tester.element(find.byType(Scaffold).first);
      expect(Localizations.localeOf(context), const Locale('en'));
      expect(MaterialLocalizations.of(context).cancelButtonLabel, 'Cancel');
      await services.settings.setLanguage('zh');
      await tester.pumpAndSettle();
      expect(find.text('留一点空间，静静聆听。'), findsOneWidget);
      final chineseContext = tester.element(find.byType(Scaffold).first);
      expect(Localizations.localeOf(chineseContext), const Locale('zh'));
      expect(MaterialLocalizations.of(chineseContext).cancelButtonLabel, '取消');
      await tester.tap(find.text('新建专辑'));
      await tester.pumpAndSettle();
      expect(find.text('专辑名称'), findsOneWidget);
      expect(find.text('取消'), findsOneWidget);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(
        services.library.albums.singleWhere((a) => !a.isLike).title,
        '未命名专辑',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets('language control changes the entire existing application', (
    tester,
  ) async {
    final services = fixture();
    await tester.pumpWidget(
      BPlayerApp(
        services: services,
        initialDestination: AppDestination.settings,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('简体中文').last);
    await tester.pumpAndSettle();
    expect(services.settings.locale.languageCode, 'zh');
    expect(find.text('让聆听更合心意'), findsOneWidget);
    expect(find.text('书库'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });

  testWidgets(
    'typed messages, plurals, numbers, dates and source metadata have separate presentation',
    (tester) async {
      for (final locale in ['en', 'zh']) {
        late BuildContext context;
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(locale),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Builder(
              builder: (value) {
                context = value;
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        final l10n = context.l10n;
        expect(
          context.message(
            const AppMessage(
              MessageKey.requestRejected,
              arguments: {'code': '-999'},
            ),
          ),
          contains('-999'),
        );
        for (final key in MessageKey.values) {
          final text = context.message(
            AppMessage(key, arguments: const {'code': '-999'}),
          );
          expect(text, isNotEmpty);
          if (locale == 'zh') {
            expect(
              text,
              matches(RegExp(r'[\u3400-\u9fff]')),
              reason: '$key must be translated',
            );
          } else {
            expect(
              text,
              AppMessage(key, arguments: const {'code': '-999'}).message,
              reason: '$key preserves the default-English diagnostic',
            );
          }
        }
        expect(
          l10n.selectedChapters(2),
          locale == 'zh' ? '已选择 2 章' : '2 selected chapters',
        );
        expect(
          l10n.localChapterCount(1),
          locale == 'zh' ? '1 章 · 本地专辑' : '1 chapter · Local album',
        );
        expect(l10n.minutes(1), locale == 'zh' ? '1 分钟' : '1 minute');
        expect(l10n.speedValue(1.25), '1.25×');
        expect(l10n.downloadStatus(l10n.ready, 1.25), contains('1.3 MB'));
        expect(l10n.sleepUntil(DateTime(2026, 9, 20, 19, 30)), contains('30'));
        expect(
          context.failure(StateError('private platform details')),
          l10n.operationFailed,
        );
        const imported = Track(
          id: 'original',
          title: 'Original 标题',
          kind: SourceKind.bilibili,
          source: 'BV1xx411c7mD',
          author: 'Original 作者',
        );
        expect(context.trackTitle(imported), imported.title);
        expect(context.trackAuthor(imported), imported.author);
        expect(
          const AppFailure.localized(MessageKey.networkFailed).message,
          contains('network request failed'),
        );
        expect(
          GlobalMaterialLocalizations.delegate.isSupported(Locale(locale)),
          isTrue,
        );
      }
    },
  );

  for (final locale in ['en', 'zh']) {
    for (final size in [
      const Size(390, 844),
      const Size(360, 800),
      const Size(700, 900),
      const Size(1280, 800),
    ]) {
      testWidgets(
        '$locale screens, errors and controls fit $size at 200% text',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
            tester.platformDispatcher.clearTextScaleFactorTestValue();
          });
          final services = fixture();
          await services.settings.setLanguage(locale);
          for (final destination in AppDestination.values) {
            await tester.pumpWidget(
              BPlayerApp(
                key: ValueKey(destination),
                services: services,
                initialDestination: destination,
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: '$destination empty',
            );
          }
          services.discovery.errorMessage = const AppMessage(
            MessageKey.invalidSource,
          );
          services.session.statusMessage = const AppMessage(
            MessageKey.riskRejected,
          );
          services.downloads.items['failure'] = DownloadItem(
            DemoCatalog.decoderTracks.first,
            DownloadState.failed,
            errorMessage: const AppMessage(MessageKey.transferInterrupted),
            resumable: true,
          );
          for (final destination in [
            AppDestination.discover,
            AppDestination.offline,
            AppDestination.settings,
          ]) {
            await tester.pumpWidget(
              BPlayerApp(
                key: ValueKey(destination),
                services: services,
                initialDestination: destination,
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: '$destination error',
            );
          }
          await services.library.create(
            '中文长标题 · A very long imported English album title',
            DemoCatalog.decoderTracks,
          );
          await services.player.start(DemoCatalog.decoderTracks, 0);
          await tester.pumpWidget(
            BPlayerApp(key: const ValueKey('album'), services: services),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'album');
          await tester.pumpWidget(
            BPlayerApp(
              key: const ValueKey('player'),
              services: services,
              initialDestination: AppDestination.player,
            ),
          );
          await tester.pumpAndSettle();
          final context = tester.element(find.byType(PlayerView));
          final speed = find
              .text(context.l10n.speedLabel(services.player.rate))
              .hitTestable();
          await tester.scrollUntilVisible(
            speed,
            150,
            scrollable: find
                .descendant(
                  of: find.byType(PlayerView),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.tap(speed);
          await tester.pumpAndSettle();
          expect(find.text('1.25×'), findsOneWidget);
          expect(tester.takeException(), isNull, reason: 'speed menu');
          await tester.tap(find.text('1.25×'));
          await tester.pumpAndSettle();
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(services.close);
        },
      );
    }
  }
}
