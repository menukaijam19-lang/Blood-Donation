import 'package:bloodbank/api.dart';
import 'package:bloodbank/forms.dart';
import 'package:bloodbank/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('formats ISO dates', () {
    expect(fmtDate('2026-12-16'), '16 Dec 2026');
    expect(fmtDate(null), '—');
    expect(isoDate(DateTime(2027, 3, 5)), '2027-03-05');
  });

  test('compares app versions', () {
    expect(isNewer('1.1.0', '1.0.0'), isTrue);
    expect(isNewer('1.10.0', '1.9.3'), isTrue);
    expect(isNewer('1.1.0', '1.1.0'), isFalse);
    expect(isNewer('1.0.9', '1.1.0'), isFalse);
    expect(isNewer('2', '1.9.9'), isTrue);
  });

  test('has all 77 districts and finds them', () {
    expect(districts.length, 77);
    expect(districts.toSet().length, 77);
    expect(matchDistricts('kath').first, 'Kathmandu');
    expect(
      matchDistricts('pur'),
      containsAll(['Kanchanpur', 'Lalitpur', 'Udayapur']),
    );
    expect(matchDistricts(''), isEmpty);
  });

  test('share text has the key details', () {
    final t = requestShareText({
      'blood_group': 'O+',
      'units': 2,
      'component': 'Whole blood',
      'patient_name': 'Hari',
      'hospital': 'Bir Hospital',
      'district': 'Kathmandu',
      'urgency': 'Critical',
      'contact_name': 'Sita',
      'contact_phone': '9822222222',
      'needed_by': '2026-12-20',
    });
    expect(t, contains('CRITICAL: O+ blood needed'));
    expect(t, contains('2 units of Whole blood for Hari'));
    expect(t, contains('Sita, 9822222222'));
    expect(t, contains('20 Dec 2026'));
    expect(t, contains(siteUrl));
  });
}
