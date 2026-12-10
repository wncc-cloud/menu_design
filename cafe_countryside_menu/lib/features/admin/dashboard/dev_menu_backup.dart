/// DEV project only: turns a `menu-backup-DATE.json` file (the dashboard's
/// Export Menu JSON) into a draft, so the DEV menu can be filled from a copy of
/// the live one. Pure: no web or database code here.
library;

import 'dart:convert';

import '../../menu/models/item_model.dart';
import '../../menu/models/section_model.dart';
import '../../shared/models/draft_data.dart';
import '../../shared/models/draft_item_model.dart';
import '../../shared/models/draft_section_model.dart';

/// Throws [FormatException] when [text] is not a menu backup with at least one section and item.
DraftData draftFromMenuBackup(String text, {required String adminUid, required DateTime now}) {
  final json = jsonDecode(text);
  if (json is! Map<String, dynamic> || json['sections'] is! List || json['items'] is! List) {
    throw const FormatException('This is not a menu backup file.');
  }
  final sections = [
    for (final s in json['sections'] as List) SectionModel.fromJson(s as Map<String, dynamic>),
  ];
  final items = [
    for (final i in json['items'] as List) ItemModel.fromJson(i as Map<String, dynamic>),
  ];
  if (sections.isEmpty || items.isEmpty) throw const FormatException('The backup has no menu in it.');
  return DraftData(
    sections: [
      for (final s in sections)
        DraftSectionModel(
            id: s.id,
            name: s.name,
            icon: '',
            sortOrder: s.sortOrder,
            active: true,
            businessId: 'default',
            createdAt: now,
            updatedAt: now),
    ],
    items: [
      for (final i in items)
        DraftItemModel(
            id: i.id,
            sectionId: i.sectionId,
            name: i.name,
            price: i.price,
            description: i.description,
            ingredients: i.ingredients,
            imageUrl: '',
            cloudinaryPublicId: i.cloudinaryPublicId,
            isVeg: i.isVeg,
            isBestseller: i.isBestseller,
            available: i.available,
            availableFrom: i.availableFrom,
            availableTill: i.availableTill,
            // Billing sends only these to the Kitchen screen: it must survive the copy.
            requiresKitchen: i.requiresKitchen,
            noteAllowed: i.noteAllowed,
            isChefSpecial: i.isChefSpecial,
            chefOnly: i.chefOnly,
            sortOrder: i.sortOrder,
            businessId: 'default',
            createdAt: now,
            updatedAt: now),
    ],
    draftUpdatedAt: now,
    updatedBy: adminUid,
  );
}
