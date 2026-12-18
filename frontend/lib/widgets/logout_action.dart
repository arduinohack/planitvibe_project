import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/invitation_provider.dart';
import '../providers/plan_provider.dart';
import '../providers/user_provider.dart';
import '../screens/login_screen.dart';

/// Door control used on every authenticated app bar.
class LogoutAction extends StatelessWidget {
  const LogoutAction({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.door_front_door),
      tooltip: 'Log out',
      onPressed: () => logOutToLogin(context),
    );
  }
}

/// Same path as the Plans screen: logout API, clear tokens, then open login.
Future<void> logOutToLogin(BuildContext context) async {
  final navigator = Navigator.of(context);
  final userProvider = Provider.of<UserProvider>(context, listen: false);
  final planProvider = Provider.of<PlanProvider>(context, listen: false);
  final invitationProvider = Provider.of<InvitationProvider>(
    context,
    listen: false,
  );
  planProvider.clearPlans();
  invitationProvider.clearInvitations();
  await userProvider.logout();
  if (!context.mounted) return;
  navigator.pushAndRemoveUntil(
    MaterialPageRoute(builder: (context) => const LoginScreen()),
    (route) => false,
  );
}
