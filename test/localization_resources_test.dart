import 'dart:convert';
import 'dart:io';
import 'package:bplayer/core/messages.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'every English resource has a Chinese translation and matching placeholders',
    () {
      final english =
          jsonDecode(File('lib/l10n/app_en.arb').readAsStringSync())
              as Map<String, dynamic>;
      final chinese =
          jsonDecode(File('lib/l10n/app_zh.arb').readAsStringSync())
              as Map<String, dynamic>;
      final keys = english.keys.where((key) => !key.startsWith('@')).toSet();
      expect(chinese.keys.where((key) => !key.startsWith('@')).toSet(), keys);
      for (final key in keys) {
        expect(chinese[key], isNotEmpty, reason: key);
        final metadata = english['@$key'] as Map<String, dynamic>?;
        final placeholders =
            metadata?['placeholders'] as Map<String, dynamic>? ?? {};
        for (final name in placeholders.keys) {
          expect(
            chinese[key],
            matches(RegExp('\\{${RegExp.escape(name)}[,}]')),
            reason: '$key/$name',
          );
        }
      }
    },
  );

  testWidgets(
    'stable domain identities resolve through generated resources in both languages',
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
        for (final key in MessageKey.values) {
          final message = AppMessage(key, arguments: const {'code': '-999'});
          final text = context.message(message);
          expect(
            text,
            locale == 'en'
                ? message.message
                : matches(RegExp(r'[\u3400-\u9fff]')),
            reason: key.name,
          );
        }
        expect(context.l10n.minutes(1), locale == 'en' ? '1 minute' : '1 分钟');
        expect(context.l10n.minutes(2), locale == 'en' ? '2 minutes' : '2 分钟');
        expect(context.l10n.speedValue(1.25), '1.25×');
        expect(
          context.l10n.downloadStatus(context.l10n.ready, 1.25),
          contains('1.3 MB'),
        );
        expect(
          context.l10n.sleepUntil(DateTime(2026, 9, 20, 19, 30)),
          contains('30'),
        );
      }
    },
  );
}
