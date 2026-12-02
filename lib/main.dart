import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'screens/auth_screen.dart';
import 'screens/doubts_screen.dart';
import 'screens/study_groups_screen.dart';
import 'screens/ai_study_assistant_screen.dart';
import 'screens/whiteboard_hub_screen.dart';
import 'screens/direct_messages_screen.dart';
import 'screens/notifications_screen.dart';
import 'services/global_incoming_call_listener.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  
{
  "SUPABASE_URL": "YOUR_SUPABASE_PROJECT_URL",
  "SUPABASE_PUBLISHABLE_KEY": "YOUR_SUPABASE_PUBLISHABLE_KEY"
}

  runApp(const StudyApp());
}
final GlobalKey<NavigatorState> appNavigatorKey =
    GlobalKey<NavigatorState>();

class StudyApp extends StatelessWidget {
  const StudyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: appNavigatorKey,
      title: 'Collaborative Study',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF5B4BFF),
          primary: const Color(0xFF5B4BFF),
          secondary: const Color(0xFFFF6B9D),
        ),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF6F4FF),
        fontFamily: 'Roboto',
        appBarTheme: const AppBarTheme(
          centerTitle: false,
          elevation: 0,
          backgroundColor: Colors.transparent,
          foregroundColor: Color(0xFF1A1442),
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
      ),
      builder: (context, child) {
        return GlobalIncomingCallListener(
          navigatorKey: appNavigatorKey,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with TickerProviderStateMixin {
  int selectedIndex = 0;

  final SupabaseClient supabase = Supabase.instance.client;

  late final AnimationController _pageController;
  late final Animation<double> _fadeAnimation;
  late final Animation<Offset> _slideAnimation;

  final List<String> titles = const [
    'Home',
    'Academic Doubts',
    'Study Groups',
    'AI Study Assistant',
    'Whiteboard',
    'Messages',
    'Notifications',
    'Profile',
  ];
  

  @override
  void initState() {
    super.initState();
    _pageController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _pageController,
      curve: Curves.easeOut,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.04),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _pageController, curve: Curves.easeOutCubic),
    );
    _pageController.forward();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _openAuth() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const AuthScreen()),
    );
    if (!mounted) return;
    setState(() {});
  }

  void _navigateTo(int index) {
    if (index < 0 || index >= titles.length) return;
    if (index == selectedIndex) return;

    setState(() {
      selectedIndex = index;
    });

    _pageController
      ..reset()
      ..forward();
  }

  // ---------------------------------------------------------------
  // Supabase session check — logic unchanged
  // ---------------------------------------------------------------
  Future<void> _checkSupabaseSession() async {
    try {
      final session = supabase.auth.currentSession;

      if (session == null) {
        if (!mounted) return;
        _showSnack('Please sign in first.');
        return;
      }

      final response = await supabase.functions.invoke(
        'zego-token',
        method: HttpMethod.post,
        headers: {
          'Authorization': 'Bearer ${session.accessToken}',
        },
        body: <String, dynamic>{},
      );

      debugPrint('Zego function status: ${response.status}');

      final data = response.data;

      if (response.status == 200 && data is Map && data['token'] != null) {
        debugPrint('Zego token received successfully.');
        debugPrint('Zego App ID: ${data['appId']}');
        if (!mounted) return;
        _showSnack('Success! ZEGOCLOUD token received.');
      } else {
        debugPrint('Zego function response: $data');
        if (!mounted) return;
        _showSnack('Token request failed: ${response.status}');
      }
    } on FunctionException catch (error) {
      debugPrint('Zego function error: ${error.status}');
      debugPrint('Error details: ${error.details}');
      if (!mounted) return;
      _showSnack('Function error: ${error.status}. Check the VS Code terminal.');
    } catch (error) {
      debugPrint('Zego token request error: $error');
      if (!mounted) return;
      _showSnack('Request failed. Check the VS Code terminal.');
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------
  // HOME
  // ---------------------------------------------------------------
  Widget _buildHome() {
    final user = supabase.auth.currentUser;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _WelcomeCard(user: user),
          const SizedBox(height: 24),
          const Text(
            'Quick Access',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1A1442),
            ),
          ),
          const SizedBox(height: 14),
          _FeatureGrid(
            onTap: _navigateTo,
            buttonStyle: _buttonStyle,
          ),
          const SizedBox(height: 24),
          _SessionCheckCard(onPressed: _checkSupabaseSession),
          if (user == null) ...[
            const SizedBox(height: 20),
            _AuthPromptCard(
              onLogin: _openAuth,
              buttonStyle: _buttonStyle,
            ),
          ],
          if (user != null) ...[
            const SizedBox(height: 20),
            _LoggedInCard(user: user),
          ],
        ],
      ),
    );
  }

  ButtonStyle _buttonStyle() {
    return ElevatedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      backgroundColor: const Color(0xFF5B4BFF),
      foregroundColor: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
    );
  }

  // ---------------------------------------------------------------
  // PROFILE
  // ---------------------------------------------------------------
  Widget _buildProfile() {
    final user = supabase.auth.currentUser;
    final metadata = user?.userMetadata;
    final String? fullName = metadata?['full_name']?.toString();

    if (user == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    colors: [Color(0xFF5B4BFF), Color(0xFFFF6B9D)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF5B4BFF).withOpacity(0.35),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.person_outline,
                  size: 48,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Welcome, Student!',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1A1442),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Log in to access your student profile.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.black54),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _openAuth,
                icon: const Icon(Icons.login),
                label: const Text('Login / Register'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF5B4BFF),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          _GradientAvatar(
            icon: Icons.person,
            size: 100,
            iconSize: 54,
          ),
          const SizedBox(height: 20),
          Text(
            fullName?.isNotEmpty == true ? fullName! : 'Student',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1A1442),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            user.email ?? 'No email available',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.black54),
          ),
          const SizedBox(height: 28),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.04),
                  blurRadius: 20,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF5B4BFF).withOpacity(0.1),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.email_outlined,
                    color: Color(0xFF5B4BFF),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Email Address',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF1A1442),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        user.email ?? 'Not available',
                        style: const TextStyle(color: Colors.black54),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _signOut,
              icon: const Icon(Icons.logout),
              label: const Text('Logout'),
              style: FilledButton.styleFrom(
                backgroundColor: Colors.red.shade600,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _signOut() async {
    try {
      await supabase.auth.signOut();
      if (!mounted) return;
      setState(() {
        selectedIndex = 0;
      });
      _showSnack('Logged out successfully.');
    } on AuthException catch (error) {
      if (!mounted) return;
      _showSnack('Logout failed: ${error.message}');
    } catch (error) {
      if (!mounted) return;
      _showSnack('Logout failed: $error');
    }
  }

  Widget _buildSelectedPage() {
    switch (selectedIndex) {
      case 0:
        return _buildHome();
      case 1:
        return const DoubtsScreen();
      case 2:
        return const StudyGroupsScreen();
      case 3:
        return const AiStudyAssistantScreen();
      case 4:
        return const WhiteboardHubScreen();
      case 5:
        return const DirectMessagesScreen();
      case 6:
        return const NotificationsScreen();
      case 7:
        return _buildProfile();
      default:
        return _buildHome();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFFF6F4FF), Color(0xFFFBEEFF), Color(0xFFF6F4FF)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _AnimatedHeader(title: titles[selectedIndex]),
              Expanded(
                child: FadeTransition(
                  opacity: _fadeAnimation,
                  child: SlideTransition(
                    position: _slideAnimation,
                    child: _buildSelectedPage(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: _FloatingNavBar(
        selectedIndex: selectedIndex,
        onTap: _navigateTo,
      ),
    );
  }
}

// ============================================================
// REUSABLE WIDGETS
// ============================================================

class _AnimatedHeader extends StatelessWidget {
  final String title;
  const _AnimatedHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      transitionBuilder: (child, animation) {
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, -0.2),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        );
      },
      child: Padding(
        key: ValueKey(title),
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Collaborative Study',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF5B4BFF).withOpacity(0.7),
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1A1442),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FloatingNavBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onTap;

  const _FloatingNavBar({
    required this.selectedIndex,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(26),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.08),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: NavigationBar(
          selectedIndex: selectedIndex,
          onDestinationSelected: onTap,
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          height: 70,
          indicatorColor: const Color(0xFF5B4BFF).withOpacity(0.15),
          labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home, color: Color(0xFF5B4BFF)),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(Icons.help_outline),
              selectedIcon: Icon(Icons.help, color: Color(0xFF5B4BFF)),
              label: 'Doubts',
            ),
            NavigationDestination(
              icon: Icon(Icons.groups_outlined),
              selectedIcon: Icon(Icons.groups, color: Color(0xFF5B4BFF)),
              label: 'Groups',
            ),
            NavigationDestination(
              icon: Icon(Icons.auto_awesome_outlined),
              selectedIcon: Icon(Icons.auto_awesome, color: Color(0xFF5B4BFF)),
              label: 'AI Tutor',
            ),
            NavigationDestination(
              icon: Icon(Icons.draw_outlined),
              selectedIcon: Icon(Icons.draw, color: Color(0xFF5B4BFF)),
              label: 'Whiteboard',
            ),
            NavigationDestination(
              icon: Icon(Icons.chat_bubble_outline),
              selectedIcon: Icon(Icons.chat_bubble, color: Color(0xFF5B4BFF)),
              label: 'Messages',
            ),
            NavigationDestination(
              icon: Icon(Icons.notifications_outlined),
              selectedIcon:
                  Icon(Icons.notifications, color: Color(0xFF5B4BFF)),
              label: 'Notifications',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person, color: Color(0xFF5B4BFF)),
              label: 'Profile',
            ),
          ],
        ),
      ),
    );
  }
}

