import 'package:flutter_test/flutter_test.dart';
import 'package:shared_goods/features/groups/invite_links.dart';

void main() {
  group('buildInviteLink', () {
    test('собирает canonical-ссылку вида sharedgoods://join/КОД', () {
      expect(buildInviteLink('AB3C-D9F2'), 'sharedgoods://join/AB3C-D9F2');
    });

    test('round-trip: parse читает то, что собрал build', () {
      final code = 'AB3C-D9F2';
      expect(parseInviteCode(Uri.parse(buildInviteLink(code))), code);
    });
  });

  group('parseInviteCode', () {
    test('обычная ссылка-приглашение', () {
      expect(parseInviteCode(Uri.parse('sharedgoods://join/AB3C-D9F2')),
          'AB3C-D9F2');
    });

    test('регистр кода сохраняется (вход по коду регистронезависимый)',
        () {
      // Мессенджеры/браузеры иногда печатают ссылку в нижнем регистре.
      expect(parseInviteCode(Uri.parse('sharedgoods://join/ab3c-d9f2')),
          'ab3c-d9f2');
    });

    test('терпим к приклеенной точке в конце (мессенджеры)', () {
      expect(parseInviteCode(Uri.parse('sharedgoods://join/AB3C-D9F2.')),
          'AB3C-D9F2');
    });

    test('ссылка без кода игнорируется', () {
      expect(parseInviteCode(Uri.parse('sharedgoods://join')), isNull);
      expect(parseInviteCode(Uri.parse('sharedgoods://join/')), isNull);
    });

    test('чужая схема игнорируется', () {
      expect(
          parseInviteCode(Uri.parse('https://example.com/join/AB3C-D9F2')),
          isNull);
      expect(
          parseInviteCode(Uri.parse('mailto:AB3C-D9F2@example.com')), isNull);
    });

    test('чужой host игнорируется', () {
      expect(parseInviteCode(Uri.parse('sharedgoods://other/AB3C-D9F2')),
          isNull);
    });

    test('сегмент без символов кода игнорируется', () {
      expect(parseInviteCode(Uri.parse('sharedgoods://join/!!!')), isNull);
    });
  });
}
