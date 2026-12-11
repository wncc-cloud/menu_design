import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/constants/app_constants.dart';
import '../models/menu_snapshot_model.dart';
import '../models/sold_out.dart';

class MenuRepository {
  final FirebaseFirestore _firestore;

  const MenuRepository(this._firestore);

  // Single document read — no realtime listener. Keeps Firestore reads minimal.
  // Fix plan step 12: plus the live sold-out list (`menu/availability`), read at the same time and merged in.
  Future<MenuSnapshotModel?> fetchMenu() async {
    final menuCol = _firestore.collection(AppConstants.menuCollection);
    final results = await Future.wait([
      menuCol.doc(AppConstants.menuCurrentDocId).get(),
      menuCol.doc(availabilityDocId).get(),
    ]);
    final doc = results[0];
    if (!doc.exists) return null;
    return MenuSnapshotModel.fromJson(withSoldOut(doc.data()!, soldOutIdsFrom(results[1].data())));
  }
}