class _WelcomeCard extends StatefulWidget {
  final User? user;
  const _WelcomeCard({required this.user});

  @override
  State<_WelcomeCard> createState() => _WelcomeCardState();
}

class _WelcomeCardState extends State<_WelcomeCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF5B4BFF), Color(0xFF8A63FF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF5B4BFF).withOpacity(0.35),
            blurRadius: 30,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ScaleTransition(
                      scale: Tween<double>(begin: 0.92, end: 1.05)
                          .animate(
                        CurvedAnimation(
                          parent: _pulse,
                          curve: Curves.easeInOut,
                        ),
                      ),
                      child: const Icon(
                        Icons.school,
                        color: Colors.white,
                        size: 30,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Flexible(
                      child: Text(
                        'Welcome!',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  widget.user == null
                      ? 'Collaborative Study'
                      : 'Hi, ${widget.user!.email?.split('@').first ?? 'Student'} 👋',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Learn together. Solve doubts together.',
                  style: TextStyle(color: Colors.white70, fontSize: 14),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          _GradientAvatar(
            icon: widget.user == null ? Icons.person : Icons.school,
            size: 60,
            iconSize: 30,
            gradient: const LinearGradient(
              colors: [Colors.white, Color(0xFFE8E4FF)],
            ),
            iconColor: const Color(0xFF5B4BFF),
          ),
        ],
      ),
    );
  }
}

