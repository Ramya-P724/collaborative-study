import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AiStudyAssistantScreen extends StatefulWidget {
  const AiStudyAssistantScreen({super.key});

  @override
  State<AiStudyAssistantScreen> createState() =>
      _AiStudyAssistantScreenState();
}

class _AiStudyAssistantScreenState extends State<AiStudyAssistantScreen>
    with TickerProviderStateMixin {
  final SupabaseClient _supabase = Supabase.instance.client;
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _focusNode = FocusNode();

  final List<Map<String, dynamic>> _messages = [];
  final List<Map<String, dynamic>> _conversations = [];

  String? _currentConversationId;
  String _currentConversationTitle = 'New Chat';
  bool _loadingHistory = true;
  bool _loadingConversations = false;
  bool _sending = false;

  // Animation controllers
  late AnimationController _pulseController;
  late AnimationController _fadeController;
  late AnimationController _slideController;
  late Animation<double> _pulseAnimation;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  // Gradient palette
  static const List<Color> _primaryGradient = [
    Color(0xFF6366F1),
    Color(0xFF8B5CF6),
    Color(0xFFA855F7),
  ];

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _slideController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );

    _pulseAnimation = Tween<double>(begin: 0.95, end: 1.05).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOut,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.1),
      end: Offset.zero,
    ).animate(
        CurvedAnimation(parent: _slideController, curve: Curves.easeOutCubic));

    _fadeController.forward();
    _slideController.forward();
    _loadConversations();
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    _pulseController.dispose();
    _fadeController.dispose();
    _slideController.dispose();
    super.dispose();
  }

  void _startNewChat() {
    if (_sending) return;
    setState(() {
      _currentConversationId = null;
      _currentConversationTitle = 'New Chat';
      _messages.clear();
      _loadingHistory = false;
    });
    _controller.clear();
    _slideController
      ..reset()
      ..forward();
  }

  Future<void> _loadConversations({bool openLatest = false}) async {
    final user = _supabase.auth.currentUser;
    if (user == null) {
      if (mounted) {
        setState(() {
          _loadingHistory = false;
          _loadingConversations = false;
        });
      }
      return;
    }

    if (mounted) setState(() => _loadingConversations = true);
    try {
      final response = await _supabase
          .from('ai_chat_conversations')
          .select('id, title, created_at, updated_at')
          .eq('user_id', user.id)
          .order('updated_at', ascending: false)
          .limit(100);

      if (!mounted) return;
      final conversations = (response as List)
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      setState(() {
        _conversations
          ..clear()
          ..addAll(conversations);
        _loadingConversations = false;
        _loadingHistory = false;
      });

      if (openLatest &&
          conversations.isNotEmpty &&
          _currentConversationId == null) {
        await _openConversation(conversations.first, closeDrawer: false);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingConversations = false;
        _loadingHistory = false;
      });
      _showError('Could not load conversations: $error');
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.error_outline, color: Colors.white, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(message)),
          ],
        ),
        backgroundColor: Colors.redAccent.shade400,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  void _showSuccess(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.check_circle_outline,
                color: Colors.white, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(message)),
          ],
        ),
        backgroundColor: const Color(0xFF10B981),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  Future<void> _openConversation(Map<String, dynamic> conversation,
      {bool closeDrawer = true}) async {
    if (_sending) return;
    final user = _supabase.auth.currentUser;
    if (user == null) return;

    final id = conversation['id']?.toString();
    if (id == null) return;

    setState(() {
      _loadingHistory = true;
      _currentConversationId = id;
      _currentConversationTitle =
          conversation['title']?.toString() ?? 'New Chat';
      _messages.clear();
    });

    try {
      final response = await _supabase
          .from('ai_chat_messages')
          .select('id, role, content, created_at')
          .eq('user_id', user.id)
          .eq('conversation_id', id)
          .order('created_at', ascending: true)
          .limit(200);

      if (!mounted) return;
      setState(() {
        _messages
          ..clear()
          ..addAll((response as List)
              .map((item) => Map<String, dynamic>.from(item)));
        _loadingHistory = false;
      });
      if (closeDrawer && mounted) {
        Navigator.of(context).maybePop();
      }
      _scrollToBottom();
      _slideController
        ..reset()
        ..forward();
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadingHistory = false);
      _showError('Could not open conversation: $error');
    }
  }

  Future<void> _renameConversation(
      Map<String, dynamic> conversation) async {
    final id = conversation['id']?.toString();
    if (id == null) return;
    final titleController = TextEditingController(
        text: conversation['title']?.toString() ?? 'New Chat');
    final title = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.indigo.shade50,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.edit_outlined, color: Colors.indigo),
            ),
            const SizedBox(width: 12),
            const Text('Rename conversation'),
          ],
        ),
        content: TextField(
          controller: titleController,
          autofocus: true,
          maxLength: 80,
          decoration: InputDecoration(
            labelText: 'Conversation name',
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Colors.indigo, width: 2),
            ),
          ),
          onSubmitted: (value) => Navigator.pop(dialogContext, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.indigo,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () =>
                Navigator.pop(dialogContext, titleController.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    titleController.dispose();
    if (title == null || title.trim().isEmpty || !mounted) return;
    final user = _supabase.auth.currentUser;
    if (user == null) return;

    try {
      await _supabase.from('ai_chat_conversations').update({
        'title': title.trim(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', id).eq('user_id', user.id);
      if (!mounted) return;
      if (_currentConversationId == id) {
        setState(() => _currentConversationTitle = title.trim());
      }
      await _loadConversations();
      _showSuccess('Conversation renamed.');
    } catch (error) {
      _showError('Could not rename conversation: $error');
    }
  }

  Future<void> _deleteConversation(
      Map<String, dynamic> conversation) async {
    if (_sending) return;
    final id = conversation['id']?.toString();
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.delete_outline, color: Colors.red),
            ),
            const SizedBox(width: 12),
            const Text('Delete conversation?'),
          ],
        ),
        content: Text(
            'Delete "${conversation['title'] ?? 'New Chat'}" and all its messages? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final user = _supabase.auth.currentUser;
    if (user == null) return;

    try {
      await _supabase
          .from('ai_chat_messages')
          .delete()
          .eq('user_id', user.id)
          .eq('conversation_id', id);
      await _supabase
          .from('ai_chat_conversations')
          .delete()
          .eq('user_id', user.id)
          .eq('id', id);
      if (!mounted) return;
      if (_currentConversationId == id) _startNewChat();
      await _loadConversations();
      _showSuccess('Conversation deleted.');
    } catch (error) {
      _showError('Could not delete conversation: $error');
    }
  }

  Future<void> _clearChatHistory() async {
    if (_sending) return;
    final user = _supabase.auth.currentUser;
    if (user == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(10),
              ),
              child:
                  const Icon(Icons.delete_sweep_outlined, color: Colors.red),
            ),
            const SizedBox(width: 12),
            const Text('Clear all history?'),
          ],
        ),
        content: const Text(
            'This permanently deletes all saved StudyMate conversations and messages.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete all'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _supabase
          .from('ai_chat_messages')
          .delete()
          .eq('user_id', user.id);
      await _supabase
          .from('ai_chat_conversations')
          .delete()
          .eq('user_id', user.id);
      if (!mounted) return;
      setState(() {
        _messages.clear();
        _conversations.clear();
        _currentConversationId = null;
        _currentConversationTitle = 'New Chat';
        _controller.clear();
      });
      Navigator.of(context).maybePop();
      _showSuccess('All AI history deleted.');
    } catch (error) {
      _showError('Could not clear history: $error');
    }
  }

  Future<void> _sendMessage([String? suggestedQuestion]) async {
    final question = (suggestedQuestion ?? _controller.text).trim();

    if (question.isEmpty || _sending) return;

    if (_supabase.auth.currentUser == null) {
      _showError('Please sign in to use the AI tutor.');
      return;
    }

    _controller.clear();
    _focusNode.unfocus();

    setState(() {
      _sending = true;
      _messages.add({
        'role': 'user',
        'content': question,
        'created_at': DateTime.now().toIso8601String(),
      });
    });

    _scrollToBottom();

    try {
      final response = await _supabase.functions.invoke(
        'study-assistant',
        body: {
          'question': question,
          'conversationId': _currentConversationId,
        },
      );

      if (response.status < 200 || response.status >= 300) {
        final data = response.data;
        final message = data is Map ? data['error']?.toString() : null;
        throw Exception(message ?? 'AI request failed (${response.status}).');
      }

      final data = response.data;

      if (data is! Map || data['answer'] == null) {
        throw Exception('The AI returned an invalid response.');
      }

      final answer = data['answer'].toString();
      final returnedConversationId = data['conversationId']?.toString();
      final returnedTitle = data['title']?.toString();

      if (returnedConversationId == null || returnedConversationId.isEmpty) {
        throw Exception('The AI response did not include a conversation ID.');
      }

      if (!mounted) return;

      setState(() {
        _currentConversationId = returnedConversationId;
        if (returnedTitle != null && returnedTitle.isNotEmpty) {
          _currentConversationTitle = returnedTitle;
        }
        _messages.add({
          'role': 'assistant',
          'content': answer,
          'created_at': DateTime.now().toIso8601String(),
        });
      });

      _scrollToBottom();
      await _loadConversations();
    } catch (error) {
      if (!mounted) return;
      _showError('Could not get an answer. $error');
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOutCubic,
      );
    });
  }

  String _formatTime(dynamic value) {
    if (value == null) return '';
    final date = DateTime.tryParse(value.toString());
    if (date == null) return '';
    final local = date.toLocal();
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute $period';
  }

  String _formatDate(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    if (date == null) return '';
    final local = date.toLocal();
    final now = DateTime.now();
    if (local.year == now.year &&
        local.month == now.month &&
        local.day == now.day) {
      return 'Today · ${_formatTime(value)}';
    }
    return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year}';
  }

  // ----------------------------- MARKDOWN PARSING -----------------------------

  List<InlineSpan> _parseInline(String text, {Color? baseColor}) {
    final spans = <InlineSpan>[];
    final pattern = RegExp(r'(\*\*.+?\*\*|`[^`]+`|\*[^*]+\*)');
    var lastIndex = 0;

    for (final match in pattern.allMatches(text)) {
      if (match.start > lastIndex) {
        spans.add(TextSpan(
          text: text.substring(lastIndex, match.start),
          style: TextStyle(color: baseColor),
        ));
      }

      final token = match.group(0)!;

      if (token.startsWith('**') && token.endsWith('**')) {
        spans.add(TextSpan(
          text: token.substring(2, token.length - 2),
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: baseColor,
          ),
        ));
      } else if (token.startsWith('`') && token.endsWith('`')) {
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFFEEF2FF),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFC7D2FE)),
            ),
            child: Text(
              token.substring(1, token.length - 1),
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                color: Color(0xFF6366F1),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ));
      } else if (token.startsWith('*') && token.endsWith('*')) {
        spans.add(TextSpan(
          text: token.substring(1, token.length - 1),
          style: TextStyle(
            fontStyle: FontStyle.italic,
            color: baseColor,
          ),
        ));
      }

      lastIndex = match.end;
    }

    if (lastIndex < text.length) {
      spans.add(TextSpan(
        text: text.substring(lastIndex),
        style: TextStyle(color: baseColor),
      ));
    }

    return spans;
  }

  Widget _buildFormattedAnswer(String content) {
    final lines = content.replaceAll('\r\n', '\n').split('\n');
    final widgets = <Widget>[];

    var inCodeBlock = false;
    var codeLanguage = '';
    final codeLines = <String>[];

    for (final originalLine in lines) {
      final line = originalLine.trimRight();
      final trimmed = line.trim();

      if (trimmed.startsWith('```')) {
        if (!inCodeBlock) {
          inCodeBlock = true;
          codeLanguage = trimmed.substring(3).trim();
          codeLines.clear();
        } else {
          widgets.add(_buildCodeBlock(codeLines.join('\n'), codeLanguage));
          inCodeBlock = false;
          codeLanguage = '';
          codeLines.clear();
        }
        continue;
      }

      if (inCodeBlock) {
        codeLines.add(line);
        continue;
      }

      if (RegExp(r'^([-*_]\s*){3,}$').hasMatch(trimmed)) {
        widgets.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Container(
            height: 1,
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [
                Color(0xFFE0E7FF),
                Color(0xFFC7D2FE),
                Color(0xFFE0E7FF),
              ]),
            ),
          ),
        ));
        continue;
      }

      if (trimmed.isEmpty) {
        widgets.add(const SizedBox(height: 8));
        continue;
      }

      final headingMatch = RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(trimmed);

      if (headingMatch != null) {
        final level = headingMatch.group(1)!.length;
        final heading = headingMatch.group(2)!;
        final fontSize = switch (level) {
          1 => 23.0,
          2 => 20.0,
          3 => 18.0,
          4 => 16.0,
          _ => 15.0,
        };

        widgets.add(Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 6),
          child: RichText(
            text: TextSpan(
              style: TextStyle(
                color: const Color(0xFF1F2937),
                fontSize: fontSize,
                fontWeight: FontWeight.bold,
                height: 1.35,
              ),
              children:
                  _parseInline(heading, baseColor: const Color(0xFF1F2937)),
            ),
          ),
        ));
        continue;
      }

      final bulletMatch = RegExp(r'^\s*[-*•]\s+(.+)$').firstMatch(line);
      if (bulletMatch != null) {
        widgets.add(Padding(
          padding: const EdgeInsets.only(left: 4, top: 3, bottom: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 7, right: 10),
                width: 7,
                height: 7,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(colors: _primaryGradient),
                  shape: BoxShape.circle,
                ),
              ),
              Expanded(
                child: RichText(
                  text: TextSpan(
                    style: const TextStyle(
                      color: Color(0xFF374151),
                      fontSize: 15,
                      height: 1.6,
                    ),
                    children: _parseInline(bulletMatch.group(1)!,
                        baseColor: const Color(0xFF374151)),
                  ),
                ),
              ),
            ],
          ),
        ));
        continue;
      }

      final numberedMatch =
          RegExp(r'^\s*(\d+)[.)]\s+(.+)$').firstMatch(line);
      if (numberedMatch != null) {
        widgets.add(Padding(
          padding: const EdgeInsets.only(left: 4, top: 3, bottom: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 24,
                height: 24,
                margin: const EdgeInsets.only(right: 10),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: _primaryGradient),
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: Text(
                  numberedMatch.group(1)!,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                    fontSize: 12,
                  ),
                ),
              ),
              Expanded(
                child: RichText(
                  text: TextSpan(
                    style: const TextStyle(
                      color: Color(0xFF374151),
                      fontSize: 15,
                      height: 1.6,
                    ),
                    children: _parseInline(numberedMatch.group(2)!,
                        baseColor: const Color(0xFF374151)),
                  ),
                ),
              ),
            ],
          ),
        ));
        continue;
      }

      widgets.add(RichText(
        text: TextSpan(
          style: const TextStyle(
            color: Color(0xFF374151),
            fontSize: 15,
            height: 1.65,
          ),
          children: _parseInline(line, baseColor: const Color(0xFF374151)),
        ),
      ));
    }

    if (inCodeBlock && codeLines.isNotEmpty) {
      widgets.add(_buildCodeBlock(codeLines.join('\n'), codeLanguage));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: widgets,
    );
  }

  Widget _buildCodeBlock(String code, String language) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1E1B4B), Color(0xFF312E81)],
        ),
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6366F1).withValues(alpha: 0.2),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (language.isNotEmpty)
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: const BoxDecoration(
                      color: Color(0xFFEF4444),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    width: 10,
                    height: 10,
                    decoration: const BoxDecoration(
                      color: Color(0xFFF59E0B),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    width: 10,
                    height: 10,
                    decoration: const BoxDecoration(
                      color: Color(0xFF10B981),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    language,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(14),
            child: SelectableText(
              code,
              style: const TextStyle(
                color: Color(0xFFE0E7FF),
                fontFamily: 'monospace',
                fontSize: 13,
                height: 1.6,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ----------------------------- MESSAGE BUBBLE -----------------------------

  Widget _buildMessage(Map<String, dynamic> message, int index) {
    final isUser = message['role'] == 'user';
    final content = message['content']?.toString() ?? '';

    return TweenAnimationBuilder<double>(
      key: ValueKey('msg-$index-${message['created_at']}'),
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Transform.translate(
          offset: Offset(isUser ? 30 * (1 - value) : -30 * (1 - value), 0),
          child: Opacity(opacity: value, child: child),
        );
      },
      child: Align(
        alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 560),
          margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: isUser
                ? const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: _primaryGradient,
                  )
                : null,
            color: isUser ? null : Colors.white,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(20),
              topRight: const Radius.circular(20),
              bottomLeft: Radius.circular(isUser ? 20 : 6),
              bottomRight: Radius.circular(isUser ? 6 : 20),
            ),
            border: isUser ? null : Border.all(color: const Color(0xFFEEF2FF)),
            boxShadow: [
              BoxShadow(
                color: isUser
                    ? const Color(0xFF6366F1).withValues(alpha: 0.25)
                    : Colors.black.withValues(alpha: 0.04),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!isUser) ...[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        gradient:
                            const LinearGradient(colors: _primaryGradient),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        Icons.auto_awesome,
                        color: Colors.white,
                        size: 13,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _currentConversationTitle,
                      style: const TextStyle(
                        color: Color(0xFF6366F1),
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              if (isUser)
                SelectableText(
                  content,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    height: 1.5,
                  ),
                )
              else
                _buildFormattedAnswer(content),
              const SizedBox(height: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.schedule,
                    size: 11,
                    color: isUser ? Colors.white70 : Colors.grey.shade500,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _formatTime(message['created_at']),
                    style: TextStyle(
                      fontSize: 10,
                      color: isUser ? Colors.white70 : Colors.grey.shade500,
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

  // ----------------------------- WELCOME SCREEN -----------------------------

  Widget _buildWelcome() {
    return FadeTransition(
      opacity: _fadeAnimation,
      child: SlideTransition(
        position: _slideAnimation,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ScaleTransition(
                  scale: _pulseAnimation,
                  child: Container(
                    width: 100,
                    height: 100,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: _primaryGradient,
                      ),
                      borderRadius: BorderRadius.circular(32),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF6366F1)
                              .withValues(alpha: 0.4),
                          blurRadius: 30,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.auto_awesome,
                      size: 50,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                const Text(
                  'Meet your AI Study Assistant',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1F2937),
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Ask questions, understand difficult concepts, '
                  'and get help with programming.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.grey.shade600,
                    height: 1.6,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 32),
                _suggestion(
                  Icons.school_outlined,
                  'Explain a difficult topic',
                  'Explain object-oriented programming with examples.',
                  const Color(0xFF6366F1),
                ),
                _suggestion(
                  Icons.code,
                  'Help me with coding',
                  'Explain the difference between a class and an object.',
                  const Color(0xFF8B5CF6),
                ),
                _suggestion(
                  Icons.calculate_outlined,
                  'Solve a study problem',
                  'Explain how to solve a quadratic equation step by step.',
                  const Color(0xFFA855F7),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _suggestion(
      IconData icon, String title, String question, Color color) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: _sending ? null : () => _sendMessage(question),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                  color: color.withValues(alpha: 0.2), width: 1.5),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: color, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      color: Color(0xFF374151),
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                ),
                Icon(Icons.arrow_forward_ios, size: 14, color: color),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ----------------------------- HISTORY DRAWER -----------------------------

  Widget _buildHistoryDrawer() {
    return Drawer(
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF8FAFF), Colors.white],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // ---------- FIXED
                            // ---------- FIXED HEADER ----------
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: _primaryGradient),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.auto_awesome,
                          color: Colors.white, size: 20),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('StudyMate',
                              style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF1F2937))),
                          Text('Chat history',
                              style: TextStyle(
                                  fontSize: 12, color: Color(0xFF6B7280))),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'New chat',
                      onPressed: () {
                        Navigator.of(context).maybePop();
                        _startNewChat();
                      },
                      icon: const Icon(Icons.add_comment_outlined,
                          color: Color(0xFF6366F1)),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              // ---------- CONVERSATION LIST ----------
              Expanded(
                child: _loadingConversations
                    ? const Center(
                        child: CircularProgressIndicator(
                            color: Color(0xFF6366F1)))
                    : _conversations.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.forum_outlined,
                                      size: 48,
                                      color: Colors.grey.shade400),
                                  const SizedBox(height: 12),
                                  Text('No conversations yet',
                                      style: TextStyle(
                                          color: Colors.grey.shade600,
                                          fontWeight: FontWeight.w600)),
                                  const SizedBox(height: 4),
                                  Text('Start a new chat to see it here.',
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.grey.shade500)),
                                ],
                              ),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            itemCount: _conversations.length,
                            itemBuilder: (context, index) {
                              final conversation = _conversations[index];
                              final isActive = conversation['id']?.toString() ==
                                  _currentConversationId;
                              return Container(
                                margin: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 2),
                                decoration: BoxDecoration(
                                  color: isActive
                                      ? const Color(0xFF6366F1)
                                          .withValues(alpha: 0.08)
                                      : null,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: ListTile(
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12)),
                                  leading: Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      color: isActive
                                          ? const Color(0xFF6366F1)
                                          : const Color(0xFFEEF2FF),
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                    child: Icon(Icons.chat_bubble_outline,
                                        size: 17,
                                        color: isActive
                                            ? Colors.white
                                            : const Color(0xFF6366F1)),
                                  ),
                                  title: Text(
                                    conversation['title']?.toString() ??
                                        'New Chat',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: isActive
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: const Color(0xFF374151),
                                    ),
                                  ),
                                  subtitle: Text(
                                    _formatDate(conversation['updated_at']),
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  trailing: PopupMenuButton<String>(
                                    icon: const Icon(Icons.more_vert,
                                        size: 18, color: Colors.grey),
                                    onSelected: (value) {
                                      if (value == 'rename') {
                                        _renameConversation(conversation);
                                      } else if (value == 'delete') {
                                        _deleteConversation(conversation);
                                      }
                                    },
                                    itemBuilder: (context) => const [
                                      PopupMenuItem(
                                        value: 'rename',
                                        child: Row(children: [
                                          Icon(Icons.edit_outlined, size: 18),
                                          SizedBox(width: 10),
                                          Text('Rename'),
                                        ]),
                                      ),
                                      PopupMenuItem(
                                        value: 'delete',
                                        child: Row(children: [
                                          Icon(Icons.delete_outline,
                                              size: 18, color: Colors.red),
                                          SizedBox(width: 10),
                                          Text('Delete',
                                              style:
                                                  TextStyle(color: Colors.red)),
                                        ]),
                                      ),
                                    ],
                                  ),
                                  onTap: _sending
                                      ? null
                                      : () => _openConversation(conversation),
                                ),
                              );
                            },
                          ),
              ),
              // ---------- FOOTER ----------
              if (_conversations.isNotEmpty) ...[
                const Divider(height: 1),
                ListTile(
                  onTap: _clearChatHistory,
                  leading: const Icon(Icons.delete_sweep_outlined,
                      color: Colors.red, size: 20),
                  title: const Text('Clear all history',
                      style: TextStyle(color: Colors.red, fontSize: 13)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ----------------------------- BUILD -----------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFF),
      drawer: _buildHistoryDrawer(),
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        leading: Builder(
          builder: (context) => IconButton(
            icon: const Icon(Icons.menu, color: Color(0xFF374151)),
            onPressed: () => Scaffold.of(context).openDrawer(),
          ),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('AI Study Assistant',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1F2937))),
            Text(
              _currentConversationTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 11, color: Color(0xFF6B7280)),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'New chat',
            onPressed: _sending ? null : _startNewChat,
            icon: const Icon(Icons.add, color: Color(0xFF6366F1)),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: const Color(0xFFEEF2FF)),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: _loadingHistory
                ? const Center(
                    child: CircularProgressIndicator(
                        color: Color(0xFF6366F1)))
                : _messages.isEmpty
                    ? _buildWelcome()
                    : ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.only(top: 12, bottom: 12),
                        itemCount: _messages.length +
                            (_sending ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index < _messages.length) {
                            return _buildMessage(_messages[index], index);
                          }
                          return _buildTypingIndicator();
                        },
                      ),
          ),
          _buildInputBar(),
        ],
      ),
    );
  }

  // ----------------------------- TYPING INDICATOR -----------------------------

  Widget _buildTypingIndicator() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(20),
            topRight: Radius.circular(20),
            bottomLeft: Radius.circular(6),
            bottomRight: Radius.circular(20),
          ),
          border: Border.all(color: const Color(0xFFEEF2FF)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2, color: Color(0xFF6366F1)),
            ),
            const SizedBox(width: 10),
            Text('StudyMate is thinking…',
                style: TextStyle(
                    fontSize: 13, color: Colors.grey.shade600)),
          ],
        ),
      ),
    );
  }

  // ----------------------------- INPUT BAR -----------------------------

  Widget _buildInputBar() {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        decoration: BoxDecoration(
          color: Colors.white,
          border: const Border(
              top: BorderSide(color: Color(0xFFEEF2FF))),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 12,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _controller,
                focusNode: _focusNode,
                minLines: 1,
                maxLines: 5,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _sendMessage(),
                decoration: InputDecoration(
                  hintText: 'Ask StudyMate anything…',
                  hintStyle: TextStyle(
                      color: Colors.grey.shade500, fontSize: 14),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFF),
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: const BorderSide(
                        color: Color(0xFFEEF2FF)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: const BorderSide(
                        color: Color(0xFF6366F1), width: 1.5),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              decoration: BoxDecoration(
                gradient: _sending
                    ? null
                    : const LinearGradient(colors: _primaryGradient),
                color: _sending ? Colors.grey.shade300 : null,
                shape: BoxShape.circle,
                boxShadow: _sending
                    ? null
                    : [
                        BoxShadow(
                          color: const Color(0xFF6366F1)
                              .withValues(alpha: 0.3),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
              ),
              child: IconButton(
                onPressed: _sending ? null : () => _sendMessage(),
                icon: const Icon(Icons.send_rounded,
                    color: Colors.white, size: 20),
              ),
            ),
          ],
        ),
      ),
    );
  }
}