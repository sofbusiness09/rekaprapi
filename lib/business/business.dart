import 'package:rekap_rapi/l10n/l10n.dart';

/// Jenis pembukuan: usaha (fitur lengkap termasuk penjualan) atau pribadi.
enum BusinessKind {
  business,
  personal;

  static BusinessKind parse(String? v) =>
      v == 'personal' ? BusinessKind.personal : BusinessKind.business;

  String get apiValue => name;
  String get label => this == personal ? tr('Pribadi') : tr('Usaha');
}

class Business {
  const Business({
    required this.id,
    required this.name,
    required this.role,
    this.kind = BusinessKind.business,
    this.photoUrl,
    this.currency = 'IDR',
  });

  final String id;
  final String name;

  /// 'owner' | 'admin' | 'staff'
  final String role;
  final BusinessKind kind;

  /// Alamat foto profil pembukuan; null bila memakai inisial.
  final String? photoUrl;

  /// Kode mata uang pembukuan (ISO 4217), mis. IDR atau AED.
  final String currency;

  bool get canManage => role == 'owner' || role == 'admin';

  /// Pembukuan pribadi: tanpa penjualan, harga modal, dan keuntungan.
  bool get isPersonal => kind == BusinessKind.personal;

  /// Nama uang yang masuk: Pembukuan Usaha menyebutnya Penjualan, Pribadi Pemasukan.
  String get incomeLabel => isPersonal ? tr('Pemasukan') : tr('Penjualan');

  /// Modal, keuntungan, dan laba hanya untuk Pemilik dan Admin di Pembukuan Usaha.
  /// (Staf tetap mengisi modal saat mencatat penjualan, tetapi tidak melihat hasilnya.)
  bool get canSeeProfit => canManage && !isPersonal;

  Business copyWith({String? name, String? currency}) => Business(
      id: id,
      name: name ?? this.name,
      role: role,
      kind: kind,
      photoUrl: photoUrl,
      currency: currency ?? this.currency);

  /// Salinan dengan foto diganti; null menghapus foto.
  Business withPhoto(String? url) => Business(
      id: id,
      name: name,
      role: role,
      kind: kind,
      photoUrl: url,
      currency: currency);
}
