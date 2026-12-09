import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';

class AppPagination extends StatelessWidget {
  final int currentPage;
  final int totalPages;
  final ValueChanged<int> onPageChanged;

  const AppPagination({
    super.key,
    required this.currentPage,
    required this.totalPages,
    required this.onPageChanged,
  });

  List<dynamic> _buildPageList() {
    if (totalPages <= 1) return [];
    if (totalPages <= 7) {
      return List.generate(totalPages, (i) => i + 1);
    }

    final safeCurrent = currentPage.clamp(1, totalPages);
    final pages = <dynamic>[];

    pages.add(1);

    if (safeCurrent <= 3) {
      pages.addAll([2, 3, 4, '...', totalPages]);
    } else if (safeCurrent >= totalPages - 2) {
      pages.addAll([
        '...',
        totalPages - 3,
        totalPages - 2,
        totalPages - 1,
        totalPages,
      ]);
    } else {
      pages.addAll([
        '...',
        safeCurrent - 1,
        safeCurrent,
        safeCurrent + 1,
        '...',
        totalPages,
      ]);
    }

    return pages;
  }

  @override
  Widget build(BuildContext context) {
    if (totalPages <= 1) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isDesktop = MediaQuery.of(context).size.width >= 640;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(vertical: isDesktop ? 12 : 6, horizontal: 16),
      alignment: Alignment.center,
      child: isDesktop
          ? _buildDesktopOption02(context, isDark)
          : _buildMobileOption01(context, isDark),
    );
  }

  // ── DESKTOP: APPLE PILL CHROME ──────────────────────────────────
  Widget _buildDesktopOption02(BuildContext context, bool isDark) {
    final pages = _buildPageList();
    final canPrev = currentPage > 1;
    final canNext = currentPage < totalPages;
    final hairline = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.10);
    final surface = isDark ? const Color(0xFF2C2C2E) : Colors.white;
    final disabledSurface = isDark
        ? Colors.white.withValues(alpha: 0.04)
        : Colors.black.withValues(alpha: 0.03);

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // "Previous" pill button
        Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            onTap: canPrev ? () => onPageChanged(currentPage - 1) : null,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: canPrev ? surface : disabledSurface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: hairline, width: 0.5),
              ),
              child: Text(
                'Previous',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: canPrev
                      ? (isDark ? Colors.white : AppColors.textPrimary)
                      : (isDark ? Colors.white24 : Colors.black26),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),

        // Page number pills
        ...pages.map((p) => _buildPageItem(p, isDark)),

        const SizedBox(width: 8),

        // "Next" pill button
        Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            onTap: canNext ? () => onPageChanged(currentPage + 1) : null,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: canNext ? surface : disabledSurface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: hairline, width: 0.5),
              ),
              child: Text(
                'Next',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: canNext
                      ? (isDark ? Colors.white : AppColors.textPrimary)
                      : (isDark ? Colors.white24 : Colors.black26),
                ),
              ),
            ),
          ),
        ),

        const SizedBox(width: 14),

        // Page Dropdown Selector: "Page [ 1 ▾ ]"
        _buildPageDropdown(context, isDark),
      ],
    );
  }

  // ── MOBILE: OPTION 01 (COMPACT) ──────────────────────────────────
  Widget _buildMobileOption01(BuildContext context, bool isDark) {
    final canPrev = currentPage > 1;
    final canNext = currentPage < totalPages;

    // Compact list of pages (show 3 max around current)
    final safeCurrent = currentPage.clamp(1, totalPages);
    final compactPages = <dynamic>[];
    if (totalPages <= 4) {
      compactPages.addAll(List.generate(totalPages, (i) => i + 1));
    } else {
      if (safeCurrent > 1) compactPages.add(safeCurrent - 1);
      compactPages.add(safeCurrent);
      if (safeCurrent < totalPages) compactPages.add(safeCurrent + 1);
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // « (First)
          _buildNavIconButton(
            icon: Icons.keyboard_double_arrow_left_rounded,
            enabled: canPrev,
            isDark: isDark,
            tooltip: 'First Page',
            onTap: () => onPageChanged(1),
          ),
          const SizedBox(width: 4),

          // ‹ (Prev)
          _buildNavIconButton(
            icon: Icons.chevron_left_rounded,
            enabled: canPrev,
            isDark: isDark,
            tooltip: 'Previous Page',
            onTap: () => onPageChanged(currentPage - 1),
          ),
          const SizedBox(width: 4),

          // Numbers
          ...compactPages.map((p) => _buildPageItem(p, isDark, compact: true)),

          const SizedBox(width: 4),

          // › (Next)
          _buildNavIconButton(
            icon: Icons.chevron_right_rounded,
            enabled: canNext,
            isDark: isDark,
            tooltip: 'Next Page',
            onTap: () => onPageChanged(currentPage + 1),
          ),
          const SizedBox(width: 4),

          // » (Last)
          _buildNavIconButton(
            icon: Icons.keyboard_double_arrow_right_rounded,
            enabled: canNext,
            isDark: isDark,
            tooltip: 'Last Page',
            onTap: () => onPageChanged(totalPages),
          ),

          const SizedBox(width: 10),

          // Compact Page [ X ▾ ]
          _buildPageDropdown(context, isDark, compact: true),
        ],
      ),
    );
  }

  Widget _buildNavIconButton({
    required IconData icon,
    required bool enabled,
    required bool isDark,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    final hairline = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.10);
    final surface = isDark ? const Color(0xFF2C2C2E) : Colors.white;
    final disabledSurface = isDark
        ? Colors.white.withValues(alpha: 0.04)
        : Colors.black.withValues(alpha: 0.03);

    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: enabled ? surface : disabledSurface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: hairline, width: 0.5),
            ),
            child: Icon(
              icon,
              size: 18,
              color: enabled
                  ? (isDark ? AppColors.darkTextPrimary : AppColors.textPrimary)
                  : (isDark ? Colors.white24 : Colors.black26),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPageItem(dynamic p, bool isDark, {bool compact = false}) {
    if (p is int) {
      final isActive = p == currentPage;
      final hairline = isDark
          ? Colors.white.withValues(alpha: 0.12)
          : Colors.black.withValues(alpha: 0.10);
      final surface = isDark ? const Color(0xFF2C2C2E) : Colors.white;
      final activeBg =
          AppColors.primaryGreen.withValues(alpha: isDark ? 0.22 : 0.12);
      final activeBorder =
          AppColors.primaryGreen.withValues(alpha: isDark ? 0.45 : 0.34);
      final activeTextColor =
          isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen;

      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2.5),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            onTap: () => onPageChanged(p),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: compact ? 32 : 34,
              height: compact ? 32 : 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isActive ? activeBg : surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isActive ? activeBorder : hairline,
                  width: 0.5,
                ),
              ),
              child: Text(
                '$p',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                  color: isActive
                      ? activeTextColor
                      : (isDark ? Colors.white : AppColors.textPrimary),
                ),
              ),
            ),
          ),
        ),
      );
    } else {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          '...',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: isDark
                ? AppColors.darkTextSecondary
                : AppColors.textSecondary,
          ),
        ),
      );
    }
  }

  Widget _buildPageDropdown(BuildContext context, bool isDark, {bool compact = false}) {
    final hairline = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.10);
    final surface = isDark ? const Color(0xFF2C2C2E) : Colors.white;

    return PopupMenuButton<int>(
      tooltip: 'Select Page',
      initialValue: currentPage,
      elevation: 0,
      onSelected: (page) {
        if (page != currentPage) {
          onPageChanged(page);
        }
      },
      position: PopupMenuPosition.under,
      constraints: const BoxConstraints(maxHeight: 280),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: hairline, width: 0.5),
      ),
      color: surface,
      itemBuilder: (ctx) {
        return List.generate(totalPages, (i) {
          final pageNum = i + 1;
          final isSelected = pageNum == currentPage;
          final selectedColor =
              isDark ? AppColors.primaryGreenLight : AppColors.primaryGreen;
          return PopupMenuItem<int>(
            value: pageNum,
            height: 36,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Page $pageNum',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                    color: isSelected
                        ? selectedColor
                        : (isDark ? Colors.white : AppColors.textPrimary),
                  ),
                ),
                if (isSelected)
                  Icon(
                    Icons.check_rounded,
                    size: 16,
                    color: selectedColor,
                  ),
              ],
            ),
          );
        });
      },
      child: Container(
        height: compact ? 32 : 34,
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 9 : 11,
        ),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: hairline, width: 0.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!compact) ...[
              Text(
                'Page',
                style: TextStyle(
                  fontSize: 12.5,
                  color: isDark
                      ? AppColors.darkTextSecondary
                      : AppColors.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 5),
            ],
            Text(
              '$currentPage',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white : AppColors.textPrimary,
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 17,
              color: isDark
                  ? AppColors.darkTextSecondary
                  : AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}