class _FeatureGrid extends StatelessWidget {
  final ValueChanged<int> onTap;
  final ButtonStyle Function() buttonStyle;

  const _FeatureGrid({
    required this.onTap,
    required this.buttonStyle,
  });

  @override
  Widget build(BuildContext context) {
    final items = [
     _FeatureItem(
  index: 1,
  icon: Icons.help_outline,
  title: 'Academic Doubts',
  subtitle: 'Ask & answer',
  colors: [const Color(0xFFFF6B9D), const Color(0xFFFF9A6B)],
),
      _FeatureItem(
        index: 2,
        icon: Icons.groups,
        title: 'Study Groups',
        subtitle: 'Join peers',
        colors: [const Color(0xFF5B4BFF), const Color(0xFF8A63FF)],
      ),
      _FeatureItem(
        index: 3,
        icon: Icons.auto_awesome,
        title: 'AI Tutor',
        subtitle: 'Get help',
        colors: [const Color(0xFF00C9A7), const Color(0xFF00B4DB)],
      ),
      _FeatureItem(
        index: 4,
        icon: Icons.draw_outlined,
        title: 'Whiteboard',
        subtitle: 'Draw together',
        colors: [const Color(0xFFFFA726), const Color(0xFFFF7043)],
      ),
      _FeatureItem(
        index: 5,
        icon: Icons.chat_bubble_outline,
        title: 'Messages',
        subtitle: 'Chat students',
        colors: [const Color(0xFF29B6F6), const Color(0xFF5B4BFF)],
      ),
      _FeatureItem(
        index: 6,
        icon: Icons.notifications_outlined,
        title: 'Notifications',
        subtitle: 'Stay updated',
        colors: [const Color(0xFFAB47BC), const Color(0xFFE91E63)],
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
        childAspectRatio: 0.95,
      ),
      itemBuilder: (context, i) {
        final item = items[i];
        return TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: Duration(milliseconds: 300 + (i * 80)),
          curve: Curves.easeOutCubic,
          builder: (context, value, child) {
            return Transform.translate(
              offset: Offset(0, 24 * (1 - value)),
              child: Opacity(opacity: value, child: child),
            );
          },
          child: _FeatureCard(
            item: item,
            onTap: () => onTap(item.index),
          ),
        );
      },
    );
  }
}

