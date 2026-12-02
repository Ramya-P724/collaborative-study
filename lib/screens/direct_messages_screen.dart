import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:record/record.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/call_invitation_service.dart';
import 'zego_call_screen.dart';

// =============================================================
// GLOBAL THEME CONSTANTS (Matching the Reference Image)
// =============================================================
class AppColors {
  static const Color background = Color(0xFF121212);
  static const Color surface = Color(0xFF1E1E1E);
  static const Color surfaceLight = Color(0xFF2C2C2C);
  static const Color primary = Color(0xFF9C7BFF); // Soft Purple
  static const Color secondary = Color(0xFF6C5CE7);
  static const Color accent = Color(0xFFA29BFE);
  static const Color textPrimary = Colors.white;
  static const Color textSecondary = Color(0xFFAAAAAA);
  static const Color bubbleMine = Color(0xFF2C2C2C);
  static const Color bubbleOther = Color(0xFF1E1E1E);
  static const Color divider = Color(0xFF2A2A2A);
}

/// Student directory and private one-to-one messaging.
class DirectMessagesScreen extends StatefulWidget {
  const DirectMessagesScreen({super.key});

  @override
  State<DirectMessagesScreen> createState() => _DirectMessagesScreenState();
}

class _DirectMessagesScreenState extends State<DirectMessagesScreen>
    with TickerProviderStateMixin {
  final SupabaseClient _db = Supabase.instance.client;
  final TextEditingController _search = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  List<Map<String, dynamic>> _students = [];
  bool _loading = true;
  String? _error;
  bool _isSearchFocused = false;

  late final AnimationController _fadeController;
  late final AnimationController _listItemController;
  late final Animation<double> _fadeAnimation;

  String? get _myId => _db.auth.currentUser?.id;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _listItemController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOut,
    );
    _fadeController.forward();
    _loadStudents();
  }

  @override
  void dispose() {
    _search.dispose();
    _scrollController.dispose();
    _fadeController.dispose();
    _listItemController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------
  // LOAD STUDENTS
  // ---------------------------------------------------------

  Future<void> _loadStudents() async {
    if (_myId == null) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Please sign in to message other students.';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final rows = await _db
          .from('profiles')
          .select('id, full_name, email')
          .neq('id', _myId!)
          .order('full_name');

      if (!mounted) return;

      setState(() {
        _students = (rows as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _loading = false;
      });

      _listItemController.forward(from: 0);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error =
            'Could not load students. Check your profiles table and permissions.\n$e';
      });
    }
  }

  // ---------------------------------------------------------
  // START A PRIVATE CHAT
  // ---------------------------------------------------------

  Future<void> _startChat(Map<String, dynamic> student) async {
    if (_myId == null) {
      _showMessage('Please sign in first.');
      return;
    }

    try {
      final result = await _db.rpc(
        'start_direct_conversation',
        params: {'peer_user_id': student['id'].toString()},
      );

      final conversationId = result.toString();

      if (!mounted) return;

      await Navigator.of(context).push(
        PageRouteBuilder<void>(
          transitionDuration: const Duration(milliseconds: 400),
          pageBuilder: (_, animation, __) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.1, 0),
                end: Offset.zero,
              ).animate(CurvedAnimation(
                parent: animation,
                curve: Curves.easeOutCubic,
              )),
              child: DirectChatScreen(
                conversationId: conversationId,
                peerId: student['id'].toString(),
                peerName: (student['full_name'] ?? student['email'] ?? 'Student')
                    .toString(),
              ),
            ),
          ),
        ),
      );
    } catch (e) {
      _showMessage(
        'Could not start the conversation. Check your start_direct_conversation SQL function.\n$e',
      );
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.surfaceLight,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  // ---------------------------------------------------------
  // STUDENT DIRECTORY UI
  // ---------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();

    final visibleStudents = _students.where((student) {
      final name = (student['full_name'] ?? '').toString();
      final email = (student['email'] ?? '').toString();
      return '$name $email'.toLowerCase().contains(query);
    }).toList();

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: [
            // Header / Search Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Row(
                children: [
                  Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: _isSearchFocused
                              ? AppColors.primary.withValues(alpha: 0.5)
                              : Colors.transparent,
                          width: 1.5,
                        ),
                        boxShadow: [
                          if (_isSearchFocused)
                            BoxShadow(
                              color: AppColors.primary.withValues(alpha: 0.15),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                        ],
                      ),
                      child: TextField(
                        controller: _search,
                        onChanged: (_) => setState(() {}),
                        onTap: () => setState(() => _isSearchFocused = true),
                        onTapOutside: (_) {
                          FocusScope.of(context).unfocus();
                          setState(() => _isSearchFocused = false);
                        },
                        style: const TextStyle(color: AppColors.textPrimary),
                        decoration: InputDecoration(
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            color: _isSearchFocused
                                ? AppColors.primary
                                : AppColors.textSecondary,
                          ),
                          hintText: 'Search students...',
                          hintStyle: const TextStyle(color: AppColors.textSecondary),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(vertical: 14),
                          suffixIcon: IconButton(
                            icon: const Icon(Icons.refresh_rounded,
                                color: AppColors.textSecondary),
                            onPressed: _loadStudents,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  // Create Group Button (Visual only)
                  Container(
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: IconButton(
                      icon: const Icon(Icons.group_add_rounded,
                          color: AppColors.textSecondary),
                      onPressed: () {},
                    ),
                  ),
                ],
              ),
            ),

            // Animated Content
            Expanded(
              child: FadeTransition(
                opacity: _fadeAnimation,
                child: _loading
                    ? const Center(
                        child: CircularProgressIndicator(color: AppColors.primary))
                    : _error != null
                        ? _buildErrorState()
                        : visibleStudents.isEmpty
                            ? _buildEmptyState()
                            : _buildStudentList(visibleStudents),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.info_outline_rounded,
                size: 48, color: AppColors.primary),
            const SizedBox(height: 16),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _loadStudents,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.people_outline_rounded, size: 56, color: Colors.grey.shade700),
          const SizedBox(height: 12),
          const Text(
            'No students found',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildStudentList(List<Map<String, dynamic>> visibleStudents) {
    return ListView.separated(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      itemCount: visibleStudents.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final student = visibleStudents[index];
        final name = (student['full_name'] ?? 'Student').toString();
        final email = (student['email'] ?? '').toString();

        final itemAnimation = CurvedAnimation(
          parent: _listItemController,
          curve: Interval(
            (index * 0.05).clamp(0.0, 1.0),
            ((index * 0.05) + 0.4).clamp(0.0, 1.0),
            curve: Curves.easeOutCubic,
          ),
        );

        return ScaleTransition(
          scale: Tween<double>(begin: 0.95, end: 1.0).animate(itemAnimation),
          child: FadeTransition(
            opacity: itemAnimation,
            child: _StudentCard(
              name: name,
              email: email,
              onTap: () => _startChat(student),
            ),
          ),
        );
      },
    );
  }
}

