import 'package:flutter/material.dart';

/// Categories of Philippine national holidays supported for themed in-app logo styling.
enum PhilippineHolidayType {
  newYearsDay,
  chineseNewYear,
  edsaRevolution,
  holyWeek,
  arawNgKagitingan,
  laborDay,
  independenceDay,
  ninoyAquinoDay,
  nationalHeroesDay,
  undas,
  bonifacioDay,
  immaculateConception,
  christmas,
  rizalDay,
  newYearsEve,
  eidulFitr,
  eidulAdha,
}

/// Metadata and visual accent palette for an active Philippine holiday.
class PhilippineHoliday {
  final PhilippineHolidayType type;
  final String key;
  final String name;
  final String greeting;
  final String categoryLabel;
  final Color primaryAccent;
  final Color secondaryAccent;
  final IconData badgeIcon;

  const PhilippineHoliday({
    required this.type,
    required this.key,
    required this.name,
    required this.greeting,
    required this.categoryLabel,
    required this.primaryAccent,
    required this.secondaryAccent,
    required this.badgeIcon,
  });
}

/// Offline resolver for Philippine national holidays (regular, special non-working,
/// and movable lunar/Gregorian holidays) used to theme the in-app logo.
class PhilippineHolidayService {
  PhilippineHolidayService._();

  /// Optional override for testing or previewing a specific date's holiday theme.
  static DateTime? debugDateOverride;

  /// Lookup table for Chinese New Year dates (2025–2035).
  static const Map<int, (int, int)> _chineseNewYearDates = {
    2025: (1, 29),
    2026: (2, 17),
    2027: (2, 6),
    2028: (1, 26),
    2029: (2, 13),
    2030: (2, 3),
    2031: (1, 23),
    2032: (2, 11),
    2033: (1, 31),
    2034: (2, 19),
    2035: (2, 8),
  };

  /// Lookup table for Eid'l Fitr dates (2025–2035, approximate/proclaimed PH dates).
  static const Map<int, (int, int)> _eidulFitrDates = {
    2025: (3, 31),
    2026: (3, 20),
    2027: (3, 10),
    2028: (2, 27),
    2029: (2, 15),
    2030: (2, 5),
    2031: (1, 25),
    2032: (1, 14),
    2033: (1, 3),
    2034: (12, 12),
    2035: (12, 2),
  };

  /// Lookup table for Eid'l Adha dates (2025–2035, approximate/proclaimed PH dates).
  static const Map<int, (int, int)> _eidulAdhaDates = {
    2025: (6, 7),
    2026: (5, 27),
    2027: (5, 17),
    2028: (5, 5),
    2029: (4, 24),
    2030: (4, 14),
    2031: (4, 3),
    2032: (3, 22),
    2033: (3, 12),
    2034: (3, 1),
    2035: (2, 18),
  };

