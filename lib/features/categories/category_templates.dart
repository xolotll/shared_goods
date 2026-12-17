import '../../../domain/models/characteristic.dart';
import '../../../domain/models/characteristic_draft.dart';

/// Готовый шаблон категории: имя, эмодзи, набор характеристик с весами.
class CategoryTemplate {
  const CategoryTemplate({
    required this.id,
    required this.name,
    required this.emoji,
    required this.characteristics,
  });

  final String id;
  final String name;
  final String emoji;
  final List<CharacteristicDraft> characteristics;

  bool get isEmptyTemplate => characteristics.isEmpty;
}

CharacteristicDraft _scale5(String name, {double weight = 1}) =>
    CharacteristicDraft(
        name: name, type: CharacteristicType.scale5, scale: 5, weight: weight);

CharacteristicDraft _scale10(String name, {double weight = 1}) =>
    CharacteristicDraft(
        name: name, type: CharacteristicType.scale10, scale: 10, weight: weight);

CharacteristicDraft _yesNo(String name,
        {double weight = 1, int scale = 5}) =>
    CharacteristicDraft(
        name: name,
        type: CharacteristicType.yesNo,
        scale: scale,
        weight: weight);

CharacteristicDraft _info(String name, InfoKind kind) => CharacteristicDraft(
    name: name, type: CharacteristicType.info, infoKind: kind);

/// Каталог шаблонов для быстрого создания категории.
class CategoryTemplates {
  CategoryTemplates._();

  static List<CategoryTemplate> get catalog => [
        CategoryTemplate(
          id: 'tech',
          name: 'Техника',
          emoji: '📱',
          characteristics: [
            _scale5('Соотношение цена/качество', weight: 1.5),
            _scale10('Производительность'),
            _scale5('Качество сборки'),
            _scale5('Автономность'),
            _yesNo('Есть гарантия/сервис', weight: 0.5),
            _info('Цена', InfoKind.price),
            _info('Ссылка на магазин', InfoKind.link),
          ],
        ),
        CategoryTemplate(
          id: 'rent',
          name: 'Квартира / Аренда',
          emoji: '🏠',
          characteristics: [
            _scale5('Расположение', weight: 2),
            _scale5('Состояние ремонта', weight: 1.5),
            _scale5('Шумоизоляция'),
            _yesNo('Мебель в комплекте', weight: 1),
            _info('Площадь, м²', InfoKind.number),
            _info('Цена в месяц', InfoKind.price),
            _info('Ссылка на объявление', InfoKind.link),
          ],
        ),
        CategoryTemplate(
          id: 'clothes',
          name: 'Одежда / Обувь',
          emoji: '👕',
          characteristics: [
            _scale5('Качество материалов', weight: 1.5),
            _scale5('Посадка по фигуре', weight: 1.5),
            _scale5('Соответствует размерной сетке'),
            _yesNo('Не линяет / не растягивается', weight: 0.5),
            _info('Цена', InfoKind.price),
            _info('Ссылка на товар', InfoKind.link),
          ],
        ),
        CategoryTemplate(
          id: 'food',
          name: 'Рестораны / Доставка',
          emoji: '🍕',
          characteristics: [
            _scale10('Вкус', weight: 2),
            _scale5('Порции'),
            _scale5('Скорость (доставка/обслуживание)'),
            _scale5('Соотношение цена/качество', weight: 1.5),
            _yesNo('Есть веган-меню', weight: 0.5),
            _info('Средний чек', InfoKind.price),
            _info('Ссылка на меню', InfoKind.link),
          ],
        ),
        CategoryTemplate(
          id: 'auto',
          name: 'Авто',
          emoji: '🚗',
          characteristics: [
            _scale10('Надёжность', weight: 2),
            _scale10('Комфорт'),
            _scale5('Расход топлива', weight: 1.5),
            _scale5('Стоимость обслуживания', weight: 1.5),
            _yesNo('Безаварийная история', scale: 10),
            _info('Пробег, км', InfoKind.number),
            _info('Цена', InfoKind.price),
            _info('Ссылка на объявление', InfoKind.link),
          ],
        ),
        CategoryTemplate(
          id: 'empty',
          name: 'Своя категория',
          emoji: '✨',
          characteristics: [],
        ),
      ];
}
