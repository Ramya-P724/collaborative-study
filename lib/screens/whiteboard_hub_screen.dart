import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'whiteboard_screen.dart';

class WhiteboardHubScreen extends StatefulWidget {
  const WhiteboardHubScreen({super.key, this.callRoomId});

  final String? callRoomId;

  @override
  State<WhiteboardHubScreen> createState() => _WhiteboardHubScreenState();
}

class _WhiteboardHubScreenState extends State<WhiteboardHubScreen>
    with SingleTickerProviderStateMixin {
  final SupabaseClient _supabase = Supabase.instance.client;
  final TextEditingController _titleController = TextEditingController();
  List<Map<String, dynamic>> _boards = <Map<String, dynamic>>[];
  bool _loading = true;
  bool _creating = false;
  String? _error;

  late AnimationController _headerController;
  late Animation<double> _headerFade;
  late Animation<Offset> _headerSlide;

  String? get _userId => _supabase.auth.currentUser?.id;

  @override
  void initState() {
    super.initState();
    _headerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _headerFade = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _headerController, curve: Curves.easeOut),
    );
    _headerSlide = Tween<Offset>(
      begin: const Offset(0, -0.3),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _headerController, curve: Curves.easeOutCubic),
    );
    _headerController.forward();
    _loadBoards();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _headerController.dispose();
    super.dispose();
  }

  Future<void> _loadBoards() async {
    if (_userId == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Please sign in to view your whiteboards.';
        });
      }
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _supabase
          .from('whiteboards')
          .select()
          .eq('created_by', _userId!)
          .order('created_at', ascending: false);
      if (!mounted) return;
      setState(() {
        _boards = (rows as List<dynamic>)
            .map((row) => Map<String, dynamic>.from(row as Map))
            .toList();
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error =
            'Could not load whiteboards. Check your whiteboards table columns and Supabase permissions.\n$error';
      });
    }
  }

  Future<void> _createBoard() async {
    if (_userId == null) {
      _showMessage('Please sign in first.');
      return;
    }
    _titleController.text = '';
    final title = await showDialog<String>(
      context: context,
      builder: (context) => _ThemedDialog(
        icon: Icons.draw_rounded,
        title: 'Create Whiteboard',
        child: TextField(
          controller: _titleController,
          autofocus: true,
          maxLength: 80,
          decoration: InputDecoration(
            labelText: 'Board name',
            hintText: 'e.g. Exam revision',
            prefixIcon: const Icon(Icons.edit_outlined),
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: Colors.indigo.shade100),
            ),
          ),
          onSubmitted: (value) => Navigator.pop(context, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, _titleController.text.trim()),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.indigo,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (title == null || title.trim().isEmpty) return;
    setState(() => _creating = true);
    try {
      final row = await _supabase.from('whiteboards').insert(<String, dynamic>{
        'title': title.trim(),
        'created_by': _userId,
        'board_type': 'private',
        'group_id': null,
        'invited_user_id': null,
      }).select().single();
      if (!mounted) return;
      final board = Map<String, dynamic>.from(row);
      setState(() => _boards.insert(0, board));
      _openBoard(board);
    } catch (error) {
      _showMessage('Could not create board: $error');
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  void _openBoard(Map<String, dynamic> board) {
    final id = board['id']?.toString();
    if (id == null || id.isEmpty) {
      _showMessage('This board has no id. Check the whiteboards table.');
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => WhiteboardScreen(
        boardId: id,
        boardTitle: board['title']?.toString() ?? 'Study Whiteboard',
      ),
    ));
  }

  Future<void> _shareBoardInCall(Map<String, dynamic> board) async {
    final roomId = widget.callRoomId;
    final boardId = board['id']?.toString();
    if (roomId == null || roomId.isEmpty || boardId == null || _userId == null) {
      _showMessage('Open the whiteboard hub from an active call to share.');
      return;
    }
    try {
      await _supabase.from('whiteboard_call_shares').upsert({
        'room_id': roomId,
        'board_id': boardId,
        'shared_by': _userId,
        'is_active': true,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'room_id');
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => WhiteboardScreen(
          boardId: boardId,
          boardTitle: board['title']?.toString() ?? 'Study Whiteboard',
          callRoomId: roomId,
          isCallShared: true,
          isShareOwner: true,
        ),
      ));
    } catch (e) {
      _showMessage(
          'Sharing failed. Check the SQL migration and Supabase RLS policies. $e');
    }
  }

  Future<void> _deleteBoard(Map<String, dynamic> board) async {
    final id = board['id']?.toString();
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => _ThemedDialog(
        icon: Icons.delete_outline_rounded,
        title: 'Delete whiteboard?',
        iconColor: Colors.redAccent,
        child: Text(
          'Delete "${board['title'] ?? 'Untitled board'}" and its saved drawings?',
          style: TextStyle(color: Colors.grey.shade700, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.redAccent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _supabase.from('whiteboard_strokes').delete().eq('board_id', id);
      await _supabase
          .from('whiteboards')
          .delete()
          .eq('id', id)
          .eq('created_by', _userId!);
      if (!mounted) return;
      setState(() => _boards.removeWhere((item) => item['id']?.toString() == id));
      _showMessage('Whiteboard deleted.');
    } catch (error) {
      _showMessage('Could not delete board: $error');
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          margin: const EdgeInsets.all(16),
        ),
      );
  }

  Widget _buildHeader() {
    return SlideTransition(
      position: _headerSlide,
      child: FadeTransition(
        opacity: _headerFade,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF3949AB),
                Color(0xFF5E35B1),
                Color(0xFF7E57C2),
              ],
            ),
            borderRadius: BorderRadius.only(
              bottomLeft: Radius.circular(32),
              bottomRight: Radius.circular(32),
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(
                        Icons.draw_rounded,
                        color: Colors.white,
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Whiteboards',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.5,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Sketch, brainstorm & collaborate',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Material(
                      color: Colors.white.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: _loadBoards,
                        child: const Padding(
                          padding: EdgeInsets.all(12),
                          child: Icon(
                            Icons.refresh_rounded,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                if (!_loading && _boards.isNotEmpty)
                  TweenAnimationBuilder<int>(
                    tween: IntTween(begin: 0, end: _boards.length),
                    duration: const Duration(milliseconds: 900),
                    curve: Curves.easeOutCubic,
                    builder: (context, value, child) {
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.18),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.3),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.dashboard_customize_rounded,
                              color: Colors.white,
                              size: 16,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '$value ${value == 1 ? 'board' : 'boards'}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                if (widget.callRoomId != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.green.withOpacity(0.25),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: Colors.greenAccent.withOpacity(0.4),
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.circle,
                          color: Colors.greenAccent,
                          size: 10,
                        ),
                        SizedBox(width: 6),
                        Text(
                          'In call — sharing available',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        const SizedBox(height: 60),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.0, end: 1.0),
          duration: const Duration(milliseconds: 700),
          curve: Curves.elasticOut,
          builder: (context, value, child) {
            return Transform.scale(scale: value, child: child);
          },
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 72),
            padding: const EdgeInsets.all(36),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.indigo.shade50,
                  Colors.purple.shade50,
                ],
              ),
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.indigo.withOpacity(0.15),
                  blurRadius: 30,
                  spreadRadius: 5,
                ),
              ],
            ),
            child: const Icon(
              Icons.draw_outlined,
              size: 72,
              color: Colors.indigo,
            ),
          ),
        ),
        const SizedBox(height: 28),
        const Center(
          child: Text(
            'No whiteboards yet',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: Color(0xFF2C2C54),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            child: Text(
              'Create a whiteboard for notes, diagrams and study sessions.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: Colors.grey.shade600,
                height: 1.5,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildErrorState() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        const SizedBox(height: 100),
        Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 32),
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.redAccent.withOpacity(0.1),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.error_outline_rounded,
                    size: 42,
                    color: Colors.redAccent,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.grey.shade700,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 20),
                _GradientButton(
                  icon: Icons.refresh_rounded,
                  label: 'Try Again',
                  onPressed: _loadBoards,
                  horizontalPadding: 24,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBoardsGrid() {
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 110),
      itemCount: _boards.length,
      separatorBuilder: (_, __) => const SizedBox(height: 14),
      itemBuilder: (context, index) {
        final board = _boards[index];
        final title = board['title']?.toString() ?? 'Untitled board';
        final createdAt = board['created_at']?.toString();

        return Card(
          color: Colors.white,
          elevation: 2,
          shadowColor: Colors.indigo.withOpacity(0.12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: Colors.indigo.shade50),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _openBoard(board),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Colors.indigo.shade50, Colors.purple.shade50],
                      ),
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: const Icon(Icons.draw_rounded, color: Colors.indigo, size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF2C2C54),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          createdAt == null || createdAt.isEmpty
                              ? 'Tap to open whiteboard'
                              : 'Created ${createdAt.split('T').first}',
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                        ),
                        const SizedBox(height: 8),
                        const Row(
                          children: [
                            Icon(Icons.open_in_new_rounded, size: 15, color: Colors.indigo),
                            SizedBox(width: 5),
                            Text('Open whiteboard', style: TextStyle(color: Colors.indigo, fontWeight: FontWeight.w600, fontSize: 12)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Board options',
                    onSelected: (value) {
                      if (value == 'open') _openBoard(board);
                      if (value == 'share') _shareBoardInCall(board);
                      if (value == 'delete') _deleteBoard(board);
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(value: 'open', child: ListTile(leading: Icon(Icons.open_in_new), title: Text('Open'), contentPadding: EdgeInsets.zero)),
                      if (widget.callRoomId != null)
                        const PopupMenuItem(value: 'share', child: ListTile(leading: Icon(Icons.screen_share_outlined), title: Text('Share in call'), contentPadding: EdgeInsets.zero)),
                      const PopupMenuItem(value: 'delete', child: ListTile(leading: Icon(Icons.delete_outline, color: Colors.red), title: Text('Delete'), contentPadding: EdgeInsets.zero)),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F8FC),
      body: Column(
        children: [
          _buildHeader(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _creating ? null : _createBoard,
                icon: _creating
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.add_rounded),
                label: Text(
                  _creating ? 'Creating...' : 'Create New Whiteboard',
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF5B4BFF),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadBoards,
              color: Colors.indigo,
              child: _loading
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: const [
                        SizedBox(height: 150),
                        Center(child: CircularProgressIndicator()),
                      ],
                    )
                  : _error != null
                      ? _buildErrorState()
                      : _boards.isEmpty
                          ? _buildEmptyState()
                          : _buildBoardsGrid(),
            ),
          ),
        ],
      ),
    );
  }
}

