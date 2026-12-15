import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:rawang_melodies/main.dart';
import 'package:rawang_melodies/viewmodels/auth_view_model.dart';
import 'login_screen.dart';

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthViewModel>();
    if (!auth.isInitialized) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final user = auth.currentUser;
    if (auth.isLoggedIn && user != null) {
      // Access is no longer subscription-gated. Premium albums are unlocked
      // permanently through their own one-time purchase.
      return const MainScreen();
    }
    return LoginScreen(
      // Empty: the gate rebuilds to MainScreen on its own once currentUser
      // is set. Navigating here too would push a second route while the
      // gate's own rebuild is pending (red-screen race).
      onLoginSuccess: () {},
      onGuest: () {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const MainScreen()),
        );
      },
    );
  }
}