class _FeatureItem {
  final int index;
  final IconData icon;
  final String title;
  final String subtitle;
  final List<Color> colors;

  _FeatureItem({
    required this.index,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.colors,
  });
}

class _FeatureCard extends StatelessWidget {
  final _FeatureItem item;
  final VoidCallback onTap;

  const _FeatureCard({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Ink(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: item.colors.first.withOpacity(0.12),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: item.colors,
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: item.colors.first.withOpacity(0.35),
                      blurRadius: 12,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Icon(item.icon, color: Colors.white, size: 26),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1A1442),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.black.withOpacity(0.45),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SessionCheckCard extends StatelessWidget {
  final VoidCallback onPressed;
  const _SessionCheckCard({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: const Color(0xFF5B4BFF).withOpacity(0.15),
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF5B4BFF).withOpacity(0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.verified_user_outlined,
                  color: Color(0xFF5B4BFF),
                  size: 20,
                ),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Text(
                  'Check Supabase Session',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1A1442),
                  ),
                ),
              ),
              const Icon(Icons.arrow_forward_ios,
                  size: 14, color: Colors.black38),
            ],
          ),
        ),
      ),
    );
  }
}

class _AuthPromptCard extends StatelessWidget {
  final Future<void> Function() onLogin;
  final ButtonStyle Function() buttonStyle;
  const _AuthPromptCard({
    required this.onLogin,
    required this.buttonStyle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFFFF6B9D).withOpacity(0.1),
            const Color(0xFF5B4BFF).withOpacity(0.1),
          ],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFF5B4BFF).withOpacity(0.15)),
      ),
      child: Column(
        children: [
          const Icon(Icons.lock_open, color: Color(0xFF5B4BFF), size: 32),
          const SizedBox(height: 10),
          const Text(
            'Sign in to unlock all features',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 15,
              color: Color(0xFF1A1442),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: onLogin,
              icon: const Icon(Icons.login),
              label: const Text('Student Login / Register'),
              style: buttonStyle(),
            ),
          ),
        ],
      ),
    );
  }
}

class _LoggedInCard extends StatelessWidget {
  final User user;
  const _LoggedInCard({required this.user});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          _GradientAvatar(icon: Icons.person, size: 48, iconSize: 24),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Logged in',
                  style: TextStyle(fontSize: 12, color: Colors.black45),
                ),
                const SizedBox(height: 2),
                Text(
                  user.email ?? 'Student',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1A1442),
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.check_circle,
              color: Color(0xFF00C9A7), size: 22),
        ],
      ),
    );
  }
}

class _GradientAvatar extends StatelessWidget {
  final IconData icon;
  final double size;
  final double iconSize;
  final Gradient? gradient;
  final Color iconColor;

  const _GradientAvatar({
    required this.icon,
    this.size = 60,
    this.iconSize = 30,
    this.gradient,
    this.iconColor = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: gradient ??
            const LinearGradient(
              colors: [Color(0xFF5B4BFF), Color(0xFFFF6B9D)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF5B4BFF).withOpacity(0.3),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Icon(icon, color: iconColor, size: iconSize),
    );
  }
}