// =============================================================
// STUDENT CARD (Matching the Reference Image List)
// =============================================================
class _StudentCard extends StatefulWidget {
  const _StudentCard({
    required this.name,
    required this.email,
    required this.onTap,
  });

  final String name;
  final String email;
  final VoidCallback onTap;

  @override
  State<_StudentCard> createState() => _StudentCardState();
}

class _StudentCardState extends State<_StudentCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
    );
    _scaleAnimation = Tween<double>(begin: 1.0, end: 0.97).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Color _avatarColor(String name) {
    final colors = [
      const Color(0xFF9C7BFF),
      const Color(0xFF6C5CE7),
      const Color(0xFFA29BFE),
      const Color(0xFFE17055),
      const Color(0xFF00CEC9),
      const Color(0xFFFDCB6E),
    ];
    return colors[name.hashCode.abs() % colors.length];
  }

  @override
  Widget build(BuildContext context) {
    final avatarColor = _avatarColor(widget.name);
    final initial = widget.name.isNotEmpty ? widget.name[0].toUpperCase() : 'S';

    return ScaleTransition(
      scale: _scaleAnimation,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTapDown: (_) => _controller.forward(),
          onTapUp: (_) => _controller.reverse(),
          onTapCancel: () => _controller.reverse(),
          onTap: widget.onTap,
          splashColor: AppColors.primary.withValues(alpha: 0.1),
          highlightColor: AppColors.primary.withValues(alpha: 0.05),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: avatarColor.withValues(alpha: 0.3),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: CircleAvatar(
                    radius: 26,
                    backgroundColor: avatarColor,
                    child: Text(
                      initial,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 20,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.name,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        widget.email.isNotEmpty ? widget.email : 'Available',
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.chat_bubble_outline_rounded,
                    size: 20,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================
// PRIVATE CHAT SCREEN (Matching the Reference Image Chat)
// =============================================================
class DirectChatScreen extends StatefulWidget {
  const DirectChatScreen({
    super.key,
    required this.conversationId,
    required this.peerId,
    required this.peerName,
  });
  final String conversationId;
  final String peerId;
  final String peerName;

  @override
  State<DirectChatScreen> createState() => _DirectChatScreenState();
}

class _DirectChatScreenState extends State<DirectChatScreen> {
  static const String _bucket = 'direct-chat-media';
  final SupabaseClient _db = Supabase.instance.client;
  final CallInvitationService _callService = CallInvitationService();
  final TextEditingController _message = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final FocusNode _messageFocus = FocusNode();
  final ImagePicker _imagePicker = ImagePicker();
  final AudioRecorder _recorder = AudioRecorder();
  final AudioPlayer _audioPlayer = AudioPlayer();

  List<Map<String, dynamic>> _messages = [];
  bool _loading = true, _sending = false, _startingCall = false, _recording = false;
  String? _playingId;
  RealtimeChannel? _channel;
  String? get _myId => _db.auth.currentUser?.id;

  @override
  void initState() {
    super.initState();
    _loadMessages();
    _subscribeToMessages();
    _audioPlayer.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playingId = null);
    });
  }

  @override
  void dispose() {
    final channel = _channel;
    if (channel != null) _db.removeChannel(channel);
    _message.dispose();
    _scroll.dispose();
    _messageFocus.dispose();
    _recorder.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  Future<void> _startCall({required bool isVideoCall}) async {
    if (_myId == null || _startingCall) return;
    setState(() => _startingCall = true);
    String? invitationId;
    try {
      final roomId = 'call_${DateTime.now().microsecondsSinceEpoch}_$_myId';
      final invitation = await _callService.createInvitation(
          receiverId: widget.peerId,
          roomId: roomId,
          callType: isVideoCall ? 'video' : 'audio');
      invitationId = invitation['id']?.toString();
      if (invitationId == null || invitationId.isEmpty)
        throw Exception('Missing call invitation ID.');
      _showError(isVideoCall
          ? 'Video call invitation sent. Waiting for response...'
          : 'Audio call invitation sent. Waiting for response...');
      final status = await _waitForCallResponse(invitationId);
      if (!mounted) return;
      if (status == 'accepted') {
        await Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => ZegoCallScreen(
                roomId: roomId,
                otherUserName: widget.peerName,
                isVideoCall: isVideoCall)));
      } else if (status == 'declined') {
        _showError('${widget.peerName} declined the call.');
      } else if (status == 'ended' || status == 'missed') {
        _showError('The call was cancelled or not answered.');
      } else {
        await _callService.endInvitation(invitationId);
        _showError('No answer. Please try again.');
      }
    } catch (e) {
      if (mounted) _showError('Could not start the call: $e');
    } finally {
      if (mounted) setState(() => _startingCall = false);
    }
  }

  Future<String> _waitForCallResponse(String id) async {
    final watch = Stopwatch()..start();
    while (watch.elapsed < const Duration(seconds: 45)) {
      if (!mounted) return 'ended';
      final invitation = await _callService.getInvitation(id);
      final status = invitation?['status']?.toString();
      if (['accepted', 'declined', 'ended', 'missed'].contains(status)) {
        return status!;
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    return 'timeout';
  }

  Future<void> _loadMessages() async {
    try {
      final rows = await _db
          .from('direct_messages')
          .select(
              'id,conversation_id,sender_id,content,created_at,message_type,storage_path,file_name,mime_type,file_size')
          .eq('conversation_id', widget.conversationId)
          .order('created_at');
      if (!mounted) return;
      setState(() {
        _messages = List<Map<String, dynamic>>.from(rows);
        _loading = false;
      });
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showError('Could not load messages: $e');
    }
  }

  void _subscribeToMessages() {
    _channel = _db
        .channel('direct-chat-${widget.conversationId}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'direct_messages',
          filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'conversation_id',
              value: widget.conversationId),
          callback: (_) => _loadMessages(),
        )
        .subscribe();
  }

  Future<void> _send() async {
    final content = _message.text.trim();
    if (content.isEmpty || _myId == null || _sending) return;
    setState(() => _sending = true);
    try {
      await _insertMessage(content: content, type: 'text');
      _message.clear();
    } catch (e) {
      _showError('Message could not be sent: $e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _insertMessage(
      {required String content,
      required String type,
      String? path,
      String? name,
      String? mime,
      int? size}) async {
    if (_myId == null) throw Exception('Please sign in first.');
    if (content.trim().isEmpty) throw Exception('Message cannot be empty.');
    await _db.from('direct_messages').insert({
      'conversation_id': widget.conversationId,
      'sender_id': _myId,
      'content': content.trim(),
      'message_type': type,
      'storage_path': path,
      'file_name': name,
      'mime_type': mime,
      'file_size': size,
    });
    await _loadMessages();
  }

  String _safeName(String name) => name
      .split('/')
      .last
      .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');

  Future<void> _upload(
      Uint8List bytes, String originalName, String type, String mime) async {
    if (_myId == null) {
      _showError('Please sign in first.');
      return;
    }
    if (bytes.isEmpty) {
      _showError('Selected file is empty.');
      return;
    }
    if (_sending) return;
    setState(() => _sending = true);
    final name = _safeName(originalName);
    final path =
        '${widget.conversationId}/$_myId/${DateTime.now().microsecondsSinceEpoch}_$name';
    try {
      await _db.storage.from(_bucket).uploadBinary(path, bytes,
          fileOptions: FileOptions(contentType: mime));
      final label = switch (type) {
        'image' => '[Image]',
        'audio' => '[Voice message]',
        'video' => '[Video]',
        _ => '[File]'
      };
      await _insertMessage(
          content: label,
          type: type,
          path: path,
          name: name,
          mime: mime,
          size: bytes.length);
    } catch (e) {
      try {
        await _db.storage.from(_bucket).remove([path]);
      } catch (_) {}
      _showError('Attachment upload failed: $e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final file = await _imagePicker.pickImage(source: source, imageQuality: 85);
      if (file != null) {
        await _upload(
            await file.readAsBytes(), file.name, 'image', file.mimeType ?? 'image/jpeg');
      }
    } catch (e) {
      _showError('Image selection failed: $e');
    }
  }

  Future<void> _pickFile({bool videoOnly = false}) async {
    try {
      final picked =
          await FilePicker.pickFile(type: videoOnly ? FileType.video : FileType.any);
      if (picked == null) return;
      final name = picked.name;
      final ext = p.extension(name).toLowerCase();
      final isVideo = videoOnly || ['.mp4', '.mov', '.m4v', '.webm'].contains(ext);
      final bytes = await picked.readAsBytes();
      await _upload(bytes, name, isVideo ? 'video' : 'file', _mimeType(ext, isVideo));
    } catch (e) {
      _showError('File selection failed: $e');
    }
  }

  String _mimeType(String ext, bool video) {
    if (video) {
      return ext == '.mov'
          ? 'video/quicktime'
          : ext == '.webm'
              ? 'video/webm'
              : 'video/mp4';
    }
    const types = <String, String>{
      '.pdf': 'application/pdf',
      '.doc': 'application/msword',
      '.docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      '.ppt': 'application/vnd.ms-powerpoint',
      '.pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      '.xls': 'application/vnd.ms-excel',
      '.xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      '.txt': 'text/plain',
      '.csv': 'text/csv',
      '.zip': 'application/zip'
    };
    return types[ext] ?? 'application/octet-stream';
  }

  Future<void> _attachmentOptions() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(top: 12, bottom: 20),
                decoration: BoxDecoration(
                  color: Colors.grey.shade600,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Wrap(
                children: [
                  _buildAttachmentOption(Icons.photo_library_rounded, 'Gallery', 'gallery', ctx),
                  _buildAttachmentOption(Icons.camera_alt_rounded, 'Camera', 'camera', ctx),
                  _buildAttachmentOption(Icons.description_rounded, 'Document', 'file', ctx),
                  _buildAttachmentOption(Icons.video_file_rounded, 'Video', 'video', ctx),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'gallery') await _pickImage(ImageSource.gallery);
    if (choice == 'camera') await _pickImage(ImageSource.camera);
    if (choice == 'file') await _pickFile();
    if (choice == 'video') await _pickFile(videoOnly: true);
  }

  Widget _buildAttachmentOption(
      IconData icon, String label, String value, BuildContext ctx) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.pop(ctx, value),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: AppColors.primary, size: 28),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _recordVoice() async {
    try {
      if (_recording) {
        final path = await _recorder.stop();
        if (mounted) setState(() => _recording = false);
        if (path == null) return;
        final file = File(path);
        if (await file.exists()) {
          await _upload(
              await file.readAsBytes(), p.basename(path), 'audio', 'audio/mp4');
          try {
            await file.delete();
          } catch (_) {}
        }
      } else {
        if (!await _recorder.hasPermission()) {
          _showError('Microphone permission is required.');
          return;
        }
        final path =
            '${Directory.systemTemp.path}/direct_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
        await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc),
            path: path);
        if (mounted) setState(() => _recording = true);
      }
    } catch (e) {
      if (mounted) setState(() => _recording = false);
      _showError('Voice message failed: $e');
    }
  }

  Future<String?> _signedUrl(String? path) async {
    if (path == null || path.isEmpty) return null;
    try {
      return await _db.storage.from(_bucket).createSignedUrl(path, 3600);
    } catch (e) {
      debugPrint('Signed URL error: $e');
      return null;
    }
  }

  Future<void> _playAudio(Map<String, dynamic> msg) async {
    final id = msg['id'].toString();
    try {
      if (_playingId == id) {
        await _audioPlayer.pause();
        if (mounted) setState(() => _playingId = null);
        return;
      }
      final url = await _signedUrl(msg['storage_path']?.toString());
      if (url == null) throw Exception('Audio is unavailable.');
      await _audioPlayer.stop();
      await _audioPlayer.play(UrlSource(url));
      if (mounted) setState(() => _playingId = id);
    } catch (e) {
      _showError('Could not play voice message: $e');
    }
  }

  Future<void> _openFile(Map<String, dynamic> msg) async {
    final url = await _signedUrl(msg['storage_path']?.toString());
    if (url == null) {
      _showError('Cannot access attachment. Check Storage policies.');
      return;
    }
    final uri = Uri.tryParse(url);
    if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      _showError('Could not open attachment.');
    }
  }

  Future<void> _editMessage(Map<String, dynamic> msg) async {
    if (msg['sender_id']?.toString() != _myId ||
        (msg['message_type'] ?? 'text') != 'text') return;
    final controller = TextEditingController(text: msg['content']?.toString() ?? '');
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Edit message', style: TextStyle(color: AppColors.textPrimary)),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 4,
          style: const TextStyle(color: AppColors.textPrimary),
          decoration: InputDecoration(
            filled: true,
            fillColor: AppColors.background,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: AppColors.textSecondary)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value.isEmpty) return;
    try {
      await _db
          .from('direct_messages')
          .update({'content': value})
          .eq('id', msg['id'])
          .eq('sender_id', _myId!);
      await _loadMessages();
    } catch (e) {
      _showError('Could not edit message: $e');
    }
  }

  Future<void> _deleteMessage(Map<String, dynamic> msg) async {
    if (msg['sender_id']?.toString() != _myId) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Delete message?', style: TextStyle(color: AppColors.textPrimary)),
        content: const Text('This message will be deleted.',
            style: TextStyle(color: AppColors.textSecondary)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: AppColors.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      final path = msg['storage_path']?.toString();
      if (path != null && path.isNotEmpty) {
        await _db.storage.from(_bucket).remove([path]);
      }
      await _db
          .from('direct_messages')
          .delete()
          .eq('id', msg['id'])
          .eq('sender_id', _myId!);
      await _loadMessages();
    } catch (e) {
      _showError('Could not delete message: $e');
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      }
    });
  }

  void _showError(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.surfaceLight,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ));
  }

  bool _differentDay(String? a, String? b) {
    if (a == null || b == null) return false;
    try {
      final x = DateTime.parse(a).toLocal(), y = DateTime.parse(b).toLocal();
      return x.year != y.year || x.month != y.month || x.day != y.day;
    } catch (_) {
      return false;
    }
  }

  String _time(dynamic v) {
    try {
      final d = DateTime.parse(v.toString()).toLocal();
      final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
      return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour >= 12 ? 'PM' : 'AM'}';
    } catch (_) {
      return '';
    }
  }

  Widget _messageContent(Map<String, dynamic> msg, Color textColor) {
    final type = (msg['message_type'] ?? 'text').toString();
    final path = msg['storage_path']?.toString();
    if (type == 'text' || path == null || path.isEmpty) {
      return Text(
        msg['content']?.toString() ?? '',
        style: TextStyle(color: textColor, fontSize: 15, height: 1.4),
      );
    }
    if (type == 'image') {
      return FutureBuilder<String?>(
        future: _signedUrl(path),
        builder: (ctx, s) {
          if (s.connectionState != ConnectionState.done) {
            return const SizedBox(
                width: 180,
                height: 120,
                child: Center(
                    child: CircularProgressIndicator(color: AppColors.primary)));
          }
          if (s.data == null) {
            return Text('Image unavailable', style: TextStyle(color: textColor));
          }
          return GestureDetector(
            onTap: () => _openFile(msg),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                s.data!,
                width: 220,
                height: 180,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) =>
                    Text('Image unavailable', style: TextStyle(color: textColor)),
              ),
            ),
          );
        },
      );
    }
    if (type == 'audio') {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            onPressed: () => _playAudio(msg),
            icon: Icon(
              _playingId == msg['id'].toString()
                  ? Icons.pause_circle_filled
                  : Icons.play_circle_fill,
              color: textColor,
              size: 32,
            ),
          ),
          const SizedBox(width: 4),
          Text('Voice message',
              style: TextStyle(color: textColor, fontSize: 15)),
        ],
      );
    }
    return InkWell(
      onTap: () => _openFile(msg),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(type == 'video' ? Icons.video_file_rounded : Icons.insert_drive_file_rounded,
              color: textColor),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              msg['file_name']?.toString() ?? (type == 'video' ? 'Video' : 'Document'),
              style: TextStyle(color: textColor, fontSize: 15),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.open_in_new, color: textColor, size: 16),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: AppColors.surface,
        titleSpacing: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              color: AppColors.textPrimary, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Row(
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: AppColors.primary,
              child: Text(
                widget.peerName.isNotEmpty ? widget.peerName[0].toUpperCase() : 'S',
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.peerName,
                    style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const Text(
                    'Online',
                    style: TextStyle(color: AppColors.textSecondary, fontSize: 11),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          _CallActionButton(
            icon: Icons.call_rounded,
            tooltip: 'Audio call',
            color: Colors.greenAccent,
            enabled: !_startingCall,
            onPressed: () => _startCall(isVideoCall: false),
          ),
          _CallActionButton(
            icon: Icons.videocam_rounded,
            tooltip: 'Video call',
            color: AppColors.primary,
            enabled: !_startingCall,
            onPressed: () => _startCall(isVideoCall: true),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(color: AppColors.primary))
                : _messages.isEmpty
                    ? Center(
                        child: Text(
                          'Say hello to start the conversation',
                          style: TextStyle(color: Colors.grey.shade500),
                        ),
                      )
                    : ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                        itemCount: _messages.length,
                        itemBuilder: (ctx, i) {
                          final msg = _messages[i];
                          final mine = msg['sender_id']?.toString() == _myId;
                          final showDate = i == 0 ||
                              _differentDay(
                                  _messages[i - 1]['created_at']?.toString(),
                                  msg['created_at']?.toString());

                          return Column(
                            children: [
                              if (showDate)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 16),
                                  child: Text(
                                    _time(msg['created_at']),
                                    style: const TextStyle(
                                        color: AppColors.textSecondary, fontSize: 12),
                                  ),
                                ),
                              Align(
                                alignment: mine
                                    ? Alignment.centerRight
                                    : Alignment.centerLeft,
                                child: GestureDetector(
                                  onLongPress: mine
                                      ? () => showModalBottomSheet<void>(
                                            context: context,
                                            backgroundColor: Colors.transparent,
                                            builder: (ctx) => Container(
                                              decoration: const BoxDecoration(
                                                color: AppColors.surface,
                                                borderRadius: BorderRadius.vertical(
                                                    top: Radius.circular(24)),
                                              ),
                                              child: SafeArea(
                                                child: Wrap(
                                                  children: [
                                                    if ((msg['message_type'] ??
                                                            'text') ==
                                                        'text')
                                                      ListTile(
                                                        leading: const Icon(
                                                            Icons.edit_rounded,
                                                            color: AppColors
                                                                .textPrimary),
                                                        title: const Text('Edit message',
                                                            style: TextStyle(
                                                                color: AppColors
                                                                    .textPrimary)),
                                                        onTap: () {
                                                          Navigator.pop(ctx);
                                                          _editMessage(msg);
                                                        },
                                                      ),
                                                    ListTile(
                                                      leading: const Icon(
                                                          Icons.delete_outline_rounded,
                                                          color: Colors.redAccent),
                                                      title: const Text('Delete message',
                                                          style: TextStyle(
                                                              color: Colors.redAccent)),
                                                      onTap: () {
                                                        Navigator.pop(ctx);
                                                        _deleteMessage(msg);
                                                      },
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          )
                                      : null,
                                  child: Container(
                                    constraints: BoxConstraints(
                                        maxWidth:
                                            MediaQuery.of(context).size.width * 0.78),
                                    margin: const EdgeInsets.symmetric(vertical: 4),
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: mine
                                          ? AppColors.primary.withValues(alpha: 0.9)
                                          : AppColors.surface,
                                      borderRadius: BorderRadius.only(
                                        topLeft: const Radius.circular(20),
                                        topRight: const Radius.circular(20),
                                        bottomLeft: mine
                                            ? const Radius.circular(20)
                                            : const Radius.circular(4),
                                        bottomRight: mine
                                            ? const Radius.circular(4)
                                            : const Radius.circular(20),
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(alpha: 0.1),
                                          blurRadius: 8,
                                          offset: const Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        _messageContent(
                                          msg,
                                          mine ? Colors.white : AppColors.textPrimary,
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          _time(msg['created_at']),
                                          style: TextStyle(
                                            color: mine
                                                ? Colors.white.withValues(alpha: 0.7)
                                                : AppColors.textSecondary,
                                            fontSize: 10,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
          ),
          if (_recording)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 8),
              color: Colors.redAccent.withValues(alpha: 0.1),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.mic, color: Colors.redAccent, size: 16),
                  SizedBox(width: 8),
                  Text(
                    'Recording… press stop to send',
                    style: TextStyle(color: Colors.redAccent, fontSize: 13),
                  ),
                ],
              ),
            ),
          Container(
            decoration: BoxDecoration(
              color: AppColors.surface,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.2),
                  blurRadius: 12,
                  offset: const Offset(0, -4),
                ),
              ],
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    IconButton(
                      onPressed: _sending || _recording ? null : _attachmentOptions,
                      icon: const Icon(Icons.add_circle_outline_rounded,
                          color: AppColors.textSecondary, size: 28),
                    ),
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          color: AppColors.background,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: TextField(
                          controller: _message,
                          focusNode: _messageFocus,
                          minLines: 1,
                          maxLines: 5,
                          textInputAction: TextInputAction.send,
                          style: const TextStyle(color: AppColors.textPrimary),
                          onSubmitted: (_) => _send(),
                          decoration: const InputDecoration(
                            hintText: 'Message...',
                            hintStyle: TextStyle(color: AppColors.textSecondary),
                            border: InputBorder.none,
                            contentPadding: EdgeInsets.symmetric(
                                horizontal: 20, vertical: 12),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      onPressed: _sending ? null : _recordVoice,
                      icon: Icon(
                        _recording ? Icons.stop_circle_rounded : Icons.mic_none_rounded,
                        color: _recording ? Colors.redAccent : AppColors.textSecondary,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 4),
                    _SendButton(sending: _sending, onPressed: _send),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================
// SEND BUTTON (Animated)
// =============================================================
class _SendButton extends StatefulWidget {
  const _SendButton({required this.sending, required this.onPressed});

  final bool sending;
  final VoidCallback onPressed;

  @override
  State<_SendButton> createState() => _SendButtonState();
}

class _SendButtonState extends State<_SendButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 120),
    );
    _scale = Tween<double>(begin: 1.0, end: 0.9).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: _scale,
      child: GestureDetector(
        onTapDown: (_) => _controller.forward(),
        onTapUp: (_) => _controller.reverse(),
        onTapCancel: () => _controller.reverse(),
        onTap: widget.sending ? null : widget.onPressed,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: widget.sending
                  ? [
                      AppColors.primary.withValues(alpha: 0.4),
                      AppColors.primary.withValues(alpha: 0.3),
                    ]
                  : [
                      AppColors.primary,
                      AppColors.secondary,
                    ],
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.3),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: widget.sending
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                )
              : const Icon(Icons.send_rounded, color: Colors.white, size: 22),
        ),
      ),
    );
  }
}

// =============================================================
// CALL ACTION BUTTON (App Bar)
// =============================================================
class _CallActionButton extends StatefulWidget {
  const _CallActionButton({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.enabled,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  State<_CallActionButton> createState() => _CallActionButtonState();
}

class _CallActionButtonState extends State<_CallActionButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 120),
    );
    _scale = Tween<double>(begin: 1.0, end: 0.85).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: ScaleTransition(
        scale: _scale,
        child: GestureDetector(
          onTapDown: widget.enabled ? (_) => _controller.forward() : null,
          onTapUp: widget.enabled ? (_) => _controller.reverse() : null,
          onTapCancel: () => _controller.reverse(),
          onTap: widget.enabled ? widget.onPressed : null,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 200),
            opacity: widget.enabled ? 1.0 : 0.4,
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 4),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.color.withValues(alpha: 0.12),
              ),
              child: Icon(widget.icon, color: widget.color, size: 22),
            ),
          ),
        ),
      ),
    );
  }
}