import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'call_invitation_service.dart';
import '../screens/zego_call_screen.dart';

class GlobalIncomingCallListener extends StatefulWidget {
  const GlobalIncomingCallListener({
    super.key,
    required this.child,
    required this.navigatorKey,
  });

  final Widget child;
  final GlobalKey<NavigatorState> navigatorKey;

  @override
  State<GlobalIncomingCallListener> createState() =>
      _GlobalIncomingCallListenerState();
}

class _GlobalIncomingCallListenerState
    extends State<GlobalIncomingCallListener>
    with SingleTickerProviderStateMixin {
  final SupabaseClient _db = Supabase.instance.client;
  final CallInvitationService _callService = CallInvitationService();

  RealtimeChannel? _incomingChannel;
  StreamSubscription<AuthState>? _authSubscription;

  bool _showingIncomingCall = false;
  String? _listeningUserId;

  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );

    _pulseAnimation = Tween<double>(
      begin: 1.0,
      end: 1.12,
    ).animate(
      CurvedAnimation(
        parent: _pulseController,
        curve: Curves.easeInOut,
      ),
    );

    _startForCurrentUser();

    _authSubscription =
        _db.auth.onAuthStateChange.listen((authState) {
      final userId = authState.session?.user.id;
      _changeListeningUser(userId);
    });
  }

  void _startForCurrentUser() {
    _changeListeningUser(_db.auth.currentUser?.id);
  }

  void _changeListeningUser(String? userId) {
    if (_listeningUserId == userId) return;

    final oldChannel = _incomingChannel;
    _incomingChannel = null;
    _listeningUserId = userId;

    if (oldChannel != null) {
      unawaited(_callService.stopListening(oldChannel));
    }

    if (userId == null) return;

    try {
      _incomingChannel = _callService.listenForIncomingCalls(
        onIncomingCall: (invitation) {
          if (!mounted || _showingIncomingCall) return;

          final receiverId =
              invitation['receiver_id']?.toString();
          final status = invitation['status']?.toString();
          final callerId =
              invitation['caller_id']?.toString();

          if (receiverId != userId) return;
          if (callerId == null || callerId.isEmpty) return;
          if (status != 'ringing') return;

          unawaited(_handleIncomingCall(invitation));
        },
      );
    } catch (e) {
      debugPrint('Global incoming call listener error: $e');
    }
  }

  Future<String> _getCallerName(String callerId) async {
    try {
      final profile = await _db
          .from('profiles')
          .select('full_name, email')
          .eq('id', callerId)
          .maybeSingle();

      if (profile != null) {
        final name = profile['full_name']?.toString().trim();
        if (name != null && name.isNotEmpty) return name;

        final email = profile['email']?.toString().trim();
        if (email != null && email.isNotEmpty) return email;
      }
    } catch (e) {
      debugPrint('Could not load caller profile: $e');
    }

    return 'A student';
  }

  Future<void> _handleIncomingCall(
    Map<String, dynamic> invitation,
  ) async {
    if (!mounted || _showingIncomingCall) return;

    final invitationId = invitation['id']?.toString();
    final roomId = invitation['room_id']?.toString();
    final callerId = invitation['caller_id']?.toString();
    final callType = invitation['call_type']?.toString();

    if (invitationId == null ||
        invitationId.isEmpty ||
        roomId == null ||
        roomId.isEmpty ||
        callerId == null ||
        callerId.isEmpty) {
      debugPrint('Incoming call invitation is incomplete.');
      return;
    }

    _showingIncomingCall = true;
    _pulseController.repeat(reverse: true);

    try {
      final callerName = await _getCallerName(callerId);

      if (!mounted) return;

      // Check that the invitation is still ringing before showing it.
      final latest = await _callService.getInvitation(invitationId);

      if (!mounted ||
          latest == null ||
          latest['status']?.toString() != 'ringing') {
        return;
      }

      final navigator = widget.navigatorKey.currentState;

      if (navigator == null || !navigator.mounted) return;

      final accepted = await showDialog<bool>(
        context: navigator.context,
        barrierDismissible: false,
        useRootNavigator: true,
        builder: (dialogContext) {
          return Dialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ScaleTransition(
                    scale: _pulseAnimation,
                    child: Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.green.withValues(alpha: 0.15),
                      ),
                      child: Icon(
                        callType == 'video'
                            ? Icons.videocam
                            : Icons.call,
                        color: Colors.green,
                        size: 42,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    callType == 'video'
                        ? 'Incoming video call'
                        : 'Incoming audio call',
                    style: Theme.of(dialogContext)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.bold),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '$callerName is calling you',
                    textAlign: TextAlign.center,
                    style: Theme.of(dialogContext).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 26),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(dialogContext).pop(false);
                          },
                          icon: const Icon(Icons.call_end),
                          label: const Text('Decline'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.red,
                            side: const BorderSide(color: Colors.red),
                            padding: const EdgeInsets.symmetric(
                              vertical: 13,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            Navigator.of(dialogContext).pop(true);
                          },
                          icon: const Icon(Icons.call),
                          label: const Text('Accept'),
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.green,
                            padding: const EdgeInsets.symmetric(
                              vertical: 13,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      );

      _pulseController.stop();
      _pulseController.reset();

      if (!mounted) return;

      if (accepted == true) {
        await _callService.acceptInvitation(invitationId);

        if (!mounted) return;

        final currentNavigator =
            widget.navigatorKey.currentState;

        if (currentNavigator == null ||
            !currentNavigator.mounted) {
          return;
        }

        await currentNavigator.push(
          MaterialPageRoute<void>(
            builder: (_) => ZegoCallScreen(
              roomId: roomId,
              otherUserName: callerName,
              isVideoCall: callType == 'video',
            ),
          ),
        );
      } else {
        await _callService.declineInvitation(invitationId);
      }
    } catch (e) {
      debugPrint('Incoming call handling error: $e');

      final navigator = widget.navigatorKey.currentState;
      final context = navigator?.context;

      if (context != null && navigator!.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not handle incoming call: $e'),
          ),
        );
      }
    } finally {
      _showingIncomingCall = false;

      if (_pulseController.isAnimating) {
        _pulseController.stop();
      }

      _pulseController.reset();
    }
  }

  @override
  void dispose() {
    _authSubscription?.cancel();

    final channel = _incomingChannel;
    if (channel != null) {
      unawaited(_callService.stopListening(channel));
    }

    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}