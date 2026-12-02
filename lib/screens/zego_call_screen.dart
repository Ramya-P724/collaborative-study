import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zego_express_engine/zego_express_engine.dart';

import 'whiteboard_hub_screen.dart';
import 'whiteboard_screen.dart';

class ZegoCallScreen extends StatefulWidget {
  final String roomId;
  final String otherUserName;
  final bool isVideoCall;

  const ZegoCallScreen({
    super.key,
    required this.roomId,
    required this.otherUserName,
    required this.isVideoCall,
  });

  @override
  State<ZegoCallScreen> createState() => _ZegoCallScreenState();
}

class _ZegoCallScreenState extends State<ZegoCallScreen>
    with TickerProviderStateMixin {
  static const int _zegoAppId = 1663737116;

  final SupabaseClient _supabase = Supabase.instance.client;

  ZegoExpressEngine? _engine;
  ZegoScreenCaptureSource? _screenCaptureSource;
  Widget? _localView;
  Widget? _remoteView;
  Widget? _remoteScreenView;
  String? _remoteStreamId;
  String? _remoteScreenStreamId;
  bool _isScreenSharing = false;
  bool _isStartingScreenShare = false;

  bool _isInitializing = true;
  bool _isConnected = false;
  bool _isMuted = false;
  bool _isCameraEnabled = true;
  bool _isSpeakerMode = true;
  bool _isEnding = false;
  RealtimeChannel? _whiteboardShareChannel;
  Map<String, dynamic>? _activeWhiteboardShare;
  bool _openingSharedBoard = false;

  String _status = 'Connecting to call...';
  String? _errorMessage;

  // Animations
  late AnimationController _pulseController;
  late AnimationController _fadeController;
  late AnimationController _rippleController;
  late AnimationController _slideController;
  late Animation<double> _pulseAnimation;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  String get _userId => _supabase.auth.currentUser?.id ?? '';

  String get _streamId => 'stream_$_userId';
  String get _screenStreamId => 'screen_$_userId';

  @override
  void initState() {
    super.initState();

    _isCameraEnabled = widget.isVideoCall;

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);

    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );

    _rippleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2500),
    )..repeat();

    _slideController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );

    _pulseAnimation = Tween<double>(begin: 0.92, end: 1.08).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOut,
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.25),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _slideController, curve: Curves.easeOutCubic),
    );

    _fadeController.forward();
    _slideController.forward();

    _initializeCall();
  }

  Future<void> _initializeCall() async {
    try {
      final user = _supabase.auth.currentUser;

      if (user == null) {
        throw Exception('Please sign in before starting a call.');
      }

      if (widget.roomId.trim().isEmpty) {
        throw Exception('The call room ID cannot be empty.');
      }

      final session = _supabase.auth.currentSession;

      if (session == null) {
        throw Exception('Your session has expired. Please sign in again.');
      }

      final response = await _supabase.functions.invoke(
        'zego-token',
        headers: {
          'Authorization': 'Bearer ${session.accessToken}',
        },
      );

      if (response.status < 200 || response.status >= 300) {
        throw Exception(
          'Could not obtain the ZEGOCLOUD token. '
          'Status: ${response.status}',
        );
      }

      final data = Map<String, dynamic>.from(response.data as Map);
      final token = data['token'] as String?;

      if (token == null || token.isEmpty) {
        throw Exception('The zego-token function did not return a token.');
      }

      final returnedUserId = data['userId']?.toString();

      if (returnedUserId != null && returnedUserId != user.id) {
        throw Exception('The token belongs to a different user.');
      }

      await ZegoExpressEngine.createEngineWithProfile(
        ZegoEngineProfile(
          _zegoAppId,
          ZegoScenario.Default,
          enablePlatformView: true,
        ),
      );

      _engine = ZegoExpressEngine.instance;

      ZegoExpressEngine.onRoomStreamUpdate = (
        String roomID,
        ZegoUpdateType updateType,
        List<ZegoStream> streamList,
        Map<String, dynamic> extendedData,
      ) {
        if (roomID != widget.roomId) return;

        if (updateType == ZegoUpdateType.Add) {
          for (final stream in streamList) {
            if (stream.user.userID == _userId) continue;
            _playRemoteStream(stream.streamID);
          }
        } else if (updateType == ZegoUpdateType.Delete) {
          for (final stream in streamList) {
            final id = stream.streamID;
            if (id == _remoteScreenStreamId) {
              _engine?.stopPlayingStream(id);
              if (mounted) {
                setState(() {
                  _remoteScreenStreamId = null;
                  _remoteScreenView = null;
                  _status = 'Screen sharing ended';
                });
              }
            }
            if (id == _remoteStreamId) {
              _engine?.stopPlayingStream(id);
              if (mounted) {
                setState(() {
                  _remoteStreamId = null;
                  _remoteView = null;
                  if (_remoteScreenStreamId == null) {
                    _status = 'The other participant left the call.';
                  }
                });
              }
            }
          }
        }
      };

      final loginResult = await _engine!.loginRoom(
        widget.roomId,
        ZegoUser(user.id, user.email ?? 'Student'),
        config: ZegoRoomConfig(0, true, token),
      );

      if (loginResult.errorCode != 0) {
        throw Exception(
          'Could not join the call room. '
          'ZEGOCLOUD error: ${loginResult.errorCode}',
        );
      }

      if (widget.isVideoCall) {
        final localView = await _engine!.createCanvasView(
          (int viewID) {
            _engine?.startPreview(canvas: ZegoCanvas(viewID));
          },
        );

        if (mounted) {
          setState(() {
            _localView = localView;
          });
        }

        await _engine!.enableCamera(true);
      } else {
        await _engine!.enableCamera(false);
      }

      await _engine!.startPublishingStream(_streamId);

      if (mounted) {
        setState(() {
          _isInitializing = false;
          _isConnected = true;
          _status = widget.isVideoCall
              ? 'Video call connected'
              : 'Audio call connected';
        });
      }

      _subscribeToSharedWhiteboard();
    } catch (e) {
      if (mounted) {
        setState(() {
          _isInitializing = false;
          _errorMessage = e.toString();
          _status = 'Unable to connect';
        });
      }
    }
  }

  void _subscribeToSharedWhiteboard() {
    final channel = _supabase
        .channel('call-whiteboard-${widget.roomId}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'whiteboard_call_shares',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'room_id',
            value: widget.roomId,
          ),
          callback: (payload) async {
            final record = payload.newRecord;
            if (record.isEmpty || record['is_active'] != true) {
              if (mounted) setState(() => _activeWhiteboardShare = null);
              return;
            }
            if (!mounted) return;
            setState(() => _activeWhiteboardShare =
                Map<String, dynamic>.from(record));
          },
        )
        .subscribe();
    _whiteboardShareChannel = channel;
    _refreshActiveWhiteboardShare();
  }

  Future<void> _refreshActiveWhiteboardShare() async {
    try {
      final row = await _supabase
          .from('whiteboard_call_shares')
          .select()
          .eq('room_id', widget.roomId)
          .eq('is_active', true)
          .maybeSingle();
      if (!mounted) return;
      setState(() => _activeWhiteboardShare =
          row == null ? null : Map<String, dynamic>.from(row));
    } catch (_) {}
  }

  Future<void> _openSharedWhiteboard() async {
    final share = _activeWhiteboardShare;
    if (share == null || _openingSharedBoard) return;
    final boardId = share['board_id']?.toString();
    if (boardId == null || boardId.isEmpty) return;

    setState(() => _openingSharedBoard = true);
    try {
      final board = await _supabase
          .from('whiteboards')
          .select('title')
          .eq('id', boardId)
          .maybeSingle();
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => WhiteboardScreen(
          boardId: boardId,
          boardTitle: board?['title']?.toString() ?? 'Shared whiteboard',
          callRoomId: widget.roomId,
          isCallShared: true,
          isShareOwner: share['shared_by']?.toString() == _userId,
        ),
      ));
    } catch (e) {
      _showMessage(
          'Cannot open shared board. Check Supabase RLS access for this call. $e');
    } finally {
      if (mounted) setState(() => _openingSharedBoard = false);
    }
  }

  Future<void> _playRemoteStream(String streamId) async {
    final engine = _engine;
    if (engine == null) return;

    if (streamId.startsWith('screen_')) {
      if (_remoteScreenStreamId == streamId) return;
      try {
        final view = await engine.createCanvasView((int viewID) {
          engine.startPlayingStream(streamId, canvas: ZegoCanvas(viewID));
        });
        if (!mounted) return;
        setState(() {
          _remoteScreenStreamId = streamId;
          _remoteScreenView = view;
          _status = '${widget.otherUserName} is sharing their screen';
        });
      } catch (_) {
        if (mounted) {
          setState(() => _status = 'Could not display the shared screen.');
        }
      }
      return;
    }

    if (_remoteStreamId == streamId) return;
    try {
      Widget? view;
      if (widget.isVideoCall) {
        view = await engine.createCanvasView((int viewID) {
          engine.startPlayingStream(streamId, canvas: ZegoCanvas(viewID));
        });
      } else {
        await engine.startPlayingStream(streamId);
      }
      if (!mounted) return;
      setState(() {
        _remoteStreamId = streamId;
        _remoteView = view;
        if (_remoteScreenStreamId == null) {
          _status = 'Connected to ${widget.otherUserName}';
        }
      });
    } catch (_) {
      if (mounted) {
        setState(
            () => _status = 'Could not play the other participant stream.');
      }
    }
  }

  Future<void> _startScreenSharing() async {
    final engine = _engine;
    if (engine == null || _isScreenSharing || _isStartingScreenShare) return;
    if (!_isConnected) {
      _showMessage('Wait until the call is connected.');
      return;
    }

    setState(() => _isStartingScreenShare = true);
    ZegoScreenCaptureSource? source;
    var captureStarted = false;
    var publishingStarted = false;

    try {
      source = await engine.createScreenCaptureSource();
      if (source == null) {
        throw StateError('Could not create a screen capture source.');
      }
      await engine.setVideoSource(
        ZegoVideoSourceType.ScreenCapture,
        instanceID: source.getIndex(),
        channel: ZegoPublishChannel.Aux,
      );
      await source.startCapture(
        config: ZegoScreenCaptureConfig(true, false),
        inApp: false,
      );
      captureStarted = true;

      await engine.startPublishingStream(
        _screenStreamId,
        channel: ZegoPublishChannel.Aux,
      );
      publishingStarted = true;
      _screenCaptureSource = source;

      if (!mounted) return;
      setState(() {
        _isScreenSharing = true;
        _isStartingScreenShare = false;
        _status = 'Screen sharing is active';
      });
      _showMessage('Screen sharing started. Open your whiteboard to share it.');
    } catch (e) {
      if (publishingStarted) {
        try {
          await engine.stopPublishingStream(channel: ZegoPublishChannel.Aux);
        } catch (_) {}
      }
      if (captureStarted && source != null) {
        try {
          await source.stopCapture();
        } catch (_) {}
      }
      _screenCaptureSource = null;
      if (mounted) {
        setState(() {
          _isStartingScreenShare = false;
          _isScreenSharing = false;
          _status = 'Could not start screen sharing';
        });
        _showMessage('Screen sharing failed: $e');
      }
    }
  }

  Future<void> _stopScreenSharing() async {
    final engine = _engine;
    if (engine == null ||
        (!_isScreenSharing && _screenCaptureSource == null)) {
      return;
    }

    try {
      try {
        await engine.stopPublishingStream(channel: ZegoPublishChannel.Aux);
      } catch (_) {}
      try {
        await _screenCaptureSource?.stopCapture();
      } catch (_) {}
      _screenCaptureSource = null;

      if (!mounted) return;
      setState(() {
        _isScreenSharing = false;
        _isStartingScreenShare = false;
        _status = 'Screen sharing stopped';
      });
      _showMessage('Screen sharing stopped.');
    } catch (e) {
      _showMessage('Could not stop screen sharing: $e');
    }
  }

  Future<void> _toggleMicrophone() async {
    if (_engine == null) return;
    try {
      final newMutedState = !_isMuted;
      await _engine!.muteMicrophone(newMutedState);
      if (mounted) setState(() => _isMuted = newMutedState);
    } catch (e) {
      _showMessage('Could not change microphone settings.');
    }
  }

  Future<void> _toggleCamera() async {
    if (_engine == null || !widget.isVideoCall) return;
    try {
      final newCameraState = !_isCameraEnabled;
      await _engine!.enableCamera(newCameraState);
      if (mounted) setState(() => _isCameraEnabled = newCameraState);
    } catch (e) {
      _showMessage('Could not change camera settings.');
    }
  }

  Future<void> _toggleSpeaker() async {
    if (_engine == null) return;
    try {
      final newSpeakerState = !_isSpeakerMode;
      await _engine!.setAudioRouteToSpeaker(newSpeakerState);
      if (mounted) setState(() => _isSpeakerMode = newSpeakerState);
    } catch (e) {
      _showMessage('Could not change the audio output on this device.');
    }
  }

  Future<void> _endCall() async {
    if (_isEnding) return;
    _isEnding = true;

    try {
      final shareChannel = _whiteboardShareChannel;
      if (shareChannel != null) {
        await _supabase.removeChannel(shareChannel);
        _whiteboardShareChannel = null;
      }
      final engine = _engine;

      if (engine != null) {
        if (_screenCaptureSource != null || _isScreenSharing) {
          try {
            await engine.stopPublishingStream(
                channel: ZegoPublishChannel.Aux);
          } catch (_) {}
          try {
            await _screenCaptureSource?.stopCapture();
          } catch (_) {}
          _screenCaptureSource = null;
        }
        try {
          await engine.stopPublishingStream();
        } catch (_) {}

        if (_remoteStreamId != null) {
          try {
            await engine.stopPlayingStream(_remoteStreamId!);
          } catch (_) {}
        }
        if (_remoteScreenStreamId != null) {
          try {
            await engine.stopPlayingStream(_remoteScreenStreamId!);
          } catch (_) {}
        }

        try {
          await engine.stopPreview();
        } catch (_) {}
        try {
          await engine.logoutRoom(widget.roomId);
        } catch (_) {}
        try {
          await ZegoExpressEngine.destroyEngine();
        } catch (_) {}
      }
    } finally {
      _engine = null;
      if (mounted) Navigator.of(context).pop();
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  @override
  void dispose() {
    final shareChannel = _whiteboardShareChannel;
    if (shareChannel != null) {
      _supabase.removeChannel(shareChannel);
    }
    _pulseController.dispose();
    _fadeController.dispose();
    _rippleController.dispose();
    _slideController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true,
      child: Scaffold(
        extendBodyBehindAppBar: true,
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF0F2027),
                Color(0xFF203A43),
                Color(0xFF2C5364),
              ],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                _buildTopBar(),
                Expanded(
                  child: Center(
                    child: FadeTransition(
                      opacity: _fadeAnimation,
                      child: SlideTransition(
                        position: _slideAnimation,
                        child: _buildCallContent(),
                      ),
                    ),
                  ),
                ),
                _buildStatusAndControls(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Row(
        children: [
          _glassIconButton(
            icon: Icons.arrow_back,
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      WhiteboardHubScreen(callRoomId: widget.roomId),
                ),
              );
            },
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.isVideoCall ? 'Video Call' : 'Audio Call',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.3,
                  ),
                ),
                Row(
                  children: [
                    _AnimatedStatusDot(connected: _isConnected),
                    const SizedBox(width: 6),
                    Text(
                      _isConnected ? 'Connected' : 'Connecting…',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          _glassIconButton(
            icon: _isSpeakerMode ? Icons.volume_up : Icons.hearing,
            onTap: _toggleSpeaker,
          ),
        ],
      ),
    );
  }

  Widget _glassIconButton({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.18),
          ),
        ),
        child: Icon(icon, color: Colors.white, size: 22),
      ),
    );
  }

  Widget _buildCallContent() {
    if (_isInitializing) {
      return _buildConnectingState();
    }

    if (_errorMessage != null) {
      return _buildErrorState();
    }

    if (_remoteScreenView != null) {
      return _buildScreenShareView();
    }

    if (!widget.isVideoCall) {
      return _buildAudioCallView();
    }

    return _buildVideoCallView();
  }

  Widget _buildConnectingState() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBuilder(
          animation: _pulseAnimation,
          builder: (context, child) {
            return Transform.scale(
              scale: _pulseAnimation.value,
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    colors: [Color(0xFF00B4DB), Color(0xFF0083B0)],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF00B4DB).withValues(alpha: 0.45),
                      blurRadius: 40,
                      spreadRadius: 8,
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.call,
                  color: Colors.white,
                  size: 52,
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 36),
        const Text(
          'Connecting…',
          style: TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Reaching ${widget.otherUserName}',
          style: const TextStyle(color: Colors.white60, fontSize: 14),
        ),
        const SizedBox(height: 24),
        SizedBox(
          width: 160,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: const LinearProgressIndicator(
              minHeight: 4,
              backgroundColor: Colors.white12,
              valueColor:
                  AlwaysStoppedAnimation<Color>(Color(0xFF00B4DB)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildErrorState() {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Container(
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.redAccent.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.error_outline,
                size: 48,
                color: Colors.redAccent,
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Could not start the call',
              style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            SelectableText(
              _errorMessage!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 22),
            ElevatedButton(
              onPressed: _endCall,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: Colors.black87,
                padding:
                    const EdgeInsets.symmetric(horizontal: 36, vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScreenShareView() {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: const Color(0xFF00E676).withValues(alpha: 0.5),
                  width: 2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF00E676).withValues(alpha: 0.2),
                    blurRadius: 24,
                    spreadRadius: 2,
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: _remoteScreenView,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _LiveDot(),
                SizedBox(width: 8),
                Text(
                  'Live shared screen',
                  style: TextStyle(
                    color: Color(0xFF00E676),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (widget.isVideoCall && _remoteView != null) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 88,
              width: 116,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: _remoteView,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAudioCallView() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            // Ripple rings
            ...List.generate(3, (i) {
              return AnimatedBuilder(
                animation: _rippleController,
                builder: (context, _) {
                  final progress =
                      (_rippleController.value + (i / 3)) % 1.0;
                  return Opacity(
                    opacity: (1 - progress) * 0.4,
                    child: Container(
                      width: 120 + (progress * 140),
                      height: 120 + (progress * 140),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFF00B4DB),
                          width: 2,
                        ),
                      ),
                    ),
                  );
                },
              );
            }),
            // Avatar
            AnimatedBuilder(
              animation: _pulseAnimation,
              builder: (context, child) {
                return Transform.scale(
                  scale: _pulseAnimation.value,
                  child: Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF00B4DB), Color(0xFF0083B0)],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF00B4DB)
                              .withValues(alpha: 0.5),
                          blurRadius: 30,
                          spreadRadius: 4,
                        ),
                      ],
                    ),
                    child: Center(
                      child: Text(
                        _initials(widget.otherUserName),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 40,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 28),
        Text(
          widget.otherUserName,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 26,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _isConnected ? 'Audio call in progress' : 'Waiting for connection…',
          style: const TextStyle(color: Colors.white60, fontSize: 14),
        ),
      ],
    );
  }

  Widget _buildVideoCallView() {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.12),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.4),
                    blurRadius: 20,
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: _remoteView ??
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.person,
                            color: Colors.white54,
                            size: 56,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Waiting for ${widget.otherUserName}…',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 15,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.bottomRight,
            child: GestureDetector(
              onTap: _toggleCamera,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                width: 116,
                height: 160,
                decoration: BoxDecoration(
                  color: const Color(0xFF1E2A38),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.18),
                    width: 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.4),
                      blurRadius: 14,
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: _isCameraEnabled
                    ? (_localView ??
                        const Center(child: CircularProgressIndicator()))
                    : const Center(
                        child: Icon(
                          Icons.videocam_off,
                          color: Colors.white54,
                          size: 36,
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusAndControls() {
    return FadeTransition(
      opacity: _fadeAnimation,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        child: Column(
          children: [
            if (_activeWhiteboardShare != null) ...[
              _sharedBoardBanner(),
              const SizedBox(height: 14),
            ],
            Text(
              _status,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 13,
                letterSpacing: 0.2,
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 18,
              runSpacing: 16,
              children: [
                _controlButton(
                  icon: _isMuted ? Icons.mic_off : Icons.mic,
                  label: _isMuted ? 'Unmute' : 'Mute',
                  onPressed: _toggleMicrophone,
                  active: _isMuted,
                ),
                if (widget.isVideoCall)
                  _controlButton(
                    icon:
                        _isCameraEnabled ? Icons.videocam : Icons.videocam_off,
                    label: _isCameraEnabled ? 'Camera' : 'Camera off',
                    onPressed: _toggleCamera,
                    active: !_isCameraEnabled,
                  ),
                _controlButton(
                  icon: _isScreenSharing
                      ? Icons.stop_screen_share
                      : Icons.screen_share,
                  label: _isStartingScreenShare
                      ? 'Starting…'
                      : _isScreenSharing
                          ? 'Stop sharing'
                          : 'Share screen',
                  onPressed: _isStartingScreenShare
                      ? () async {}
                      : _isScreenSharing
                          ? _stopScreenSharing
                          : _startScreenSharing,
                  active: _isScreenSharing,
                ),
                _controlButton(
                  icon: _isSpeakerMode ? Icons.volume_up : Icons.hearing,
                  label: 'Speaker',
                  onPressed: _toggleSpeaker,
                  active: !_isSpeakerMode,
                ),
                _controlButton(
                  icon: Icons.call_end,
                  label: 'Hang up',
                  onPressed: _endCall,
                  active: true,
                  isHangup: true,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _sharedBoardBanner() {
    return GestureDetector(
      onTap: _openingSharedBoard ? null : _openSharedWhiteboard,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              const Color(0xFF00B4DB).withValues(alpha: 0.25),
              const Color(0xFF0083B0).withValues(alpha: 0.25),
            ],
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: const Color(0xFF00B4DB).withValues(alpha: 0.5),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.groups, color: Color(0xFF4DD0E1), size: 20),
            const SizedBox(width: 10),
            const Flexible(
              child: Text(
                'Shared whiteboard available — tap to open',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (_openingSharedBoard) ...[
              const SizedBox(width: 10),
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white70,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _controlButton({
    required IconData icon,
    required String label,
    required Future<void> Function() onPressed,
    bool active = false,
    bool isHangup = false,
  }) {
    final Color bgColor = isHangup
        ? const Color(0xFFE53935)
        : active
            ? const Color(0xFF00B4DB)
            : Colors.white.withValues(alpha: 0.12);

    final Color borderColor = isHangup
        ? const Color(0xFFE53935).withValues(alpha: 0.6)
        : active
                        ? const Color(0xFF00B4DB).withValues(alpha: 0.6)
            : Colors.white.withValues(alpha: 0.18);

    return GestureDetector(
      onTap: onPressed,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: bgColor,
              shape: BoxShape.circle,
              border: Border.all(color: borderColor, width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: (isHangup ? const Color(0xFFE53935) : const Color(0xFF00B4DB))
                      .withValues(alpha: active ? 0.35 : 0.12),
                  blurRadius: active ? 18 : 8,
                  spreadRadius: active ? 3 : 0,
                ),
              ],
            ),
            child: Icon(
              icon,
              color: Colors.white,
              size: 26,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 11,
              fontWeight: FontWeight.w500,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }

  String _initials(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '?';
    final parts = trimmed.split(RegExp(r'\s+'));
    if (parts.length == 1) {
      return parts.first.substring(0, 1).toUpperCase();
    }
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }
}

class _AnimatedStatusDot extends StatefulWidget {
  final bool connected;

  const _AnimatedStatusDot({required this.connected});

  @override
  State<_AnimatedStatusDot> createState() => _AnimatedStatusDotState();
}

class _AnimatedStatusDotState extends State<_AnimatedStatusDot>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color =
        widget.connected ? const Color(0xFF00E676) : const Color(0xFFFFC107);
    return FadeTransition(
      opacity: Tween<double>(begin: 0.4, end: 1.0).animate(
        CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
      ),
      child: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.6),
              blurRadius: 6,
              spreadRadius: 1,
            ),
          ],
        ),
      ),
    );
  }
}

class _LiveDot extends StatefulWidget {
  const _LiveDot();

  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.35, end: 1.0).animate(
        CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
      ),
      child: Container(
        width: 8,
        height: 8,
        decoration: const BoxDecoration(
          color: Color(0xFF00E676),
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}