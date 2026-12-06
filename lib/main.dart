import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'authentication.dart';
import 'chatbot.dart';
import 'database.dart';
import 'growth.dart';
import 'home.dart';
import 'nutrition.dart';
import 'recipe.dart';
import 'setting.dart';

// ======================================================
// SHARED APP COLOURS
// ======================================================

// Shared neutral colours
const Color appBackground = Color(0xFFFAFAFC);
const Color cardWhite = Color(0xFFFFFFFF);
const Color ink = Color(0xFF24252B);
const Color secondaryText = Color(0xFF70717A);
const Color borderGrey = Color(0xFFE5E5EA);

// Home — Blue
const Color homeBlue = Color(0xFF2878D0);
const Color homeBlueLight = Color(0xFFEAF3FF);
const Color homeBlueDark = Color(0xFF17549B);

// Growth — Green
const Color growthYellow = Color(0xFF32966A);
const Color growthYellowLight = Color(0xFFE5F5EB);
const Color growthYellowDark = Color(0xFF216747);

// Nutrition — Yellow
const Color nutritionGreen = Color(0xFFF2C230);
const Color nutritionGreenLight = Color(0xFFFFF7D6);
const Color nutritionGreenDark = Color(0xFF946900);

// Recipes — Red
const Color recipesRed = Color(0xFFE34D4D);
const Color recipesRedLight = Color(0xFFFDEAEA);
const Color recipesRedDark = Color(0xFFB92F38);

// More — Neutral
const Color moreCharcoal = Color(0xFF45464F);
const Color moreGreyLight = Color(0xFFF0F0F3);
const Color moreCharcoalDark = Color(0xFF292A30);

// ======================================================
// MAIN
// ======================================================

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Open (and create or upgrade) the local SQLite database.
  final database = DatabaseHelper.instance;
  await database.database;

  // Load the shared recipes from assets/data/recipes.json.
  // A problem here must not stop the app from starting.
  try {
    await database.importRecipes();
  } catch (e) {
    debugPrint('Recipe import failed: $e');
  }

  runApp(const SiCilik());
}

// ======================================================
// APP
// ======================================================

class SiCilik extends StatelessWidget {
  const SiCilik({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Si Cilik',
      debugShowCheckedModeBanner: false,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('en'), Locale('ms')],
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF8FAFD),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2878D0),
          surface: const Color(0xFFFFFFFF),
        ),
        fontFamily: 'Roboto',
      ),
      routes: {'/auth': (context) => const AuthGate()},
      home: const AuthGate(),
    );
  }
}

// ======================================================
// LOCAL AUTHENTICATION GATE
// ======================================================

// The session is checked once when the gate is created. After login or
// logout the app navigates to '/auth', which builds a fresh AuthGate.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late final Future<String?> _session = _checkSession();

  Future<String?> _checkSession() async {
    final auth = LocalAuthService.instance;

    final userId = await auth.getCurrentUserId();

    if (userId == null || userId.isEmpty) return null;

    // Confirm that the saved account still exists.
    final user = await DatabaseHelper.instance.getUserById(userId);

    if (user == null) {
      await auth.logout();
      return null;
    }

    return userId;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: _session,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Scaffold(
            backgroundColor: Colors.white,
            body: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Image.asset('assets/sicilik-logo.png', width: 96, height: 96),
                  const SizedBox(height: 24),
                  const CircularProgressIndicator(color: Color(0xFF2878D0)),
                ],
              ),
            ),
          );
        }

        if (snapshot.hasError) {
          return Scaffold(
            backgroundColor: Colors.white,
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.error_outline, size: 48, color: Colors.red),
                    const SizedBox(height: 16),
                    const Text(
                      'Tidak dapat membuka akaun.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 16),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: () {
                        Navigator.pushReplacementNamed(context, '/auth');
                      },
                      child: const Text('Cuba lagi'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        final userId = snapshot.data;

        if (userId != null) {
          return MainNavigation(ownerId: userId);
        }

        return const LoginPage();
      },
    );
  }
}

// ======================================================
// MAIN NAVIGATION
// ======================================================

class MainNavigation extends StatefulWidget {
  final String ownerId;

  const MainNavigation({super.key, required this.ownerId});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  int selectedIndex = 0;
  String? selectedChildId;
  bool showFavoritesOnly = false;

  String get ownerId => widget.ownerId;

  @override
  void initState() {
    super.initState();

    GrowthReminders.cancelLegacy();
  }

  // Section colours
  static const Color homeBlue = Color(0xFF2878D0);
  static const Color growthYellow = Color(0xFF32966A);
  static const Color nutritionGreen = Color(0xFFF2C230);
  static const Color recipesRed = Color(0xFFE34D4D);
  static const Color moreCharcoal = Color(0xFF45464F);