  /// Returns the active [PhilippineHoliday] for [date] (defaults to local `DateTime.now()`),
  /// or `null` if today is a regular non-holiday day.
  static PhilippineHoliday? getHolidayForDate([DateTime? date]) {
    final target = date ?? debugDateOverride ?? DateTime.now();
    final y = target.year;
    final m = target.month;
    final d = target.day;

    // 1. Fixed-date holidays & seasonal windows
    if (m == 1 && d == 1) {
      return const PhilippineHoliday(
        type: PhilippineHolidayType.newYearsDay,
        key: 'new_years_day',
        name: "New Year's Day",
        greeting: 'Manigong Bagong Taon!',
        categoryLabel: 'Regular Holiday',
        primaryAccent: Color(0xFFF59E0B),
        secondaryAccent: Color(0xFFEF4444),
        badgeIcon: Icons.celebration_rounded,
      );
    }

    if (m == 2 && d == 25) {
      return const PhilippineHoliday(
        type: PhilippineHolidayType.edsaRevolution,
        key: 'edsa_revolution',
        name: 'EDSA People Power Anniversary',
        greeting: 'Remembering EDSA People Power',
        categoryLabel: 'Special Working Day',
        primaryAccent: Color(0xFF0038A8),
        secondaryAccent: Color(0xFFFCD116),
        badgeIcon: Icons.flag_rounded,
      );
    }

    if (m == 4 && d == 9) {
      return const PhilippineHoliday(
        type: PhilippineHolidayType.arawNgKagitingan,
        key: 'araw_ng_kagitingan',
        name: 'Araw ng Kagitingan',
        greeting: 'Honoring Filipino Valor',
        categoryLabel: 'Regular Holiday',
        primaryAccent: Color(0xFFCE1126),
        secondaryAccent: Color(0xFF0038A8),
        badgeIcon: Icons.military_tech_rounded,
      );
    }

    if (m == 5 && d == 1) {
      return const PhilippineHoliday(
        type: PhilippineHolidayType.laborDay,
        key: 'labor_day',
        name: 'Labor Day',
        greeting: 'Happy Labor Day!',
        categoryLabel: 'Regular Holiday',
        primaryAccent: Color(0xFFD97706),
        secondaryAccent: Color(0xFF1D7D38),
        badgeIcon: Icons.handyman_rounded,
      );
    }

    if (m == 6 && d == 12) {
      return const PhilippineHoliday(
        type: PhilippineHolidayType.independenceDay,
        key: 'independence_day',
        name: 'Philippine Independence Day',
        greeting: 'Maligayang Araw ng Kalayaan!',
        categoryLabel: 'Regular Holiday',
        primaryAccent: Color(0xFF0038A8),
        secondaryAccent: Color(0xFFCE1126),
        badgeIcon: Icons.flag_rounded,
      );
    }

    if (m == 8 && d == 21) {
      return const PhilippineHoliday(
        type: PhilippineHolidayType.ninoyAquinoDay,
        key: 'ninoy_aquino_day',
        name: 'Ninoy Aquino Day',
        greeting: 'Remembering Ninoy Aquino Day',
        categoryLabel: 'Special Non-Working Day',
        primaryAccent: Color(0xFFEAB308),
        secondaryAccent: Color(0xFF0038A8),
        badgeIcon: Icons.flag_rounded,
      );
    }

    if (m == 11 && (d == 1 || d == 2)) {
      return PhilippineHoliday(
        type: PhilippineHolidayType.undas,
        key: 'undas',
        name: d == 1 ? "All Saints' Day" : "All Souls' Day",
        greeting: 'Remembering Our Loved Ones',
        categoryLabel: 'Special Non-Working Day',
        primaryAccent: const Color(0xFFF59E0B),
        secondaryAccent: const Color(0xFF7C3AED),
        badgeIcon: Icons.local_fire_department_rounded,
      );
    }

    if (m == 11 && d == 30) {
      return const PhilippineHoliday(
        type: PhilippineHolidayType.bonifacioDay,
        key: 'bonifacio_day',
        name: 'Bonifacio Day',
        greeting: 'Honoring Andres Bonifacio',
        categoryLabel: 'Regular Holiday',
        primaryAccent: Color(0xFFCE1126),
        secondaryAccent: Color(0xFFFCD116),
        badgeIcon: Icons.flag_rounded,
      );
    }

    if (m == 12 && d == 8) {
      return const PhilippineHoliday(
        type: PhilippineHolidayType.immaculateConception,
        key: 'immaculate_conception',
        name: 'Feast of the Immaculate Conception',
        greeting: 'Blessed Feast Day',
        categoryLabel: 'Special Non-Working Day',
        primaryAccent: Color(0xFF0284C7),
        secondaryAccent: Color(0xFFFACC15),
        badgeIcon: Icons.auto_awesome_rounded,
      );
    }

    // Christmas season window: Simbang Gabi (Dec 16) through Christmas Day (Dec 25)
    if (m == 12 && d >= 16 && d <= 25) {
      return PhilippineHoliday(
        type: PhilippineHolidayType.christmas,
        key: 'christmas',
        name: d == 24
            ? 'Christmas Eve'
            : d == 25
                ? 'Christmas Day'
                : 'Christmas Season',
        greeting: 'Maligayang Pasko!',
        categoryLabel: d == 25
            ? 'Regular Holiday'
            : d == 24
                ? 'Special Non-Working Day'
                : 'Holiday Season',
        primaryAccent: const Color(0xFFDC2626),
        secondaryAccent: const Color(0xFF16A34A),
        badgeIcon: Icons.ac_unit_rounded,
      );
    }

    if (m == 12 && d == 30) {
      return const PhilippineHoliday(
        type: PhilippineHolidayType.rizalDay,
        key: 'rizal_day',
        name: 'Rizal Day',
        greeting: 'Honoring Dr. Jose Rizal',
        categoryLabel: 'Regular Holiday',
        primaryAccent: Color(0xFF0038A8),
        secondaryAccent: Color(0xFFCE1126),
        badgeIcon: Icons.menu_book_rounded,
      );
    }

    if (m == 12 && d == 31) {
      return const PhilippineHoliday(
        type: PhilippineHolidayType.newYearsEve,
        key: 'new_years_eve',
        name: "New Year's Eve",
        greeting: 'Happy New Year’s Eve!',
        categoryLabel: 'Special Non-Working Day',
        primaryAccent: Color(0xFFF59E0B),
        secondaryAccent: Color(0xFF8B5CF6),
        badgeIcon: Icons.celebration_rounded,
      );
    }

    // 2. Computed movable holidays
    // National Heroes Day: last Monday of August
    if (m == 8 && _isLastMondayOfAugust(y, m, d)) {
      return const PhilippineHoliday(
        type: PhilippineHolidayType.nationalHeroesDay,
        key: 'national_heroes_day',
        name: 'National Heroes Day',
        greeting: 'Saluting Our National Heroes',
        categoryLabel: 'Regular Holiday',
        primaryAccent: Color(0xFF0038A8),
        secondaryAccent: Color(0xFFFCD116),
        badgeIcon: Icons.shield_rounded,
      );
    }

    // Holy Week: Maundy Thursday (-3), Good Friday (-2), Black Saturday (-1) before Easter
    final easter = _computeGregorianEaster(y);
    final normalized = DateTime(y, m, d);
    final diffDays = normalized.difference(easter).inDays;
    if (diffDays >= -3 && diffDays <= -1) {
      final label = diffDays == -3
          ? 'Maundy Thursday'
          : diffDays == -2
              ? 'Good Friday'
              : 'Black Saturday';
      return PhilippineHoliday(
        type: PhilippineHolidayType.holyWeek,
        key: 'holy_week',
        name: label,
        greeting: 'Blessed Holy Week',
        categoryLabel: diffDays == -1
            ? 'Special Non-Working Day'
            : 'Regular Holiday',
        primaryAccent: const Color(0xFF6D28D9),
        secondaryAccent: const Color(0xFFA855F7),
        badgeIcon: Icons.church_rounded,
      );
    }

    // 3. Lunar / Islamic lookup holidays
    final cny = _chineseNewYearDates[y];
    if (cny != null && cny.$1 == m && cny.$2 == d) {
      return const PhilippineHoliday(
        type: PhilippineHolidayType.chineseNewYear,
        key: 'chinese_new_year',
        name: 'Chinese New Year',
        greeting: 'Kung Hei Fat Choi!',
        categoryLabel: 'Special Non-Working Day',
        primaryAccent: Color(0xFFDC2626),
        secondaryAccent: Color(0xFFF59E0B),
        badgeIcon: Icons.brightness_7_rounded,
      );
    }

    final fitr = _eidulFitrDates[y];
    if (fitr != null && fitr.$1 == m && fitr.$2 == d) {
      return const PhilippineHoliday(
        type: PhilippineHolidayType.eidulFitr,
        key: 'eidul_fitr',
        name: "Eid'l Fitr",
        greeting: 'Eid Mubarak!',
        categoryLabel: 'Regular Holiday',
        primaryAccent: Color(0xFF059669),
        secondaryAccent: Color(0xFFFBBF24),
        badgeIcon: Icons.nights_stay_rounded,
      );
    }

    final adha = _eidulAdhaDates[y];
    if (adha != null && adha.$1 == m && adha.$2 == d) {
      return const PhilippineHoliday(
        type: PhilippineHolidayType.eidulAdha,
        key: 'eidul_adha',
        name: "Eid'l Adha",
        greeting: 'Eid Mubarak!',
        categoryLabel: 'Regular Holiday',
        primaryAccent: Color(0xFF059669),
        secondaryAccent: Color(0xFFFBBF24),
        badgeIcon: Icons.nights_stay_rounded,
      );
    }

    return null;
  }

  static bool _isLastMondayOfAugust(int year, int month, int day) {
    if (month != 8) return false;
    final date = DateTime(year, month, day);
    return date.weekday == DateTime.monday && day + 7 > 31;
  }

  /// Anonymous Gregorian Easter algorithm (valid for all Gregorian years).
  static DateTime _computeGregorianEaster(int year) {
    final a = year % 19;
    final b = year ~/ 100;
    final c = year % 100;
    final d = b ~/ 4;
    final e = b % 4;
    final f = (b + 8) ~/ 25;
    final g = (b - f + 1) ~/ 3;
    final h = (19 * a + b - d - g + 15) % 30;
    final i = c ~/ 4;
    final k = c % 4;
    final l = (32 + 2 * e + 2 * i - h - k) % 7;
    final m = (a + 11 * h + 22 * l) ~/ 451;
    final month = (h + l - 7 * m + 114) ~/ 31;
    final day = ((h + l - 7 * m + 114) % 31) + 1;
    return DateTime(year, month, day);
  }
}
