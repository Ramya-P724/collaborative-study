import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'whiteboard_screen.dart';

class GroupChatScreen extends StatefulWidget {
  final Map<String, dynamic> group;
  const GroupChatScreen({super.key, required this.group});

  @override
  State<GroupChatScreen> createState() => _GroupChatScreenState();
}

class _GroupChatScreenState extends State<GroupChatScreen> {
  static const String _bucket = 'group-chat-media';
  final SupabaseClient _db = Supabase.instance.client;
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  final _imagePicker = ImagePicker();
  final _recorder = AudioRecorder();
  final _audioPlayer = AudioPlayer();

  List<Map<String, dynamic>> _messages = [];
  bool _loading = true;
  bool _sending = false;
  bool _recording = false;
  String? _playingId;
  RealtimeChannel? _channel;

  dynamic get _groupId => widget.group['id'];
  String? get _userId => _db.auth.currentUser?.id;
  String get _groupName => widget.group['name']?.toString() ?? 'Study Group';

  @override
  void initState() {
    super.initState();
    _messageController.addListener(_onTextChanged);
    _audioPlayer.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playingId = null);
    });
    _loadMessages();
    _channel = _db.channel('group-chat-${_groupId.toString()}')
      .onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'group_messages',
        filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'group_id', value: _groupId),
        callback: (_) => _loadMessages(),
      ).subscribe();
  }

  void _onTextChanged() { if (mounted) setState(() {}); }

  Future<void> _loadMessages() async {
    try {
      final response = await _db.from('group_messages')
        .select('id,group_id,sender_id,content,created_at,message_type,storage_path,file_name,mime_type')
        .eq('group_id', _groupId).order('created_at', ascending: true);
      final rows = List<Map<String, dynamic>>.from(response);
      final senderIds = rows.map((m) => m['sender_id']?.toString()).whereType<String>().toSet().toList();
      final profiles = <String, Map<String, dynamic>>{};
      if (senderIds.isNotEmpty) {
        try {
          final profileRows = await _db.from('profiles').select('id,full_name,role').inFilter('id', senderIds);
          for (final row in List<Map<String, dynamic>>.from(profileRows)) {
            final id = row['id']?.toString();
            if (id != null) profiles[id] = row;
          }
        } catch (e) { debugPrint('Profile lookup failed: $e'); }
      }
      final messages = rows.map((m) => <String, dynamic>{...m, 'sender_profile': profiles[m['sender_id']?.toString() ?? '']}).toList();
      if (!mounted) return;
      setState(() { _messages = messages; _loading = false; });
      _scrollToBottom();
    } catch (e) {
      debugPrint('Load messages failed: $e');
      if (!mounted) return;
      setState(() => _loading = false);
      _show('Could not load messages: $e');
    }
  }

  Future<void> _insertMessage({required String content, String type = 'text', String? path, String? name, String? mime}) async {
    final user = _db.auth.currentUser;
    if (user == null) throw Exception('Please log in first.');
    if (content.trim().isEmpty) throw Exception('Message content cannot be empty.');
    const allowedTypes = {'text', 'image', 'audio', 'file', 'video'};
    if (!allowedTypes.contains(type)) {
      throw Exception('Unsupported message type: $type');
    }
    await _db.from('group_messages').insert({
      'group_id': _groupId,
      'sender_id': user.id,
      'content': content.trim(),
      'message_type': type,
      'storage_path': path,
      'file_name': name,
      'mime_type': mime,
    });
    await _loadMessages();
  }

  Future<void> _sendText() async {
    final text = _messageController.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await _insertMessage(content: text);
      _messageController.clear();
    } catch (e) { _show('Could not send message: $e'); }
    finally { if (mounted) setState(() => _sending = false); }
  }

  String _cleanName(String name) => p.basename(name).replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');

  Future<void> _uploadBytes(Uint8List bytes, String originalName, String type, String mime) async {
    final user = _db.auth.currentUser;
    if (user == null) { _show('Please log in first.'); return; }
    if (bytes.isEmpty) { _show('Selected file is empty.'); return; }
    setState(() => _sending = true);
    final name = _cleanName(originalName);
    final path = '$_groupId/${user.id}/${DateTime.now().microsecondsSinceEpoch}_$name';
    try {
      await _db.storage.from(_bucket).uploadBinary(path, bytes, fileOptions: FileOptions(contentType: mime));
      final label = switch (type) {
        'image' => '[Image]',
        'audio' => '[Voice message]',
        'video' => '[Video]',
        'file' => '[Document]',
        _ => '[Attachment]',
      };
      await _insertMessage(content: label, type: type, path: path, name: name, mime: mime);
    } catch (e) {
      try { await _db.storage.from(_bucket).remove([path]); } catch (_) {}
      _show('Upload failed: $e');
    } finally { if (mounted) setState(() => _sending = false); }
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final XFile? file = await _imagePicker.pickImage(source: source, imageQuality: 85);
      if (file == null) return;
      await _uploadBytes(await file.readAsBytes(), file.name, 'image', file.mimeType ?? 'image/jpeg');
    } catch (e) { _show('Image selection failed: $e'); }
  }

  Future<void> _pickFile({bool videoOnly = false}) async {
    try {
      // file_picker v12+ uses the static pickFile() API.
      final PlatformFile? picked = await FilePicker.pickFile(
        type: FileType.any,
      );
      if (picked == null) return;

      final name = picked.name;
      final ext = p.extension(name).toLowerCase();
      const videoExtensions = ['.mp4', '.mov', '.m4v', '.webm'];
      final isVideo = videoExtensions.contains(ext);

      if (videoOnly && !isVideo) {
        _show('Please select a video file (MP4, MOV, M4V or WEBM).');
        return;
      }
      if (!videoOnly && isVideo) {
        _show('Please use the Video option to upload a video.');
        return;
      }

      final Uint8List bytes = await picked.readAsBytes();
      await _uploadBytes(
        bytes,
        name,
        isVideo ? 'video' : 'file',
        _mimeType(ext, isVideo),
      );
    } catch (e) {
      _show('File selection failed: $e');
    }
  }

  String _mimeType(String ext, bool video) {
    if (video) return ext == '.mov' ? 'video/quicktime' : ext == '.webm' ? 'video/webm' : 'video/mp4';
    const types = <String, String>{
      '.pdf':'application/pdf', '.doc':'application/msword',
      '.docx':'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      '.ppt':'application/vnd.ms-powerpoint',
      '.pptx':'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      '.xls':'application/vnd.ms-excel',
      '.xlsx':'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      '.txt':'text/plain', '.csv':'text/csv', '.zip':'application/zip',
    };
    return types[ext] ?? 'application/octet-stream';
  }

  Future<void> _showAttachmentOptions() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: isDark ? Colors.white24 : Colors.black12,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _attachmentOption(sheetContext, Icons.photo_rounded, 'Gallery', 'gallery', const Color(0xFF4F46E5)),
                    _attachmentOption(sheetContext, Icons.camera_alt_rounded, 'Camera', 'camera', const Color(0xFF10B981)),
                    _attachmentOption(sheetContext, Icons.description_rounded, 'Document', 'document', const Color(0xFFF59E0B)),
                    _attachmentOption(sheetContext, Icons.videocam_rounded, 'Video', 'video', const Color(0xFFEF4444)),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
    if (!mounted || selected == null) return;
    switch (selected) {
      case 'gallery': await _pickImage(ImageSource.gallery); break;
      case 'camera': await _pickImage(ImageSource.camera); break;
      case 'document': await _pickFile(); break;
      case 'video': await _pickFile(videoOnly: true); break;
    }
  }

  Widget _attachmentOption(
    BuildContext ctx,
    IconData icon,
    String label,
    String value,
    Color color,
  ) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => Navigator.pop(ctx, value),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: color.withOpacity(.12),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(icon, color: color, size: 26),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _startRecording() async {
    try {
      if (!await _recorder.hasPermission()) { _show('Microphone permission is required.'); return; }
      final path = '${Directory.systemTemp.path}/group_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc), path: path);
      if (mounted) setState(() => _recording = true);
    } catch (e) { _show('Could not start recording: $e'); }
  }

  Future<void> _stopRecordingAndSend() async {
    try {
      final path = await _recorder.stop();
      if (mounted) setState(() => _recording = false);
      if (path == null) return;
      final file = File(path);
      if (!await file.exists()) return;
      await _uploadBytes(await file.readAsBytes(), p.basename(path), 'audio', 'audio/mp4');
      try { await file.delete(); } catch (_) {}
    } catch (e) {
      if (mounted) setState(() => _recording = false);
      _show('Voice message failed: $e');
    }
  }

  Future<String?> _signedUrl(String? path) async {
    if (path == null || path.isEmpty) return null;
    try { return await _db.storage.from(_bucket).createSignedUrl(path, 3600); }
    catch (e) { debugPrint('Storage URL failed: $e'); return null; }
  }

  Future<void> _openAttachment(Map<String, dynamic> message) async {
    final url = await _signedUrl(message['storage_path']?.toString());
    if (url == null) { _show('Cannot access attachment. Check Storage policies.'); return; }
    final uri = Uri.tryParse(url);
    if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) _show('Could not open attachment.');
  }

  Future<void> _playVoice(Map<String, dynamic> message) async {
    final id = message['id'].toString();
    try {
      if (_playingId == id) {
        await _audioPlayer.pause();
        if (mounted) setState(() => _playingId = null);
        return;
      }
      final url = await _signedUrl(message['storage_path']?.toString());
      if (url == null) throw Exception('Voice file is unavailable.');
      await _audioPlayer.stop();
      await _audioPlayer.play(UrlSource(url));
      if (mounted) setState(() => _playingId = id);
    } catch (e) { _show('Could not play voice message: $e'); }
  }

  Future<void> _deleteMessage(Map<String, dynamic> message) async {
    if (message['sender_id']?.toString() != _userId) return;
    final confirmed = await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(
      title: const Text('Delete message?'), content: const Text('This message will be deleted.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Delete')),
      ],
    ));
    if (confirmed != true) return;
    try {
      final path = message['storage_path']?.toString();
      if (path != null && path.isNotEmpty) await _db.storage.from(_bucket).remove([path]);
      await _db.from('group_messages').delete().eq('id', message['id']).eq('sender_id', _userId!);
      await _loadMessages();
    } catch (e) { _show('Could not delete message: $e'); }
  }

  Future<void> _openWhiteboard() async {
    final user = _db.auth.currentUser;
    if (user == null) { _show('Please log in first.'); return; }
    try {
      final rows = await _db.from('whiteboards').select('id,title').eq('board_type', 'group').eq('group_id', _groupId).order('created_at', ascending: false).limit(1);
      Map<String, dynamic> board;
      if (rows.isNotEmpty) {
        board = Map<String, dynamic>.from(rows.first);
      } else {
        board = await _db.from('whiteboards').insert({
          'title': '$_groupName Whiteboard', 'board_type': 'group', 'group_id': _groupId, 'created_by': user.id,
        }).select('id,title').single();
      }
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => WhiteboardScreen(boardId: board['id'].toString(), boardTitle: board['title']?.toString() ?? 'Group Whiteboard')));
    } catch (e) { _show('Could not open whiteboard: $e'); }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.animateTo(_scrollController.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    });
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(SnackBar(content: Text(message)));
  }

  String _formatTime(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (date == null) return '';
    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    return '$hour:${date.minute.toString().padLeft(2, '0')} ${date.hour >= 12 ? 'PM' : 'AM'}';
  }

  // ─────────────────────────────────────────────────────────────
  //  MESSAGE BODY (logic preserved, styling enhanced)
  // ─────────────────────────────────────────────────────────────
  Widget _messageBody(Map<String, dynamic> message) {
    final type = message['message_type']?.toString() ?? 'text';
    final path = message['storage_path']?.toString();
    if (path == null || path.isEmpty || type == 'text') {
      return Text(
        message['content']?.toString() ?? '',
        style: const TextStyle(color: Colors.white, fontSize: 14.5, height: 1.35),
      );
    }
    if (type == 'image') {
      return FutureBuilder<String?>(future: _signedUrl(path), builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: const SizedBox(
              width: 180,
              height: 120,
              child: Center(child: CircularProgressIndicator(color: Colors.white)),
            ),
          );
        }
        if (snapshot.hasError || snapshot.data == null) {
          return const Text('Image unavailable', style: TextStyle(color: Colors.white));
        }
        return GestureDetector(
          onTap: () => _openAttachment(message),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.network(
              snapshot.data!,
              width: 220,
              height: 180,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const Text(
                'Image unavailable',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ),
        );
      });
    }
    if (type == 'audio') {
      final playing = _playingId == message['id'].toString();
      return Row(mainAxisSize: MainAxisSize.min, children: [
        Material(
          color: Colors.white.withOpacity(.2),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => _playVoice(message),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(
                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                color: Colors.white,
                size: 20,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        const Text('Voice message', style: TextStyle(color: Colors.white, fontSize: 13.5)),
      ]);
    }
    return InkWell(
      onTap: () => _openAttachment(message),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(.15),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(
            type == 'video' ? Icons.videocam_rounded : Icons.insert_drive_file_rounded,
            color: Colors.white,
            size: 22,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              message['file_name']?.toString() ?? type,
              style: const TextStyle(color: Colors.white, fontSize: 13.5),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 6),
          const Icon(Icons.open_in_new_rounded, color: Colors.white70, size: 14),
        ]),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────
  //  BUILD
  // ─────────────────────────────────────────────────────────────
  @override
  void dispose() {
    if (_channel != null) _db.removeChannel(_channel!);
    _messageController.removeListener(_onTextChanged);
    _messageController.dispose();
    _scrollController.dispose();
    _recorder.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9);

    return Scaffold(
      backgroundColor: bg,
      appBar: _buildAppBar(isDark),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _messages.isEmpty
                    ? _buildEmptyState(isDark)
                    : ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
                        itemCount: _messages.length,
                        itemBuilder: (_, index) {
                          final showDateHeader = _shouldShowDateHeader(index);
                          return Column(
                            children: [
                              if (showDateHeader)
                                _buildDateDivider(
                                  _messages[index]['created_at'],
                                  isDark,
                                ),
                              _buildMessage(_messages[index]),
                            ],
                          );
                        },
                      ),
          ),
          if (_recording) _buildRecordingBanner(),
          _buildInputBar(isDark),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────
  //  APP BAR
  // ─────────────────────────────────────────────────────────────
  PreferredSizeWidget _buildAppBar(bool isDark) {
    return AppBar(
      elevation: 0,
      scrolledUnderElevation: 2,
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      foregroundColor: isDark ? Colors.white : const Color(0xFF1E293B),
      titleSpacing: 0,
      title: Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: const Color(0xFF4F46E5).withOpacity(.15),
            child: Text(
              _groupName.isNotEmpty ? _groupName[0].toUpperCase() : 'G',
              style: const TextStyle(
                color: Color(0xFF4F46E5),
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _groupName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  _messages.isEmpty ? 'No messages yet' : '${_messages.length} messages',
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? Colors.white60 : Colors.black45,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        _appBarAction(Icons.brush_rounded, 'Whiteboard', _openWhiteboard, isDark),
        _appBarAction(Icons.refresh_rounded, 'Refresh', _loadMessages, isDark),
        const SizedBox(width: 6),
      ],
    );
  }

  Widget _appBarAction(
    IconData icon,
    String tooltip,
    VoidCallback onPressed,
    bool isDark,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: isDark ? Colors.white10 : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Icon(icon, size: 20),
            ),
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────
  //  EMPTY STATE
  // ─────────────────────────────────────────────────────────────
  Widget _buildEmptyState(bool isDark) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: const Color(0xFF4F46E5).withOpacity(.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.forum_rounded,
                size: 56,
                color: Color(0xFF4F46E5),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'No messages yet',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.white : const Color(0xFF1E293B),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Be the first to say hello to your study group!',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: isDark ? Colors.white54 : Colors.black45,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────
  //  DATE DIVIDER
  // ─────────────────────────────────────────────────────────────
  bool _shouldShowDateHeader(int index) {
    if (index == 0) return true;
    final current = DateTime.tryParse(
      _messages[index]['created_at']?.toString() ?? '',
    );
    final previous = DateTime.tryParse(
      _messages[index - 1]['created_at']?.toString() ?? '',
    );
    if (current == null || previous == null) return false;
    return current.year != previous.year ||
        current.month != previous.month ||
        current.day != previous.day;
  }

  Widget _buildDateDivider(dynamic value, bool isDark) {
    final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (date == null) return const SizedBox.shrink();
    final now = DateTime.now();
    String label;
    if (date.year == now.year &&
        date.month == now.month &&
        date.day == now.day) {
      label = 'Today';
    } else if (date.year == now.year &&
        date.month == now.month &&
        date.day == now.day - 1) {
      label = 'Yesterday';
    } else {
      const months = [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
      ];
      label = '${months[date.month - 1]} ${date.day}, ${date.year}';
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: Divider(
              color: isDark ? Colors.white12 : Colors.black12,
              thickness: 1,
            ),
          ),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(.04),
                  blurRadius: 6,
                ),
              ],
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white60 : Colors.black54,
              ),
            ),
          ),
          Expanded(
            child: Divider(
              color: isDark ? Colors.white12 : Colors.black12,
              thickness: 1,
            ),
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────
  //  RECORDING BANNER
  // ─────────────────────────────────────────────────────────────
  Widget _buildRecordingBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
      color: Colors.red.withOpacity(.1),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: const [
          _PulsingDot(),
          SizedBox(width: 10),
          Text(
            'Recording… tap stop to send',
            style: TextStyle(
              color: Colors.red,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────
  //  MESSAGE BUBBLE
  // ─────────────────────────────────────────────────────────────
  Widget _buildMessage(Map<String, dynamic> message) {
    final mine = message['sender_id']?.toString() == _userId;
    final profile = message['sender_profile'] is Map
        ? Map<String, dynamic>.from(message['sender_profile'])
        : <String, dynamic>{};
    final name = profile['full_name']?.toString().trim().isNotEmpty == true
        ? profile['full_name'].toString()
        : 'Student';

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: mine ? () => _deleteMessage(message) : null,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * .78,
          ),
          margin: const EdgeInsets.symmetric(vertical: 3, horizontal: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (!mine) ...[
                CircleAvatar(
                  radius: 14,
                  backgroundColor: const Color(0xFF4F46E5).withOpacity(.15),
                  child: Text(
                    name.isNotEmpty ? name[0].toUpperCase() : 'S',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF4F46E5),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    gradient: mine
                        ? const LinearGradient(
                            colors: [Color(0xFF4F46E5), Color(0xFF6366F1)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          )
                        : null,
                    color: mine ? null : const Color(0xFF263449),
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(18),
                      topRight: const Radius.circular(18),
                      bottomLeft: Radius.circular(mine ? 18 : 4),
                      bottomRight: Radius.circular(mine ? 4 : 18),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: (mine
                                ? const Color(0xFF4F46E5)
                                : Colors.black)
                            .withOpacity(.15),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!mine)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            name,
                            style: const TextStyle(
                              color: Color(0xFFFBBF24),
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      _messageBody(message),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            _formatTime(message['created_at']),
                            style: TextStyle(
                              color: Colors.white.withOpacity(.65),
                              fontSize: 10,
                            ),
                          ),
                          if (mine) ...[
                            const SizedBox(width: 4),
                            Icon(
                              Icons.done_all_rounded,
                              size: 13,
                              color: Colors.white.withOpacity(.7),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────
  //  INPUT BAR
  // ─────────────────────────────────────────────────────────────
  Widget _buildInputBar(bool isDark) {
    final hasText = _messageController.text.trim().isNotEmpty;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(.06),
              blurRadius: 12,
              offset: const Offset(0, -3),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            _circleButton(
              icon: Icons.add_rounded,
              isDark: isDark,
              onTap: _sending || _recording ? null : _showAttachmentOptions,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: TextField(
                  controller: _messageController,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  decoration: const InputDecoration(
                    hintText: 'Type a message…',
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                  ),
                  onSubmitted: (_) => _sendText(),
                ),
              ),
            ),
            const SizedBox(width: 6),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              transitionBuilder: (child, anim) =>
                  ScaleTransition(scale: anim, child: child),
              child: hasText || _sending
                  ? _gradientButton(
                      key: const ValueKey('send'),
                      onTap: _sending ? null : _sendText,
                      child: _sending
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(
                              Icons.send_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                    )
                  : _circleButton(
                      key: const ValueKey('mic'),
                      icon: _recording
                          ? Icons.stop_rounded
                          : Icons.mic_rounded,
                      isDark: isDark,
                      color: _recording ? Colors.red : null,
                      iconColor: _recording ? Colors.white : null,
                      onTap: _sending
                          ? null
                          : (_recording
                              ? _stopRecordingAndSend
                              : _startRecording),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _circleButton({
    Key? key,
    required IconData icon,
    required bool isDark,
    VoidCallback? onTap,
    Color? color,
    Color? iconColor,
  }) {
    return Material(
      key: key,
      color: color ?? (isDark ? Colors.white10 : const Color(0xFFF1F5F9)),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Icon(
            icon,
            size: 22,
            color: iconColor ??
                (isDark ? Colors.white70 : const Color(0xFF475569)),
          ),
        ),
      ),
    );
  }

  Widget _gradientButton({
    Key? key,
    required VoidCallback? onTap,
    required Widget child,
  }) {
    return Material(
      key: key,
      color: Colors.transparent,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Ink(
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              colors: [Color(0xFF4F46E5), Color(0xFF6366F1)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Padding(padding: const EdgeInsets.all(12), child: child),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  PULSING DOT (for recording banner)
// ─────────────────────────────────────────────────────────────
class _PulsingDot extends StatefulWidget {
  const _PulsingDot();
  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween(begin: .3, end: 1.0).animate(_c),
      child: Container(
        width: 10,
        height: 10,
        decoration: const BoxDecoration(
          color: Colors.red,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}