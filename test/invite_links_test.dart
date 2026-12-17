import 'package:flutter_test/flutter_test.dart';
import 'package:shared_goods/features/groups/invite_links.dart';

void main() {
  group('buildInviteLink', () {
    test('без web-адреса — каноничная ссылка sharedgoods://join/КОД', () {
      expect(buildInviteLink('AB3C-D9F2'), 'sharedgoods://join/AB3C-D9F2');
    });

    test('round-trip: parse читает то, что собрал build', () {
      final code = 'AB3C-D9F2';
      expect(parseInviteCode(Uri.parse(buildInviteLink(code))), code);
    });

    test('с web-адресом — настоящая https-ссылка с ?invite=', () {
      expect(
        buildInviteLink('AB3C-D9F2',
            webBaseUrl: 'https://xolotll.github.io/shared_goods/'),
        'https://xolotll.github.io/shared_goods/?invite=AB3C-D9F2',
      );
    });

    test('пустой web-адрес — откат к кастомной схеме', () {
      expect(buildInviteLink('AB3C-D9F2', webBaseUrl: '  '),
          'sharedgoods://join/AB3C-D9F2');
    });

    test('round-trip https-ссылки', () {
      final link = buildInviteLink('ZZ9Y-X8W7',
          webBaseUrl: 'https://app.example.com/');
      expect(parseInviteCode(Uri.parse(link)), 'ZZ9Y-X8W7');
    });
  });

  group('webInviteLinkOf', () {
    test('заменяет параметры базового адреса (в т.ч. чужой invite)', () {
      expect(
        webInviteLinkOf(
            'https://xolotll.github.io/shared_goods/?invite=OLD&x=1',
            'AB3C-D9F2'),
        'https://xolotll.github.io/shared_goods/?invite=AB3C-D9F2',
      );
    });

    test('дописывает invite к адресу без параметров', () {
      expect(webInviteLinkOf('http://localhost:8080/', 'AB3C-D9F2'),
          'http://localhost:8080/?invite=AB3C-D9F2');
    });
  });

  group('webBaseUrlOf', () {
    test('обрезает параметры и фрагмент', () {
      expect(
        webBaseUrlOf(
            Uri.parse('https://xolotll.github.io/shared_goods/?invite=A#f')),
        'https://xolotll.github.io/shared_goods/',
      );
      expect(webBaseUrlOf(Uri.parse('http://localhost:8080/#/route')),
          'http://localhost:8080/');
    });

    test('адресу без пути достается корень', () {
      expect(webBaseUrlOf(Uri.parse('https://host')), 'https://host/');
    });
  });

  group('parseInviteCode', () {
    test('обычная ссылка-приглашение', () {
      expect(parseInviteCode(Uri.parse('sharedgoods://join/AB3C-D9F2')),
          'AB3C-D9F2');
    });

    test('https-ссылка web-версии: ?invite=КОД', () {
      expect(
        parseInviteCode(Uri.parse(
            'https://xolotll.github.io/shared_goods/?invite=AB3C-D9F2')),
        'AB3C-D9F2',
      );
      expect(parseInviteCode(Uri.parse('http://localhost:8080/?invite=ab3c-d9f2')),
          'ab3c-d9f2');
    });

    test('https-ссылка терпима к приклеенной точке (мессенджеры)', () {
      expect(
        parseInviteCode(Uri.parse(
            'https://xolotll.github.io/shared_goods/?invite=AB3C-D9F2.')),
        'AB3C-D9F2',
      );
    });

    test('https без invite-параметра игнорируется', () {
      expect(
          parseInviteCode(Uri.parse('https://xolotll.github.io/shared_goods/')),
          isNull);
      expect(
          parseInviteCode(Uri.parse('https://example.com/?other=AB3C-D9F2')),
          isNull);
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
      expect(
          parseInviteCode(Uri.parse('https://example.com/?invite=')),
          isNull);
    });

    test('чужая схема/путь без invite игнорируется', () {
      expect(
          parseInviteCode(Uri.parse('https://example.com/join/AB3C-D9F2')),
          isNull);
      expect(
          parseInviteCode(Uri.parse('mailto:AB3C-D9F2@example.com')),
          isNull);
    });

    test('чужой host кастомной схемы игнорируется', () {
      expect(parseInviteCode(Uri.parse('sharedgoods://other/AB3C-D9F2')),
          isNull);
    });

    test('сегмент без символов кода игнорируется', () {
      expect(parseInviteCode(Uri.parse('sharedgoods://join/!!!')), isNull);
      expect(
          parseInviteCode(Uri.parse('https://example.com/?invite=%21%21')),
          isNull);
    });
  });
}