/// Animated card that slides + fades in with staggered delay.
class _AnimatedBoardCard extends StatefulWidget {
  final Map<String, dynamic> board;
  final int index;
  final bool inCall;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final VoidCallback onShare;

  const _AnimatedBoardCard({
    super.key,
    required this.board,
    required this.index,
    required this.inCall,
    required this.onTap,
    required this.onDelete,
    required this.onShare,
  });

  @override
  State<_AnimatedBoardCard> createState() => _AnimatedBoardCardState();
}

class _AnimatedBoardCardState extends State<_AnimatedBoardCard>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _fade;
  late Animation<Offset> _slide;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
    );
    final curve = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _fade = Tween<double>(begin: 0, end: 1).animate(curve);
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.25),
      end: Offset.zero,
    ).animate(curve);

    Future.delayed(Duration(milliseconds: 60 * widget.index), () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final board = widget.board;
    final title = board['title']?.toString() ?? 'Untitled board';
    final createdAt = board['created_at']?.toString();

    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(
        position: _slide,
        child: GestureDetector(
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: AnimatedScale(
            scale: _pressed ? 0.97 : 1.0,
            duration: const Duration(milliseconds: 120),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.indigo.withOpacity(0.08),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: widget.onTap,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Gradient top strip
                        Container(
                          height: 5,
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Color(0xFF5C6BC0), Color(0xFF7E57C2)],
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 46,
                                    height: 46,
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: [
                                          Colors.indigo.shade50,
                                          Colors.purple.shade50,
                                        ],
                                      ),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: const Icon(
                                      Icons.draw_rounded,
                                      color: Colors.indigo,
                                    ),
                                  ),
                                  const Spacer(),
                                  _buildMenu(),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Text(
                                title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF2C2C54),
                                  height: 1.3,
                                ),
                              ),
                              const Spacer(),
                              Row(
                                children: [
                                  const Icon(
                                    Icons.open_in_new_rounded,
                                    size: 15,
                                    color: Colors.indigo,
                                  ),
                                  const SizedBox(width: 6),
                                  const Text(
                                    'Open',
                                    style: TextStyle(
                                      color: Colors.indigo,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const Spacer(),
                                  if (createdAt != null)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.grey.shade100,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        createdAt.split('T').first,
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: Colors.grey.shade600,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMenu() {
    return PopupMenuButton<String>(
      tooltip: 'Board options',
      icon: Icon(Icons.more_vert_rounded, color: Colors.grey.shade400),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      onSelected: (value) {
        if (value == 'delete') widget.onDelete();
        if (value == 'share') widget.onShare();
      },
      itemBuilder: (_) => <PopupMenuEntry<String>>[
        if (widget.inCall)
          const PopupMenuItem<String>(
            value: 'share',
            child: ListTile(
              leading: Icon(Icons.share_outlined, color: Colors.indigo),
              title: Text('Share in this call'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        const PopupMenuItem<String>(
          value: 'delete',
          child: ListTile(
            leading: Icon(Icons.delete_outline, color: Colors.redAccent),
            title: Text('Delete board'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ],
    );
  }
}

/// Reusable gradient button.
class _GradientButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final double horizontalPadding;

  const _GradientButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.horizontalPadding = 20,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF5C6BC0), Color(0xFF7E57C2)],
        ),
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.indigo.withOpacity(0.3),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onPressed,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: horizontalPadding,
              vertical: 14,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: Colors.white, size: 20),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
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

/// Themed dialog for create/delete actions.
class _ThemedDialog extends StatelessWidget {
  final IconData icon;
  final String title;
  final Widget child;
  final List<Widget> actions;
  final Color? iconColor;

  const _ThemedDialog({
    required this.icon,
    required this.title,
    required this.child,
    required this.actions,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final tint = iconColor ?? Colors.indigo;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Colors.white, Color(0xFFF3F4FF)],
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        tint.withOpacity(0.8),
                        tint.withOpacity(0.6),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF2C2C54),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            child,
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                for (int i = 0; i < actions.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Flexible(child: actions[i]),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}