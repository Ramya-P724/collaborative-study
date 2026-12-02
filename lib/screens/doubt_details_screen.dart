import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DoubtDetailsScreen extends StatefulWidget {
  final Map<String, dynamic> doubt;

  const DoubtDetailsScreen({
    super.key,
    required this.doubt,
  });

  @override
  State<DoubtDetailsScreen> createState() => _DoubtDetailsScreenState();
}

class _DoubtDetailsScreenState extends State<DoubtDetailsScreen>
    with TickerProviderStateMixin {
  final SupabaseClient supabase = Supabase.instance.client;
  final TextEditingController answerController = TextEditingController();
  final FocusNode answerFocus = FocusNode();

  List<Map<String, dynamic>> answers = [];

  bool isLoading = true;
  bool isPosting = false;
  String? loadError;

  // ---------- Animations ----------
  late final AnimationController _headerController;
  late final AnimationController _listController;
  late final AnimationController _emptyPulseController;

  late final Animation<double> _headerFade;
  late final Animation<Offset> _headerSlide;
  late final Animation<double> _headerScale;

  late final Animation<double> _emptyPulse;

  // ---------- Palette ----------
  static const List<Color> _primaryGradient = [
    Color(0xFF6366F1),
    Color(0xFF8B5CF6),
    Color(0xFFA855F7),
  ];

  @override
  void initState() {
    super.initState();

    _headerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _listController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _emptyPulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);

    _headerFade = CurvedAnimation(
      parent: _headerController,
      curve: Curves.easeOut,
    );
    _headerSlide = Tween<Offset>(
      begin: const Offset(0, -0.06),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _headerController,
      curve: Curves.easeOutCubic,
    ));
    _headerScale = Tween<double>(begin: 0.96, end: 1.0).animate(
      CurvedAnimation(parent: _headerController, curve: Curves.easeOutCubic),
    );

    _emptyPulse = Tween<double>(begin: 0.92, end: 1.08).animate(
      CurvedAnimation(parent: _emptyPulseController, curve: Curves.easeInOut),
    );

    // Listen so the send button rebuilds as the user types.
    answerController.addListener(_onTextChanged);

    _headerController.forward();
    fetchAnswers();
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    answerController.removeListener(_onTextChanged);
    answerController.dispose();
    answerFocus.dispose();
    _headerController.dispose();
    _listController.dispose();
    _emptyPulseController.dispose();
    super.dispose();
  }

  // ---------- Snackbar ----------
  void showMessage(String message, {bool success = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          backgroundColor:
              success ? const Color(0xFF10B981) : Colors.redAccent.shade400,
          content: Row(
            children: [
              Icon(
                success ? Icons.check_circle_outline : Icons.error_outline,
                color: Colors.white,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      );
  }

  // ---------- Data ----------
  Future<void> fetchAnswers() async {
    setState(() {
      isLoading = true;
      loadError = null;
    });

    try {
      final response = await supabase
          .from('doubt_answers')
          .select('id, doubt_id, user_id, answer, created_at')
          .eq('doubt_id', widget.doubt['id'])
          .order('created_at', ascending: true);

      if (!mounted) return;

      setState(() {
        answers = List<Map<String, dynamic>>.from(response);
      });

      _listController
        ..reset()
        ..forward();
    } catch (error) {
      debugPrint('Fetch answers error: $error');
      if (!mounted) return;
      setState(() => loadError = error.toString());
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  Future<void> postAnswer() async {
    final answerText = answerController.text.trim();
    final user = supabase.auth.currentUser;

    if (user == null) {
      showMessage('Please log in to post an answer.');
      return;
    }
    if (answerText.isEmpty) {
      showMessage('Please enter your answer.');
      return;
    }
    if (isPosting) return;

    setState(() => isPosting = true);

    try {
      await supabase.from('doubt_answers').insert({
        'doubt_id': widget.doubt['id'],
        'user_id': user.id,
        'answer': answerText,
      });

      if (!mounted) return;

      answerController.clear();
      answerFocus.unfocus();
      showMessage('Your answer was posted successfully!', success: true);

      await fetchAnswers();
    } on PostgrestException catch (error) {
      debugPrint('Post answer error: ${error.message}');
      if (mounted) {
        showMessage('Could not post answer: ${error.message}');
      }
    } catch (error) {
      debugPrint('Unexpected answer error: $error');
      if (mounted) {
        showMessage('Something went wrong. Please try again.');
      }
    } finally {
      if (mounted) setState(() => isPosting = false);
    }
  }

  Future<void> deleteAnswer(Map<String, dynamic> answer) async {
    final user = supabase.auth.currentUser;

    if (user == null || user.id != answer['user_id']) {
      showMessage('You can delete only your own answers.');
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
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
            const Text('Delete Answer'),
          ],
        ),
        content: const Text(
          'Are you sure you want to delete this answer? This cannot be undone.',
        ),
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

    try {
      await supabase
          .from('doubt_answers')
          .delete()
          .eq('id', answer['id'])
          .eq('user_id', user.id);

      if (!mounted) return;
      showMessage('Answer deleted successfully.', success: true);
      await fetchAnswers();
    } on PostgrestException catch (error) {
      if (mounted) {
        showMessage('Could not delete answer: ${error.message}');
      }
    } catch (error) {
      if (mounted) {
        showMessage('Something went wrong while deleting.');
      }
    }
  }

  String formatDate(dynamic value) {
    if (value == null) return '';
    try {
      final date = DateTime.parse(value.toString()).toLocal();
      final day = date.day.toString().padLeft(2, '0');
      final month = date.month.toString().padLeft(2, '0');
      return '$day/$month/${date.year}';
    } catch (_) {
      return '';
    }
  }

  String _initials(String userId) {
    final clean = userId.replaceAll(RegExp(r'[^a-zA-Z]'), '');
    if (clean.isEmpty) return 'S';
    return clean.substring(0, clean.length >= 2 ? 2 : 1).toUpperCase();
  }

  // ---------- Answer card ----------
  Widget buildAnswerCard(Map<String, dynamic> answer, int index) {
    final currentUserId = supabase.auth.currentUser?.id;
    final isOwnAnswer =
        currentUserId != null && currentUserId == answer['user_id'];
    final date = formatDate(answer['created_at']);
    final userId = answer['user_id']?.toString() ?? '';

    return TweenAnimationBuilder<double>(
      key: ValueKey('ans-$index-${answer['id']}'),
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 350 + (index * 60).clamp(0, 400)),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Transform.translate(
          offset: Offset(0, 24 * (1 - value)),
          child: Opacity(opacity: value, child: child),
        );
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isOwnAnswer
                ? const Color(0xFF6366F1).withValues(alpha: 0.35)
                : const Color(0xFFEEF2FF),
            width: isOwnAnswer ? 1.5 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: isOwnAnswer
                            ? _primaryGradient
                            : const [
                                Color(0xFF14B8A6),
                                Color(0xFF06B6D4),
                              ],
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      _initials(userId),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isOwnAnswer ? 'Your Answer' : 'Student Answer',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: Color(0xFF1F2937),
                          ),
                        ),
                        if (date.isNotEmpty)
                          Row(
                            children: [
                              const Icon(
                                Icons.schedule,
                                size: 11,
                                color: Color(0xFF9CA3AF),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                date,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF9CA3AF),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  if (isOwnAnswer)
                    IconButton(
                      tooltip: 'Delete answer',
                      onPressed: () => deleteAnswer(answer),
                      icon: const Icon(
                        Icons.delete_outline,
                        color: Colors.red,
                        size: 20,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                answer['answer']?.toString() ?? '',
                style: const TextStyle(
                  fontSize: 15,
                  height: 1.55,
                  color: Color(0xFF374151),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------- Header (doubt card) ----------
  Widget _buildHeaderCard() {
    final title = widget.doubt['title']?.toString() ?? 'Untitled doubt';
    final description = widget.doubt['description']?.toString() ?? '';
    final subject = widget.doubt['subject']?.toString() ?? 'Other';

    return FadeTransition(
      opacity: _headerFade,
      child: SlideTransition(
        position: _headerSlide,
        child: ScaleTransition(
          scale: _headerScale,
          child: Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: _primaryGradient,
              ),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF6366F1).withValues(alpha: 0.35),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.help_outline,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Text(
                        'Academic Doubt',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          letterSpacing: 0.2,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.menu_book,
                              color: Colors.white,
                              size: 14,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              subject,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      height: 1.3,
                    ),
                  ),
                  if (description.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        description,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.95),
                          fontSize: 14,
                          height: 1.6,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ---------- Loading skeleton ----------
  Widget _buildSkeleton() {
    Widget bar(double width, {double height = 14}) => Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: const Color(0xFFEEF2FF),
            borderRadius: BorderRadius.circular(8),
          ),
        );

    return Column(
      children: List.generate(3, (i) {
        return TweenAnimationBuilder<double>(
          key: ValueKey('skel-$i'),
          tween: Tween(begin: 0.35, end: 1.0),
          duration: Duration(milliseconds: 700 + (i * 120)),
          curve: Curves.easeInOut,
          builder: (context, value, child) =>
              Opacity(opacity: value, child: child),
          child: Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFEEF2FF)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: const Color(0xFFEEF2FF),
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    const SizedBox(width: 10),
                    bar(120, height: 12),
                  ],
                ),
                const SizedBox(height: 14),
                bar(double.infinity, height: 12),
                const SizedBox(height: 8),
                bar(220, height: 12),
              ],
            ),
          ),
        );
      }),
    );
  }

  // ---------- Empty state ----------
  Widget _buildEmpty() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Center(
        child: Column(
          children: [
            ScaleTransition(
              scale: _emptyPulse,
              child: Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: _primaryGradient,
                  ),
                  borderRadius: BorderRadius.circular(26),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF6366F1).withValues(alpha: 0.3),
                      blurRadius: 22,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.forum_outlined,
                  color: Colors.white,
                  size: 40,
                ),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'No answers yet',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Color(0xFF1F2937),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Be the first student to help!',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.grey.shade600,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- Error state ----------
  Widget _buildError() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFFEE2E2)),
      ),
      child: Column(
        children: [
          const Icon(Icons.cloud_off_outlined,
              size: 36, color: Colors.redAccent),
          const SizedBox(height: 8),
          const Text(
            'Could not load answers.',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          TextButton.icon(
            onPressed: fetchAnswers,
            icon: const Icon(Icons.refresh),
            label: const Text('Try Again'),
          ),
        ],
      ),
    );
  }

  // ---------- Input bar ----------
  Widget _buildInputBar(bool isLoggedIn) {
    if (!isLoggedIn) {
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFF),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFEEF2FF)),
            ),
            child: Row(
              children: [
                const Icon(Icons.lock_outline,
                    color: Color(0xFF6366F1), size: 18),
                const SizedBox(width: 10),
                Text(
                  'Log in to post an answer.',
                  style: TextStyle(
                    color: Colors.grey.shade700,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final hasText = answerController.text.trim().isNotEmpty;

    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        decoration: BoxDecoration(
          color: Colors.white,
          border: const Border(top: BorderSide(color: Color(0xFFEEF2FF))),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 12,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFF),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: answerFocus.hasFocus
                            ? const Color(0xFF6366F1)
                            : const Color(0xFFEEF2FF),
                        width: answerFocus.hasFocus ? 1.5 : 1,
                      ),
                    ),
                    child: TextField(
                      controller: answerController,
                      focusNode: answerFocus,
                      minLines: 1,
                      maxLines: 5,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        hintText: 'Write your answer...',
                        hintStyle: TextStyle(fontSize: 14),
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                AnimatedScale(
                  scale: hasText ? 1.0 : 0.92,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      gradient: hasText && !isPosting
                          ? const LinearGradient(colors: _primaryGradient)
                          : null,
                      color: hasText && !isPosting
                          ? null
                          : Colors.grey.shade300,
                      shape: BoxShape.circle,
                      boxShadow: hasText && !isPosting
                          ? [
                              BoxShadow(
                                color: const Color(0xFF6366F1)
                                    .withValues(alpha: 0.35),
                                blurRadius: 12,
                                offset: const Offset(0, 4),
                              ),
                            ]
                          : null,
                    ),
                    child: IconButton(
                      tooltip: 'Post answer',
                      onPressed: isPosting ? null : postAnswer,
                      icon: isPosting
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
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                children: [
                  const Icon(Icons.info_outline,
                      size: 12, color: Color(0xFF9CA3AF)),
                  const SizedBox(width: 6),
                  Text(
                    'Be respectful and helpful.',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.grey.shade500,
                    ),
                  ),
                  const Spacer(),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: Text(
                      '${answerController.text.length}',
                      key: ValueKey(answerController.text.length),
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.grey.shade500,
                      ),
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

  // ---------- Build ----------
  @override
  Widget build(BuildContext context) {
    final isLoggedIn = supabase.auth.currentUser != null;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFF),
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        iconTheme: const IconThemeData(color: Color(0xFF374151)),
        title: const Text(
          'Doubt Details',
          style: TextStyle(
            color: Color(0xFF1F2937),
            fontWeight: FontWeight.bold,
            fontSize: 17,
          ),
        ),
        actions: [
          IconButton(
            onPressed: isLoading ? null : fetchAnswers,
            tooltip: 'Refresh answers',
            icon: const Icon(Icons.refresh, color: Color(0xFF6366F1)),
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
            child: RefreshIndicator(
              color: const Color(0xFF6366F1),
              onRefresh: fetchAnswers,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                children: [
                  _buildHeaderCard(),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      const Text(
                        'Answers',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 17,
                          color: Color(0xFF1F2937),
                        ),
                      ),
                      const SizedBox(width: 8),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 250),
                        transitionBuilder: (child, anim) =>
                            ScaleTransition(scale: anim, child: child),
                        child: Container(
                          key: ValueKey(answers.length),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                                colors: _primaryGradient),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            '${answers.length}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (isLoading)
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Color(0xFF6366F1),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (isLoading)
                    _buildSkeleton()
                  else if (loadError != null)
                    _buildError()
                  else if (answers.isEmpty)
                    _buildEmpty()
                  else
                    ...answers.asMap().entries.map(
                          (e) => buildAnswerCard(e.value, e.key),
                        ),
                ],
              ),
            ),
          ),
          _buildInputBar(isLoggedIn),
        ],
      ),
    );
  }
}