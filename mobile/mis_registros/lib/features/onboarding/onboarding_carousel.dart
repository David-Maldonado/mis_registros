import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';

enum OnboardingResult {
  finished,
  skipped,
  createAccount,
  viewCategories,
}

class OnboardingCarouselDialog extends StatefulWidget {
  const OnboardingCarouselDialog({super.key});

  static Future<OnboardingResult?> show(BuildContext context) {
    return showDialog<OnboardingResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const OnboardingCarouselDialog(),
    );
  }

  @override
  State<OnboardingCarouselDialog> createState() => _OnboardingCarouselDialogState();
}

class _OnboardingCarouselDialogState extends State<OnboardingCarouselDialog> {
  final _pageController = PageController();
  int _currentPage = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToPage(int page) {
    _pageController.animateToPage(
      page,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<FinancialColors>();
    final primary = theme.colorScheme.primary;
    final accent = colors?.income ?? theme.colorScheme.secondary;

    final slides = [
      _OnboardingSlideData(
        title: 'Cargá tus cuentas de origen',
        description:
            'Registrá tus métodos de operación más habituales como efectivo, bancos y tarjetas de crédito.',
        illustration: _SlideIllustration(
          primary: primary,
          accent: accent,
          mainIcon: Icons.account_balance_wallet_rounded,
          badges: const [
            Icons.payments_rounded,
            Icons.account_balance_rounded,
            Icons.credit_card_rounded,
          ],
        ),
        quickActionLabel: 'Crear ahora',
        quickActionIcon: Icons.add_card_rounded,
        quickActionResult: OnboardingResult.createAccount,
      ),
      _OnboardingSlideData(
        title: 'Organizá tus categorías',
        description:
            'Registrá una nueva categoría de gasto o ingreso, o utilizá las que ya preparamos para vos.',
        illustration: _SlideIllustration(
          primary: accent,
          accent: primary,
          mainIcon: Icons.grid_view_rounded,
          badges: const [
            Icons.shopping_cart_rounded,
            Icons.local_gas_station_rounded,
            Icons.payments_rounded,
          ],
        ),
        quickActionLabel: 'Ver categorías',
        quickActionIcon: Icons.category_outlined,
        quickActionResult: OnboardingResult.viewCategories,
      ),
      _OnboardingSlideData(
        title: '¡Listo!',
        description:
            'Ya podés empezar a utilizar Ñangareko para cuidar tus finanzas 🎉',
        illustration: _SlideIllustration(
          primary: primary,
          accent: accent,
          mainIcon: Icons.shield_moon_rounded,
          badges: const [
            Icons.insights_rounded,
            Icons.check_circle_rounded,
            Icons.savings_rounded,
          ],
        ),
      ),
    ];

    final isFirst = _currentPage == 0;
    final isLast = _currentPage == slides.length - 1;
    final activeSlide = slides[_currentPage];

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 580),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Cabecera con marca + botón Omitir
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.shield_moon_rounded, color: primary, size: 20),
                        const SizedBox(width: 6),
                        Text(
                          'Ñangareko',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ],
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context, OnboardingResult.skipped),
                      child: const Text('Omitir'),
                    ),
                  ],
                ),

                // Slides navegables con swipe
                Expanded(
                  child: PageView.builder(
                    controller: _pageController,
                    itemCount: slides.length,
                    onPageChanged: (index) => setState(() => _currentPage = index),
                    itemBuilder: (ctx, index) {
                      final slide = slides[index];
                      return SingleChildScrollView(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const SizedBox(height: 8),
                              slide.illustration,
                              const SizedBox(height: 24),
                              Text(
                                slide.title,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                slide.description,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  height: 1.45,
                                ),
                              ),
                              if (slide.quickActionLabel != null && slide.quickActionResult != null) ...[
                                const SizedBox(height: 20),
                                FilledButton.tonalIcon(
                                  onPressed: () => Navigator.pop(context, slide.quickActionResult),
                                  icon: Icon(slide.quickActionIcon, size: 18),
                                  label: Text(slide.quickActionLabel!),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),

                const SizedBox(height: 12),

                // Indicadores de paginación animados
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(slides.length, (index) {
                    final active = index == _currentPage;
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      height: 8,
                      width: active ? 26 : 8,
                      decoration: BoxDecoration(
                        color: active ? primary : theme.colorScheme.outlineVariant,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    );
                  }),
                ),

                const SizedBox(height: 18),

                // Botonera inferior: Atrás / Siguiente o Finalizar
                Row(
                  children: [
                    if (!isFirst)
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _goToPage(_currentPage - 1),
                          child: const Text('Atrás'),
                        ),
                      ),
                    if (!isFirst) const SizedBox(width: 12),
                    Expanded(
                      flex: isFirst ? 1 : 2,
                      child: FilledButton(
                        onPressed: () {
                          if (isLast) {
                            Navigator.pop(context, OnboardingResult.finished);
                          } else {
                            _goToPage(_currentPage + 1);
                          }
                        },
                        child: Text(isLast ? 'Finalizar' : 'Siguiente'),
                      ),
                    ),
                  ],
                ),
                if (activeSlide.quickActionLabel == null) const SizedBox(height: 2),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OnboardingSlideData {
  const _OnboardingSlideData({
    required this.title,
    required this.description,
    required this.illustration,
    this.quickActionLabel,
    this.quickActionIcon,
    this.quickActionResult,
  });

  final String title;
  final String description;
  final Widget illustration;
  final String? quickActionLabel;
  final IconData? quickActionIcon;
  final OnboardingResult? quickActionResult;
}

class _SlideIllustration extends StatelessWidget {
  const _SlideIllustration({
    required this.primary,
    required this.accent,
    required this.mainIcon,
    required this.badges,
  });

  final Color primary;
  final Color accent;
  final IconData mainIcon;
  final List<IconData> badges;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;

    return SizedBox(
      height: 156,
      width: 220,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 136,
            height: 136,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  primary.withValues(alpha: 0.16),
                  accent.withValues(alpha: 0.14),
                ],
              ),
            ),
          ),
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              color: primary,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: primary.withValues(alpha: 0.25),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Icon(mainIcon, size: 42, color: Colors.white),
          ),
          Positioned(
            top: 12,
            left: 22,
            child: _MiniBadge(icon: badges[0], color: accent, surface: surface),
          ),
          Positioned(
            bottom: 14,
            left: 16,
            child: _MiniBadge(icon: badges[1], color: primary, surface: surface),
          ),
          Positioned(
            top: 24,
            right: 18,
            child: _MiniBadge(icon: badges[2], color: accent, surface: surface),
          ),
        ],
      ),
    );
  }
}

class _MiniBadge extends StatelessWidget {
  const _MiniBadge({
    required this.icon,
    required this.color,
    required this.surface,
  });

  final IconData icon;
  final Color color;
  final Color surface;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: surface,
        shape: BoxShape.circle,
        border: Border.all(color: color.withValues(alpha: 0.25)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Icon(icon, size: 20, color: color),
    );
  }
}
