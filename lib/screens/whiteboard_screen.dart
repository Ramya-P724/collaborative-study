import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class WhiteboardScreen extends StatefulWidget {
  const WhiteboardScreen({
    super.key,
    required this.boardId,
    this.boardTitle = 'Study Whiteboard',
    this.callRoomId,
    this.isCallShared = false,
    this.isShareOwner = false,
  });

  final String boardId;
  final String boardTitle;
  final String? callRoomId;
  final bool isCallShared;
  final bool isShareOwner;

  @override
  State<WhiteboardScreen> createState() => _WhiteboardScreenState();
}

class _WhiteboardScreenState extends State<WhiteboardScreen>
    with TickerProviderStateMixin {
  final SupabaseClient _db = Supabase.instance.client;

  final List<_Stroke> _strokes = <_Stroke>[];
  final List<_Stroke> _redoStack = <_Stroke>[];

  RealtimeChannel? _channel;
  _Stroke? _activeStroke;

  Color _selectedColor = Colors.black;
  double _strokeWidth = 4;
  double _eraserWidth = 16;
  String _selectedTool = 'pen';

  bool _loading = true;
  bool _saving = false;
  bool _showTools = true;
  bool _showGrid = false;

  String? _error;

  // Animation controllers
  late AnimationController _fadeController;
  late AnimationController _slideController;
  late AnimationController _pulseController;
  late AnimationController _toolbarController;

  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;
  late Animation<double> _pulseAnimation;

  String? get _userId => _db.auth.currentUser?.id;

  static const List<Color> _colors = <Color>[
    Colors.black,
    Colors.red,
    Colors.blue,
    Colors.green,
    Colors.orange,
    Colors.purple,
    Colors.pink,
    Colors.teal,
    Colors.brown,
    Colors.white,
  ];

  static const Set<String> _shapeTools = <String>{
    'line',
    'rectangle',
    'circle',
    'arrow',
  };

  @override
  void initState() {
    super.initState();

    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _slideController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
    _toolbarController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
      value: 1.0,
    );

    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOutCubic,
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.15),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _slideController,
      curve: Curves.easeOutCubic,
    ));

    _pulseAnimation = Tween<double>(begin: 0.95, end: 1.05).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _fadeController.forward();
    _slideController.forward();

    _loadStrokes();
    _subscribeToChanges();
  }

  @override
  void dispose() {
    final channel = _channel;
    if (channel != null) {
      _db.removeChannel(channel);
    }
    _fadeController.dispose();
    _slideController.dispose();
    _pulseController.dispose();
    _toolbarController.dispose();
    super.dispose();
  }

  Future<void> _stopSharingWithCall() async {
    final roomId = widget.callRoomId;
    final userId = _userId;
    if (roomId == null || userId == null) return;
    try {
      await _db.from('whiteboard_call_shares').update({
        'is_active': false,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('room_id', roomId).eq('board_id', widget.boardId).eq('shared_by', userId);
      if (!mounted) return;
      _showMessage('Sharing stopped. The board and drawings are saved.');
      Navigator.of(context).pop();
    } catch (e) {
      _showMessage('Could not stop sharing: $e');
    }
  }

  // ------------------------------------------------------------
  // LOAD DRAWINGS
  // ------------------------------------------------------------

  Future<void> _loadStrokes() async {
    if (_userId == null) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Please sign in to use the whiteboard.';
      });
      return;
    }

    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final response = await _db
          .from('whiteboard_strokes')
          .select()
          .eq('board_id', widget.boardId)
          .order('created_at');

      final loaded = (response as List<dynamic>)
          .whereType<Map>()
          .map((row) => _Stroke.fromMap(Map<String, dynamic>.from(row)))
          .toList();

      if (!mounted) return;

      setState(() {
        final pendingStrokes =
            _strokes.where((stroke) => stroke.id == null).toList();
        _strokes
          ..clear()
          ..addAll(loaded)
          ..addAll(pendingStrokes);
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load drawings: $e';
      });
    }
  }

  // ------------------------------------------------------------
  // REALTIME COLLABORATION
  // ------------------------------------------------------------

  void _subscribeToChanges() {
    _channel = _db
        .channel('whiteboard-${widget.boardId}')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'whiteboard_strokes',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'board_id',
            value: widget.boardId,
          ),
          callback: (payload) {
            if (!mounted) return;
            final record = payload.newRecord;
            if (record.isEmpty) return;
            final stroke =
                _Stroke.fromMap(Map<String, dynamic>.from(record));
            if (stroke.id == null) return;

            setState(() {
              final exists =
                  _strokes.any((item) => item.id == stroke.id);
              if (exists) return;
              final pendingIndex = _strokes.indexWhere(
                (item) =>
                    item.id == null &&
                    item.userId == stroke.userId &&
                    item.tool == stroke.tool &&
                    item.points.length == stroke.points.length,
              );
              if (pendingIndex >= 0 && stroke.userId == _userId) {
                _strokes[pendingIndex] = stroke;
              } else {
                _strokes.add(stroke);
              }
            });
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.delete,
          schema: 'public',
          table: 'whiteboard_strokes',
          callback: (payload) {
            if (!mounted) return;
            final oldRecord = payload.oldRecord;
            final id = oldRecord['id']?.toString();
            final boardId = oldRecord['board_id']?.toString();
            if (id == null || boardId != widget.boardId) return;
            setState(() {
              _strokes.removeWhere((stroke) => stroke.id == id);
            });
          },
        )
        .subscribe();
  }

  // ------------------------------------------------------------
  // DRAWING
  // ------------------------------------------------------------

  Offset _normalizePoint(Offset point, Size size) {
    if (size.width <= 0 || size.height <= 0) return Offset.zero;
    return Offset(
      (point.dx / size.width).clamp(0.0, 1.0),
      (point.dy / size.height).clamp(0.0, 1.0),
    );
  }

  void _startStroke(Offset point, Size size) {
    if (_userId == null) {
      _showMessage('Please sign in before drawing.');
      return;
    }
    if (size.width <= 0 || size.height <= 0 || _selectedTool == 'text') {
      return;
    }
    HapticFeedback.lightImpact();
    final stroke = _Stroke(
      id: null,
      boardId: widget.boardId,
      userId: _userId!,
      points: <Offset>[_normalizePoint(point, size)],
      color: _colorToHex(_selectedColor),
      width: _selectedTool == 'eraser' ? _eraserWidth : _strokeWidth,
      tool: _selectedTool,
    );
    setState(() {
      _redoStack.clear();
      _activeStroke = stroke;
      _strokes.add(stroke);
    });
  }

  void _updateStroke(Offset point, Size size) {
    final active = _activeStroke;
    if (active == null || size.width <= 0 || size.height <= 0) return;
    final normalized = _normalizePoint(point, size);
    setState(() {
      if (_shapeTools.contains(active.tool)) {
        if (active.points.length == 1) {
          active.points.add(normalized);
        } else {
          active.points[1] = normalized;
        }
      } else {
        active.points.add(normalized);
      }
    });
  }

  Future<void> _finishStroke() async {
    final stroke = _activeStroke;
    _activeStroke = null;
    if (stroke != null) {
      await _saveStroke(stroke);
    }
  }

  // ------------------------------------------------------------
  // SAVE TO SUPABASE
  // ------------------------------------------------------------

  Future<void> _saveStroke(_Stroke stroke) async {
    final userId = _userId;
    if (userId == null) {
      _showMessage('Please sign in before saving drawings.');
      return;
    }
    if (mounted) setState(() => _saving = true);

    try {
      final points = stroke.points
          .map((point) => <String, dynamic>{'x': point.dx, 'y': point.dy})
          .toList();
      if (stroke.text != null && points.isNotEmpty) {
        points.first['text'] = stroke.text;
        points.first['_bold'] = stroke.bold;
        points.first['_align'] = stroke.alignment == TextAlign.center
            ? 'center'
            : stroke.alignment == TextAlign.right ? 'right' : 'left';
        points.first['_lineSpacing'] = stroke.lineSpacing;
      }
      final response = await _db
          .from('whiteboard_strokes')
          .insert(<String, dynamic>{
            'board_id': widget.boardId,
            'user_id': userId,
            'points': points,
            'color': stroke.color,
            'stroke_width': stroke.width,
            'tool': stroke.tool,
          })
          .select()
          .single();
      if (!mounted) return;
      final savedStroke =
          _Stroke.fromMap(Map<String, dynamic>.from(response));
      setState(() {
        final index = _strokes.indexOf(stroke);
        if (index >= 0) _strokes[index] = savedStroke;
      });
    } catch (e) {
      _showMessage('Could not save drawing: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ------------------------------------------------------------
  // UNDO AND REDO
  // ------------------------------------------------------------

  Future<void> _undo() async {
    final userId = _userId;
    if (userId == null) return;
    final index =
        _strokes.lastIndexWhere((stroke) => stroke.userId == userId);
    if (index < 0) return;
    final stroke = _strokes[index];
    HapticFeedback.selectionClick();
    try {
      if (stroke.id != null) {
        await _db
            .from('whiteboard_strokes')
            .delete()
            .eq('id', stroke.id!)
            .eq('user_id', userId);
      }
      if (!mounted) return;
      setState(() {
        _strokes.removeWhere((item) =>
            identical(item, stroke) ||
            (stroke.id != null && item.id == stroke.id));
        _redoStack.add(stroke);
      });
    } catch (e) {
      _showMessage('Undo failed: $e');
    }
  }

  Future<void> _redo() async {
    if (_redoStack.isEmpty || _userId == null) return;
    HapticFeedback.selectionClick();
    final oldStroke = _redoStack.removeLast();
    final restored = _Stroke(
      id: null,
      boardId: widget.boardId,
      userId: _userId!,
      points: List<Offset>.from(oldStroke.points),
      color: oldStroke.color,
      width: oldStroke.width,
      tool: oldStroke.tool,
      text: oldStroke.text,
      bold: oldStroke.bold,
      alignment: oldStroke.alignment,
      lineSpacing: oldStroke.lineSpacing,
    );
    setState(() => _strokes.add(restored));
    await _saveStroke(restored);
  }

  // ------------------------------------------------------------
  // CLEAR BOARD
  // ------------------------------------------------------------

  Future<void> _clearBoard() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return _AnimatedDialog(
          title: 'Clear whiteboard?',
          content:
              'This will delete all saved drawings on this board. Other collaborators may also lose their drawings.',
          confirmLabel: 'Clear board',
          confirmColor: Colors.red,
          onConfirm: () => Navigator.of(dialogContext).pop(true),
          onCancel: () => Navigator.of(dialogContext).pop(false),
        );
      },
    );
    if (confirmed != true || !mounted) return;
    try {
      await _db
          .from('whiteboard_strokes')
          .delete()
          .eq('board_id', widget.boardId);
      if (!mounted) return;
      setState(() {
        _strokes.clear();
        _redoStack.clear();
        _activeStroke = null;
      });
      _showMessage('Whiteboard cleared.');
    } catch (e) {
      _showMessage('Could not clear the board: $e');
    }
  }

  // ------------------------------------------------------------
  // ADD TEXT
  // ------------------------------------------------------------

  Future<void> _addText(Offset position, Size size) async {
    final userId = _userId;
    if (userId == null) {
      _showMessage('Please sign in before adding text.');
      return;
    }

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const _AddWhiteboardTextDialog(),
    );

    if (!mounted || result == null ||
        (result['text'] as String? ?? '').trim().isEmpty) return;
    final text = (result['text'] as String).trim();
    final alignmentValue = result['alignment'] as TextAlign? ?? TextAlign.left;

    final stroke = _Stroke(
      id: null,
      boardId: widget.boardId,
      userId: userId,
      points: <Offset>[_normalizePoint(position, size)],
      color: _colorToHex(_selectedColor),
      width: _strokeWidth,
      tool: 'text',
      text: text,
      bold: result['bold'] as bool? ?? false,
      alignment: alignmentValue,
      lineSpacing: result['lineSpacing'] as double? ?? 1.2,
    );

    setState(() {
      _redoStack.clear();
      _strokes.add(stroke);
    });
    await _saveStroke(stroke);
  }

  // ------------------------------------------------------------
  // TOOL AND COLOUR HELPERS
  // ------------------------------------------------------------

  void _selectTool(String tool) {
    HapticFeedback.selectionClick();
    setState(() => _selectedTool = tool);
  }

  void _selectColor(Color color) {
    HapticFeedback.selectionClick();
    setState(() {
      _selectedColor = color;
      if (_selectedTool == 'eraser') _selectedTool = 'pen';
    });
  }

  String _colorToHex(Color color) {
    return '#${color.toARGB32().toRadixString(16).substring(2).toUpperCase()}';
  }

  Future<void> _chooseCustomColor() async {
    const choices = <Color>[
      Color(0xFF000000), Color(0xFF434343), Color(0xFF666666),
      Color(0xFF999999), Color(0xFFB7B7B7), Color(0xFFD9D9D9),
      Color(0xFFFFFFFF), Color(0xFF980000), Color(0xFFFF0000),
      Color(0xFFFF9900), Color(0xFFFFFF00), Color(0xFF00FF00),
      Color(0xFF00FFFF), Color(0xFF4A86E8), Color(0xFF0000FF),
      Color(0xFF9900FF), Color(0xFFFF00FF), Color(0xFFE6B8AF),
      Color(0xFFF4CCCC), Color(0xFFFCE5CD), Color(0xFFFFF2CC),
      Color(0xFFD9EAD3), Color(0xFFD0E0E3), Color(0xFFC9DAF8),
      Color(0xFFCFE2F3), Color(0xFFD9D2E9), Color(0xFFEAD1DC),
      Color(0xFFCC4125), Color(0xFFE69138), Color(0xFFF1C232),
      Color(0xFF6AA84F), Color(0xFF45818E), Color(0xFF3C78D8),
      Color(0xFF674EA7), Color(0xFFA64D79), Color(0xFF783F04),
    ];

    final color = await showDialog<Color>(
      context: context,
      builder: (dialogContext) => _AnimatedDialog(
        title: 'Choose a colour',
        contentWidget: SizedBox(
          width: 340,
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 6,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 1,
            ),
            itemCount: choices.length,
            itemBuilder: (context, index) {
              final choice = choices[index];
              return Tooltip(
                message: _colorToHex(choice),
                child: _AnimatedColorSwatch(
                  color: choice,
                  onTap: () => Navigator.pop(dialogContext, choice),
                ),
              );
            },
          ),
        ),
        confirmLabel: null,
        onConfirm: () {},
        onCancel: () => Navigator.pop(dialogContext),
      ),
    );

    if (color != null && mounted) _selectColor(color);
  }

  void _openToolsSheet() {
    HapticFeedback.mediumImpact();
    final tools = <(String, String, IconData)>[
      ('pen', 'Pen', Icons.edit),
      ('eraser', 'Eraser', Icons.cleaning_services),
      ('line', 'Line', Icons.show_chart),
      ('rectangle', 'Rectangle', Icons.crop_square),
      ('circle', 'Circle', Icons.circle_outlined),
      ('arrow', 'Arrow', Icons.arrow_forward),
      ('text', 'Text', Icons.text_fields),
    ];
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => DraggableScrollableSheet(
        initialChildSize: 0.72,
        minChildSize: 0.45,
        maxChildSize: 0.92,
        expand: false,
        builder: (context, scrollController) => Container(
          decoration: const BoxDecoration(
            color: Color(0xFFF8F9FF),
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: SafeArea(
            child: ListView(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
              children: [
                Center(child: Container(
                  width: 42, height: 5,
                  decoration: BoxDecoration(color: Colors.grey.shade400,
                    borderRadius: BorderRadius.circular(8)),
                )),
                const SizedBox(height: 16),
                const Text('Whiteboard Tools',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 14),
                const Text('Choose a tool', style: TextStyle(
                  fontWeight: FontWeight.w600, color: Colors.black87)),
                const SizedBox(height: 10),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: tools.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4, mainAxisSpacing: 10, crossAxisSpacing: 10,
                    childAspectRatio: 1.05,
                  ),
                  itemBuilder: (context, index) {
                    final item = tools[index];
                    final selected = _selectedTool == item.$1;
                    return InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => setState(() => _selectedTool = item.$1),
                      child: Container(
                        decoration: BoxDecoration(
                          color: selected ? const Color(0xFFE0E7FF) : Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: selected
                            ? const Color(0xFF4F46E5) : const Color(0xFFCBD5E1),
                            width: selected ? 2 : 1),
                        ),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(item.$3, size: 25,
                              color: selected ? const Color(0xFF4338CA) : Colors.black87),
                            const SizedBox(height: 5),
                            Text(item.$2, style: const TextStyle(fontSize: 12),
                              textAlign: TextAlign.center),
                          ]),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 18),
                const Text('Choose a colour', style: TextStyle(
                  fontWeight: FontWeight.w600, color: Colors.black87)),
                const SizedBox(height: 10),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _colors.length + 1,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 6, mainAxisSpacing: 12, crossAxisSpacing: 12,
                  ),
                  itemBuilder: (context, index) {
                    if (index == _colors.length) {
                      return InkWell(
                        onTap: _chooseCustomColor,
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white, borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFF475569), width: 1.5),
                          ),
                          child: const Icon(Icons.palette, color: Color(0xFF4F46E5)),
                        ),
                      );
                    }
                    final color = _colors[index];
                    final selected = color.toARGB32() == _selectedColor.toARGB32();
                    return InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => _selectColor(color),
                      child: Container(
                        decoration: BoxDecoration(
                          color: color, shape: BoxShape.circle,
                          border: Border.all(
                            color: selected ? const Color(0xFF4F46E5) : Colors.blueGrey,
                            width: selected ? 3.5 : 1.5,
                          ),
                          boxShadow: selected ? const [BoxShadow(
                            color: Color(0x554F46E5), blurRadius: 7)] : null,
                        ),
                        child: selected ? Icon(Icons.check,
                          color: color.computeLuminance() > 0.55
                            ? Colors.black : Colors.white, size: 20) : null,
                      ),
                    );
                  },
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.pop(sheetContext),
                    icon: const Icon(Icons.check),
                    label: const Text('Done'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.info_outline, color: Colors.white, size: 18),
              const SizedBox(width: 8),
              Expanded(child: Text(message)),
            ],
          ),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          backgroundColor: Colors.indigo.shade700,
          margin: const EdgeInsets.all(12),
        ),
      );
  }

  // ------------------------------------------------------------
  // MAIN UI
  // ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0F2FF),
      body: FadeTransition(
        opacity: _fadeAnimation,
        child: SlideTransition(
          position: _slideAnimation,
          child: Column(
            children: <Widget>[
              _buildAppBar(),
              if (_showTools)
                SizeTransition(
                  sizeFactor: _toolbarController,
                  axisAlignment: -1.0,
                  child: _buildToolbar(),
                ),
              Expanded(child: _buildCanvas()),
              _buildStatusBar(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAppBar() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF6B7FFF), Color(0xFF9D7BFF), Color(0xFFB87BFF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: Color(0x406B7FFF),
            blurRadius: 20,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Row(
            children: <Widget>[
              IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back_ios_new,
                    color: Colors.white, size: 20),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.boardTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.2,
                      ),
                    ),
                    Row(
                      children: [
                        ScaleTransition(
                          scale: _pulseAnimation,
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: Color(0xFF4ADE80),
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Color(0x804ADE80),
                                  blurRadius: 6,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Live collaboration',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (widget.isCallShared &&
                  widget.isShareOwner &&
                  widget.callRoomId != null)
                _appBarAction(
                  icon: Icons.stop_circle_outlined,
                  tooltip: 'Stop sharing',
                  onTap: _stopSharingWithCall,
                ),
              _appBarAction(
                icon: Icons.undo,
                tooltip: 'Undo',
                onTap: _undo,
              ),
              _appBarAction(
                icon: Icons.redo,
                tooltip: 'Redo',
                enabled: _redoStack.isNotEmpty,
                onTap: _redo,
              ),
              _appBarAction(
                icon: Icons.delete_outline,
                tooltip: 'Clear board',
                onTap: _clearBoard,
              ),
              _appBarAction(
                icon: _showTools
                    ? Icons.keyboard_arrow_up
                    : Icons.build_circle_outlined,
                tooltip: _showTools ? 'Hide tools' : 'Show tools',
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _showTools = !_showTools);
                  if (_showTools) {
                    _toolbarController.forward();
                  } else {
                    _toolbarController.reverse();
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _appBarAction({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    bool enabled = true,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(40),
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: enabled ? 1.0 : 0.4,
              child: Icon(icon, color: Colors.white, size: 22),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCanvas() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFFF4F6FA),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF6B7FFF).withValues(alpha: 0.12),
              blurRadius: 30,
              offset: const Offset(0, 8),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = Size(constraints.maxWidth, constraints.maxHeight);
            if (size.width <= 0 || size.height <= 0) {
              return const SizedBox.expand();
            }
            return Stack(
              fit: StackFit.expand,
              children: <Widget>[
                const ColoredBox(
                  color: Color(0xFFF4F6FA),
                ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (details) {
                    if (_selectedTool == 'text') {
                      _addText(details.localPosition, size);
                    }
                  },
                  onPanStart: (details) =>
                      _startStroke(details.localPosition, size),
                  onPanUpdate: (details) =>
                      _updateStroke(details.localPosition, size),
                  onPanEnd: (_) => _finishStroke(),
                  onPanCancel: () => _finishStroke(),
                  child: CustomPaint(
                    size: size,
                    painter: _WhiteboardPainter(
                      List<_Stroke>.unmodifiable(_strokes),
                      showGrid: _showGrid,
                    ),
                  ),
                ),
                if (!_showTools)
                  Positioned(
                    top: 14,
                    right: 14,
                    child: ScaleTransition(
                      scale: _pulseAnimation,
                      child: FloatingActionButton.extended(
                        onPressed: _openToolsSheet,
                        icon: const Icon(Icons.build),
                        label: const Text('Tools'),
                        backgroundColor: const Color(0xFF6B7FFF),
                        foregroundColor: Colors.white,
                        elevation: 6,
                      ),
                    ),
                  ),
                if (_loading)
                  const Center(
                    child: CircularProgressIndicator(
                      color: Color(0xFF6B7FFF),
                      strokeWidth: 3,
                    ),
                  ),
                if (_error != null && !_loading)
                  Center(
                    child: _buildErrorCard(),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildErrorCard() {
    return Container(
      margin: const EdgeInsets.all(24),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline, size: 44, color: Colors.orange.shade400),
          const SizedBox(height: 12),
          Text(
            _error ?? 'Unable to load whiteboard.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _loadStrokes,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF6B7FFF),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Colors.white,
              const Color(0xFFF0F2FF),
            ],
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF6B7FFF).withValues(alpha: 0.08),
              blurRadius: 12,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: <Widget>[
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: _saving
                  ? Row(
                      key: const ValueKey('saving'),
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.orange.shade400,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'Saving...',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    )
                  : const Row(
                      key: ValueKey('ready'),
                      children: [
                        Icon(Icons.cloud_done_outlined,
                            size: 16, color: Color(0xFF4ADE80)),
                        SizedBox(width: 8),
                        Text(
                          'All changes saved',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
            ),
            const Spacer(),
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF6B7FFF).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                '${_strokes.length} items',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF6B7FFF),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------
  // TOOLBAR
  // ------------------------------------------------------------

  Widget _buildToolbar() {
    final tools = <(String, String, IconData)>[
      ('pen', 'Pen', Icons.edit),
      ('eraser', 'Eraser', Icons.cleaning_services),
      ('line', 'Line', Icons.show_chart),
      ('rectangle', 'Rectangle', Icons.crop_square),
      ('circle', 'Circle', Icons.circle_outlined),
      ('arrow', 'Arrow', Icons.arrow_forward),
      ('text', 'Text', Icons.text_fields),
    ];

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6B7FFF).withValues(alpha: 0.1),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: <Widget>[
              ...tools.map(
                (tool) => _toolButton(
                  icon: tool.$3,
                  label: tool.$2,
                  selected: _selectedTool == tool.$1,
                  onTap: () => _selectTool(tool.$1),
                ),
              ),
              Container(
                width: 1,
                height: 32,
                color: Colors.black12,
                margin: const EdgeInsets.symmetric(horizontal: 8),
              ),
              ..._colors.map(
                (color) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Tooltip(
                    message: _colorToHex(color),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => _selectColor(color),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOut,
                        width: _selectedColor == color ? 36 : 32,
                        height: _selectedColor == color ? 36 : 32,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _selectedColor == color
                                ? const Color(0xFF4F46E5)
                                : const Color(0xFF374151),
                            width: _selectedColor == color ? 3 : 1.5,
                          ),
                          boxShadow: _selectedColor == color
                              ? const [
                                  BoxShadow(
                                    color: Color(0x554F46E5),
                                    blurRadius: 8,
                                  ),
                                ]
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'More colours',
                onPressed: _openToolsSheet,
                icon: const Icon(Icons.palette_outlined,
                    color: Color(0xFF9D7BFF)),
              ),
              Container(
                width: 1,
                height: 32,
                color: Colors.black12,
                margin: const EdgeInsets.symmetric(horizontal: 8),
              ),
              Icon(
                _selectedTool == 'eraser'
                    ? Icons.cleaning_services
                    : Icons.brush_outlined,
                size: 19,
                color: const Color(0xFF6B7FFF),
              ),
              SizedBox(
                width: 115,
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    activeTrackColor: const Color(0xFF6B7FFF),
                    inactiveTrackColor:
                        const Color(0xFF6B7FFF).withValues(alpha: 0.15),
                    thumbColor: const Color(0xFF6B7FFF),
                    overlayColor:
                        const Color(0xFF6B7FFF).withValues(alpha: 0.15),
                    trackHeight: 4,
                  ),
                  child: Slider(
                    value: _selectedTool == 'eraser'
                        ? _eraserWidth
                        : _strokeWidth,
                    min: 1,
                    max: _selectedTool == 'eraser' ? 48 : 24,
                    divisions: _selectedTool == 'eraser' ? 47 : 23,
                    label:
                        '${(_selectedTool == 'eraser' ? _eraserWidth : _strokeWidth).round()} px',
                    onChanged: (value) {
                      setState(() {
                        if (_selectedTool == 'eraser') {
                          _eraserWidth = value;
                                                } else {
                          _strokeWidth = value;
                        }
                      });
                    },
                  ),
                ),
              ),
              IconButton(
                tooltip: _showGrid ? 'Hide grid' : 'Show grid',
                onPressed: () {
                  HapticFeedback.selectionClick();
                  setState(() => _showGrid = !_showGrid);
                },
                icon: Icon(
                  _showGrid ? Icons.grid_on : Icons.grid_off,
                  color: const Color(0xFF9D7BFF),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _toolButton({
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Tooltip(
        message: label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: selected
                    ? const Color(0xFF6B7FFF).withValues(alpha: 0.14)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: selected
                      ? const Color(0xFF6B7FFF).withValues(alpha: 0.5)
                      : Colors.transparent,
                ),
              ),
              child: Icon(
                icon,
                size: 21,
                color: selected ? const Color(0xFF6B7FFF) : Colors.black54,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================
// STROKE MODEL
// ============================================================

class _Stroke {
  _Stroke({
    required this.id,
    required this.boardId,
    required this.userId,
    required this.points,
    required this.color,
    required this.width,
    required this.tool,
    this.text,
    this.bold = false,
    this.alignment = TextAlign.left,
    this.lineSpacing = 1.2,
  });

  final String? id;
  final String boardId;
  final String userId;
  final List<Offset> points;
  final String color;
  final double width;
  final String tool;
  String? text;
  final bool bold;
  final TextAlign alignment;
  final double lineSpacing;

  factory _Stroke.fromMap(Map<String, dynamic> map) {
    final rawPoints = map['points'];
    final points = <Offset>[];
    String? text;
    bool bold = false;
    TextAlign alignment = TextAlign.left;
    double lineSpacing = 1.2;

    if (rawPoints is List) {
      for (final entry in rawPoints) {
        if (entry is Map) {
          final x = (entry['x'] as num?)?.toDouble() ?? 0.0;
          final y = (entry['y'] as num?)?.toDouble() ?? 0.0;
          points.add(Offset(x, y));
          final t = entry['text'];
          if (t is String && t.isNotEmpty) text = t;
          final b = entry['_bold'];
          if (b is bool) bold = b;
          final a = entry['_align']?.toString();
          if (a == 'center') alignment = TextAlign.center;
          if (a == 'right') alignment = TextAlign.right;
          final spacing = entry['_lineSpacing'];
          if (spacing is num) lineSpacing = spacing.toDouble();
        }
      }
    }

    return _Stroke(
      id: map['id']?.toString(),
      boardId: map['board_id']?.toString() ?? '',
      userId: map['user_id']?.toString() ?? '',
      points: points,
      color: map['color']?.toString() ?? '#000000',
      width: (map['stroke_width'] as num?)?.toDouble() ?? 4,
      tool: map['tool']?.toString() ?? 'pen',
      text: text,
      bold: bold,
      alignment: alignment,
      lineSpacing: lineSpacing,
    );
  }
}

// ============================================================
// CANVAS PAINTER
// ============================================================

class _WhiteboardPainter extends CustomPainter {
  _WhiteboardPainter(this.strokes, {this.showGrid = false});

  final List<_Stroke> strokes;
  final bool showGrid;

  @override
  void paint(Canvas canvas, Size size) {
    if (showGrid) {
      _paintGrid(canvas, size);
    }
    for (final stroke in strokes) {
      _paintStroke(canvas, stroke, size);
    }
  }

  void _paintGrid(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF6B7FFF).withValues(alpha: 0.07)
      ..strokeWidth = 1;
    const spacing = 28.0;
    for (double x = 0; x <= size.width; x += spacing) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y <= size.height; y += spacing) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  void _paintStroke(Canvas canvas, _Stroke stroke, Size size) {
    final color = _parseColor(stroke.color);
    final paint = Paint()
      ..color = color
      ..strokeWidth = stroke.width
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final points = stroke.points
        .map((p) => Offset(p.dx * size.width, p.dy * size.height))
        .toList();

    if (points.isEmpty) return;

    switch (stroke.tool) {
      case 'eraser':
        final erasePaint = Paint()
          ..color = const Color(0xFFF4F6FA)
          ..strokeWidth = stroke.width
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        _paintPath(canvas, points, erasePaint);
        break;
      case 'line':
      case 'arrow':
      case 'rectangle':
      case 'circle':
        if (points.length < 2) {
          canvas.drawCircle(points.first, stroke.width / 2,
              Paint()..color = color);
          return;
        }
        final start = points.first;
        final end = points.last;
        if (stroke.tool == 'line') {
          canvas.drawLine(start, end, paint);
        } else if (stroke.tool == 'arrow') {
          _paintArrow(canvas, start, end, paint, color);
        } else if (stroke.tool == 'rectangle') {
          final rect = Rect.fromPoints(start, end);
          canvas.drawRect(rect, paint);
        } else if (stroke.tool == 'circle') {
          final center = Offset(
            (start.dx + end.dx) / 2,
            (start.dy + end.dy) / 2,
          );
          final radius = (end - start).distance / 2;
          canvas.drawCircle(center, radius, paint);
        }
        break;
      case 'text':
        if (stroke.text != null && stroke.text!.isNotEmpty) {
          final tp = TextPainter(
            text: TextSpan(
              text: stroke.text,
              style: TextStyle(
                color: color,
                fontSize: math.max(stroke.width * 4, 14),
                fontWeight: stroke.bold ? FontWeight.bold : FontWeight.normal,
                height: stroke.lineSpacing,
              ),
            ),
            textAlign: stroke.alignment,
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: size.width * 0.82);
          final double textX = points.first.dx
              .clamp(8.0, math.max(8.0, size.width - tp.width - 8.0))
              .toDouble();
          final double textY = points.first.dy
              .clamp(8.0, math.max(8.0, size.height - tp.height - 8.0))
              .toDouble();
          tp.paint(canvas, Offset(textX, textY));
        }
        break;
      case 'pen':
      default:
        _paintPath(canvas, points, paint);
        break;
    }
  }

  void _paintPath(Canvas canvas, List<Offset> points, Paint paint) {
    if (points.length == 1) {
      canvas.drawCircle(points.first, paint.strokeWidth / 2,
          Paint()..color = paint.color);
      return;
    }
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (int i = 1; i < points.length; i++) {
      final prev = points[i - 1];
      final curr = points[i];
      final mid = Offset((prev.dx + curr.dx) / 2, (prev.dy + curr.dy) / 2);
      path.quadraticBezierTo(prev.dx, prev.dy, mid.dx, mid.dy);
    }
    path.lineTo(points.last.dx, points.last.dy);
    canvas.drawPath(path, paint);
  }

  void _paintArrow(
      Canvas canvas, Offset start, Offset end, Paint paint, Color color) {
    canvas.drawLine(start, end, paint);
    final angle = math.atan2(end.dy - start.dy, end.dx - start.dx);
    const arrowLength = 16.0;
    const arrowAngle = math.pi / 7;
    final p1 = Offset(
      end.dx - arrowLength * math.cos(angle - arrowAngle),
      end.dy - arrowLength * math.sin(angle - arrowAngle),
    );
    final p2 = Offset(
      end.dx - arrowLength * math.cos(angle + arrowAngle),
      end.dy - arrowLength * math.sin(angle + arrowAngle),
    );
    final headPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final path = Path()
      ..moveTo(end.dx, end.dy)
      ..lineTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy)
      ..close();
    canvas.drawPath(path, headPaint);
  }

  Color _parseColor(String hex) {
    try {
      final cleaned = hex.replaceAll('#', '');
      final value = int.parse(cleaned, radix: 16);
      return Color(cleaned.length == 6 ? 0xFF000000 | value : value);
    } catch (_) {
      return Colors.black;
    }
  }

  @override
  bool shouldRepaint(covariant _WhiteboardPainter oldDelegate) {
    return oldDelegate.strokes != strokes || oldDelegate.showGrid != showGrid;
  }
}

// ============================================================
// ANIMATED DIALOG
// ============================================================

class _AddWhiteboardTextDialog extends StatefulWidget {
  const _AddWhiteboardTextDialog();

  @override
  State<_AddWhiteboardTextDialog> createState() => _AddWhiteboardTextDialogState();
}

class _AddWhiteboardTextDialogState extends State<_AddWhiteboardTextDialog> {
  final TextEditingController _textController = TextEditingController();
  bool _bold = false;
  TextAlign _alignment = TextAlign.left;
  double _lineSpacing = 1.2;

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _AnimatedDialog(
      title: 'Add text',
      contentWidget: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _textController,
            autofocus: true,
            maxLines: 5,
            style: TextStyle(
              fontWeight: _bold ? FontWeight.bold : FontWeight.normal,
              height: _lineSpacing,
            ),
            textAlign: _alignment,
            decoration: InputDecoration(
              hintText: 'Enter your note',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilterChip(
                label: const Text('Bold'),
                avatar: const Icon(Icons.format_bold, size: 18),
                selected: _bold,
                onSelected: (v) => setState(() => _bold = v),
              ),
              ToggleButtons(
                isSelected: [
                  _alignment == TextAlign.left,
                  _alignment == TextAlign.center,
                  _alignment == TextAlign.right,
                ],
                onPressed: (i) => setState(() => _alignment =
                    i == 0 ? TextAlign.left : i == 1 ? TextAlign.center : TextAlign.right),
                children: const [
                  Icon(Icons.format_align_left),
                  Icon(Icons.format_align_center),
                  Icon(Icons.format_align_right),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Text('Line spacing'),
              const SizedBox(width: 8),
              Expanded(
                child: Slider(
                  value: _lineSpacing,
                  min: 0.8,
                  max: 2.4,
                  divisions: 8,
                  label: _lineSpacing.toStringAsFixed(1),
                  onChanged: (v) => setState(() => _lineSpacing = v),
                ),
              ),
              Text(_lineSpacing.toStringAsFixed(1)),
            ],
          ),
        ],
      ),
      confirmLabel: 'Add',
      onConfirm: () => Navigator.of(context).pop(<String, dynamic>{
        'text': _textController.text.trim(),
        'bold': _bold,
        'alignment': _alignment,
        'lineSpacing': _lineSpacing,
      }),
      onCancel: () => Navigator.of(context).pop(),
    );
  }
}

class _AnimatedDialog extends StatefulWidget {
  const _AnimatedDialog({
    required this.title,
    this.content,
    this.contentWidget,
    this.confirmLabel,
    this.confirmColor,
    required this.onConfirm,
    required this.onCancel,
  });

  final String title;
  final String? content;
  final Widget? contentWidget;
  final String? confirmLabel;
  final Color? confirmColor;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  State<_AnimatedDialog> createState() => _AnimatedDialogState();
}

class _AnimatedDialogState extends State<_AnimatedDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  )..forward();

  late final Animation<double> _scale = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutBack,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: _scale,
      child: Dialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (widget.content != null) ...[
                const SizedBox(height: 12),
                Text(
                  widget.content!,
                  style: const TextStyle(fontSize: 14, height: 1.4),
                ),
              ],
              if (widget.contentWidget != null) ...[
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.55,
                  ),
                  child: SingleChildScrollView(
                    child: widget.contentWidget!,
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: widget.onCancel,
                    child: const Text('Cancel'),
                  ),
                  if (widget.confirmLabel != null) ...[
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: widget.onConfirm,
                      style: FilledButton.styleFrom(
                        backgroundColor:
                            widget.confirmColor ?? const Color(0xFF6B7FFF),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(widget.confirmLabel!),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================
// ANIMATED COLOR SWATCH
// ============================================================

class _AnimatedColorSwatch extends StatefulWidget {
  const _AnimatedColorSwatch({required this.color, required this.onTap});

  final Color color;
  final VoidCallback onTap;

  @override
  State<_AnimatedColorSwatch> createState() => _AnimatedColorSwatchState();
}

class _AnimatedColorSwatchState extends State<_AnimatedColorSwatch> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.85 : 1.0,
        duration: const Duration(milliseconds: 120),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: widget.color,
            shape: BoxShape.circle,
            border: Border.all(
              color: const Color(0xFF374151),
              width: 1.5,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x22000000),
                blurRadius: 5,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: widget.color.computeLuminance() < 0.45
              ? const Icon(Icons.check, color: Colors.white, size: 18)
              : const Icon(Icons.check, color: Colors.black87, size: 18),
        ),
      ),
    );
  }
}