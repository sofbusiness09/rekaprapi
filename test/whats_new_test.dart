import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rekap_rapi/business/business.dart';
import 'package:rekap_rapi/common/floating_nav_bar.dart';
import 'package:rekap_rapi/update/whats_new.dart';

void main() {
  testWidgets('tur fitur baru: Berikutnya sampai Mulai, Lewati menutup',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
            onPressed: () => showWhatsNew(context), child: const Text('buka')),
      ),
    ));
    await tester.tap(find.text('buka'));
    await tester.pumpAndSettle();
    expect(find.text('Lewati'), findsOneWidget);
    for (var i = 0; i < whatsNewPages().length - 1; i++) {
      await tester.tap(find.text('Berikutnya'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Mulai'), findsOneWidget);
    await tester.tap(find.text('Mulai'));
    await tester.pumpAndSettle();
    expect(find.text('Lewati'), findsNothing);

    await tester.tap(find.text('buka'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lewati'));
    await tester.pumpAndSettle();
    expect(find.text('Lewati'), findsNothing);
  });

  testWidgets('tekan lama tab memanggil onLongPress dengan indeksnya',
      (tester) async {
    int? pressed;
    int? tapped;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        bottomNavigationBar: FloatingNavBar(
          items: const [
            FloatingNavItem(Icons.home_outlined, Icons.home, 'Satu'),
            FloatingNavItem(Icons.person_outline, Icons.person, 'Akun'),
          ],
          selectedIndex: 0,
          onSelected: (i) => tapped = i,
          onLongPress: (i) => pressed = i,
        ),
      ),
    ));
    await tester.longPress(find.text('Akun'));
    expect(pressed, 1);
    await tester.tap(find.text('Akun'));
    expect(tapped, 1);
  });

  test('nama uang masuk: Penjualan di Usaha, Pemasukan di Pribadi', () {
    Business b(BusinessKind k) =>
        Business(id: 'x', name: 'N', role: 'owner', kind: k);
    expect(b(BusinessKind.business).incomeLabel, 'Penjualan');
    expect(b(BusinessKind.personal).incomeLabel, 'Pemasukan');
  });
}