  // Light indicator colours
  static const Color homeLight = Color(0xFFEAF3FF);
  static const Color growthLight = Color(0xFFE5F5EB);
  static const Color nutritionLight = Color(0xFFFFF7D6);
  static const Color recipesLight = Color(0xFFFDEAEA);
  static const Color moreLight = Color(0xFFF0F0F3);

  Color get selectedColor {
    switch (selectedIndex) {
      case 0:
        return homeBlue;
      case 1:
        return growthYellow;
      case 2:
        return nutritionGreen;
      case 3:
        return recipesRed;
      case 4:
        return moreCharcoal;
      default:
        return homeBlue;
    }
  }

  Color get selectedIndicatorColor {
    switch (selectedIndex) {
      case 0:
        return homeLight;
      case 1:
        return growthLight;
      case 2:
        return nutritionLight;
      case 3:
        return recipesLight;
      case 4:
        return moreLight;
      default:
        return homeLight;
    }
  }

  // ====================================================
  // APP PAGES
  // ====================================================

  // Pages are rebuilt with the current navigation and child selection state.
  // `visible` lets a page refresh its data when its tab is opened again.
  List<Widget> get pages => [
    HomeScreen(
      ownerId: ownerId,
      initialChildId: selectedChildId,
      visible: selectedIndex == 0,
      onChildSelected: (id) {
        setState(() => selectedChildId = id);
      },
      onNavigate: (index) {
        setState(() {
          selectedIndex = index;
        });
      },
    ),

    GrowthPage(
      ownerId: ownerId,
      initialChildId: selectedChildId,
      visible: selectedIndex == 1,
      onChildSelected: (id) {
        setState(() => selectedChildId = id);
      },
    ),

    MealPlanPage(
      ownerId: ownerId,
      selectedChildId: selectedChildId,
      visible: selectedIndex == 2,
    ),

    RecipesPage(ownerId: ownerId, showFavoritesOnly: showFavoritesOnly),

    Setting(
      icon: Icons.settings_outlined,
      selectedIcon: Icons.settings_rounded,
      label: 'Tetapan',
      onNavigateToRecipes: () {
        setState(() {
          showFavoritesOnly = true;
          selectedIndex = 3;
        });
      },
    ),
  ];

  // ====================================================
  // BUILD
  // ====================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFD),

      body: IndexedStack(index: selectedIndex, children: pages),

      // AI chatbot button
      floatingActionButton: FloatingActionButton(
        heroTag: 'growwell_ai_button',
        backgroundColor: Colors.white,
        elevation: 4,
        shape: const CircleBorder(),
        onPressed: () {
          showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            barrierColor: Colors.black54,
            useSafeArea: true,
            builder: (context) => AIChatbotPage(ownerId: ownerId, childId: selectedChildId),
          );
        },
        child: ClipOval(
          child: Image.asset(
            'assets/sicilik-logo.png',
            width: 56,
            height: 56,
            fit: BoxFit.cover,
          ),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,

      // Bottom navigation bar
      bottomNavigationBar: NavigationBarTheme(
        data: NavigationBarThemeData(
          backgroundColor: Colors.white,
          indicatorColor: selectedIndicatorColor,
          height: 72,
          elevation: 0,

          iconTheme: WidgetStateProperty.resolveWith<IconThemeData>((states) {
            if (states.contains(WidgetState.selected)) {
              return IconThemeData(color: selectedColor, size: 24);
            }

            return const IconThemeData(color: Color(0xFF80868B), size: 23);
          }),

          labelTextStyle: WidgetStateProperty.resolveWith<TextStyle>((states) {
            if (states.contains(WidgetState.selected)) {
              return TextStyle(
                color: selectedColor,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              );
            }

            return const TextStyle(
              color: Color(0xFF80868B),
              fontSize: 12,
              fontWeight: FontWeight.w400,
            );
          }),
        ),

        child: NavigationBar(
          selectedIndex: selectedIndex,

          onDestinationSelected: (index) {
            setState(() {
              selectedIndex = index;

              // Normal Recipes tab shows all recipes.
              if (index == 3) {
                showFavoritesOnly = false;
              }
            });
          },

          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'Utama',
            ),
            NavigationDestination(
              icon: Icon(Icons.show_chart_rounded),
              selectedIcon: Icon(Icons.trending_up_rounded),
              label: 'Progres',
            ),
            NavigationDestination(
              icon: Icon(Icons.spa_outlined),
              selectedIcon: Icon(Icons.spa_rounded),
              label: 'Nutrisi',
            ),
            NavigationDestination(
              icon: Icon(Icons.menu_book_outlined),
              selectedIcon: Icon(Icons.menu_book_rounded),
              label: 'Resipi',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings_rounded),
              label: 'Tetapan',
            ),
          ],
        ),
      ),
    );
  }
}

// ======================================================
// REUSABLE PLACEHOLDER PAGE
// ======================================================

class PlaceholderPage extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;

  const PlaceholderPage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 65, color: Colors.grey.shade400),
          const SizedBox(height: 16),
          Text(
            title,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
          ),
        ],
      ),
    );
  }
}
