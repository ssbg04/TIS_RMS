import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/utils/philippine_holiday_service.dart';

void main() {
  group('PhilippineHolidayService', () {
    test('returns null on regular non-holiday dates', () {
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 3, 10)),
        isNull,
      );
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 12, 6)),
        isNull,
      );
    });

    test('detects fixed Philippine holidays', () {
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 1, 1))?.type,
        PhilippineHolidayType.newYearsDay,
      );
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 2, 25))?.type,
        PhilippineHolidayType.edsaRevolution,
      );
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 4, 9))?.type,
        PhilippineHolidayType.arawNgKagitingan,
      );
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 5, 1))?.type,
        PhilippineHolidayType.laborDay,
      );
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 6, 12))?.type,
        PhilippineHolidayType.independenceDay,
      );
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 8, 21))?.type,
        PhilippineHolidayType.ninoyAquinoDay,
      );
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 11, 1))?.type,
        PhilippineHolidayType.undas,
      );
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 11, 2))?.type,
        PhilippineHolidayType.undas,
      );
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 11, 30))?.type,
        PhilippineHolidayType.bonifacioDay,
      );
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 12, 8))?.type,
        PhilippineHolidayType.immaculateConception,
      );
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 12, 30))?.type,
        PhilippineHolidayType.rizalDay,
      );
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 12, 31))?.type,
        PhilippineHolidayType.newYearsEve,
      );
    });

    test('detects Christmas season window Dec 16-25', () {
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 12, 16))?.type,
        PhilippineHolidayType.christmas,
      );
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 12, 24))?.name,
        'Christmas Eve',
      );
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 12, 25))?.name,
        'Christmas Day',
      );
    });

    test('computes Holy Week (2026 Easter is April 5)', () {
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 4, 2))?.name,
        'Maundy Thursday',
      );
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 4, 3))?.name,
        'Good Friday',
      );
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 4, 4))?.name,
        'Black Saturday',
      );
    });

    test('computes National Heroes Day (last Monday of August)', () {
      // In 2026, Aug 31 is Monday
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 8, 31))?.type,
        PhilippineHolidayType.nationalHeroesDay,
      );
      // Aug 24, 2026 is also Monday, but not the last Monday
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 8, 24)),
        isNull,
      );
    });

    test('detects Chinese New Year and Islamic holidays in 2026', () {
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 2, 17))?.type,
        PhilippineHolidayType.chineseNewYear,
      );
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 3, 20))?.type,
        PhilippineHolidayType.eidulFitr,
      );
      expect(
        PhilippineHolidayService.getHolidayForDate(DateTime(2026, 5, 27))?.type,
        PhilippineHolidayType.eidulAdha,
      );
    });
  });
}
