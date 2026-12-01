import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mis_registros/core/network/api_client.dart';
import 'package:mis_registros/core/theme/app_theme.dart';
import 'package:mis_registros/core/theme/theme_controller.dart';
import 'package:mis_registros/core/utils/account_icon_resolver.dart';
import 'package:mis_registros/core/utils/app_feedback.dart';
import 'package:mis_registros/core/utils/category_icon_resolver.dart';
import 'package:mis_registros/core/utils/currency_formatter.dart';
import 'package:mis_registros/features/onboarding/onboarding_carousel.dart';
import 'package:mis_registros/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('CurrencyFormatter formatea PYG sin decimales y USD con 2 decimales', () {
    expect(
      CurrencyFormatter.format(amount: '1500000.0000', symbol: '₲', decimalPlaces: 0),
      '₲ 1.500.000',
    );
    expect(
      CurrencyFormatter.format(amount: '-250.5', symbol: r'$', decimalPlaces: 2),
      r'-$ 250,50',
    );
    expect(CurrencyFormatter.toApiDecimal('1.500.000'), '1500000');
    expect(CurrencyFormatter.toApiDecimal('1.500,50'), '1500.50');
    expect(
      AppFeedback.formatError('ClientException: Failed to fetch'),
      contains('No se pudo conectar'),
    );
    expect(
      AppFeedback.formatError('Invalid login credentials'),
      'Correo o contraseña incorrectos.',
    );
    expect(
      CategoryIconResolver.resolve('Supermercado', type: 'expense'),
      Icons.shopping_cart_rounded,
    );
    expect(
      CategoryIconResolver.resolve('Salario mensual', type: 'income'),
      Icons.payments_rounded,
    );
    expect(
      CategoryIconResolver.resolve('Varios', type: 'expense'),
      Icons.sell_rounded,
    );
    expect(
      CategoryIconResolver.resolve('Otros', type: 'income'),
      Icons.monetization_on_rounded,
    );
    expect(
      AccountIconResolver.resolve('Fondo de ahorro', type: 'bank'),
      Icons.savings_rounded,
    );
    expect(
      AccountIconResolver.resolve('Visa Itaú', type: 'credit_card'),
      Icons.credit_card_rounded,
    );
    expect(
      AccountIconResolver.resolve('Principal', type: 'e_wallet'),
      Icons.contactless_rounded,
    );
  });

  testWidgets('ThemeController cambia y persiste modo claro/oscuro y paleta de color', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = ThemeController(initialMode: ThemeMode.light);

    await tester.pumpWidget(MisRegistrosConfigErrorApp(themeController: controller));
    expect(find.textContaining('SUPABASE_URL'), findsOneWidget);

    controller.setThemeMode(ThemeMode.dark);
    controller.setPalette(AppColorPalette.marfilTurquesa);
    await tester.pumpAndSettle();
    expect(controller.themeMode, ThemeMode.dark);
    expect(controller.palette, AppColorPalette.marfilTurquesa);

    final restored = ThemeController();
    await restored.loadSavedPreferences();
    expect(restored.themeMode, ThemeMode.dark);
    expect(restored.palette, AppColorPalette.marfilTurquesa);
  });

  testWidgets('OnboardingCarouselDialog navega por los 3 slides y finaliza', (tester) async {
    OnboardingResult? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await OnboardingCarouselDialog.show(context);
                },
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    expect(find.text('Cargá tus cuentas de origen'), findsOneWidget);
    expect(find.text('Crear ahora'), findsOneWidget);

    await tester.tap(find.text('Siguiente'));
    await tester.pumpAndSettle();
    expect(find.text('Organizá tus categorías'), findsOneWidget);
    expect(find.text('Ver categorías'), findsOneWidget);

    await tester.tap(find.text('Siguiente'));
    await tester.pumpAndSettle();
    expect(find.text('¡Listo!'), findsOneWidget);

    await tester.tap(find.text('Finalizar'));
    await tester.pumpAndSettle();
    expect(result, OnboardingResult.finished);
  });

  test('ApiClient refresca el token y reintenta automáticamente ante 401', () async {
    var currentToken = 'expired-token';
    var refreshCalls = 0;
    var requestCalls = 0;

    final mockHttp = MockClient((request) async {
      requestCalls++;
      if (request.headers['Authorization'] == 'Bearer expired-token') {
        return http.Response('{"message":"Token de autenticación inválido o expirado."}', 401);
      }
      if (request.headers['Authorization'] == 'Bearer fresh-token') {
        return http.Response('{"ok":true}', 200);
      }
      return http.Response('{"message":"Unexpected"}', 500);
    });

    final client = ApiClient(
      httpClient: mockHttp,
      baseUrl: 'https://api.example.com',
      accessTokenProvider: () => currentToken,
      tokenRefresher: () async {
        refreshCalls++;
        currentToken = 'fresh-token';
        return currentToken;
      },
    );

    final res = await client.get('/profile') as Map<String, dynamic>;
    expect(res['ok'], true);
    expect(refreshCalls, 1);
    expect(requestCalls, 2);
  });
}
