import 'package:flutter/material.dart';

import 'service.dart';
import 'database.dart';
import 'recipe.dart';

// ======================================================
// DATA BEHIND THE CHAT
// ======================================================

class _ChatData {
  final String system;
  final Map<String, Recipe> recipesById;
  final bool hasChild;

  const _ChatData({
    required this.system,
    required this.recipesById,
    required this.hasChild,
  });
}

class _Message {
  final bool fromUser;
  final String text;
  final List<Recipe> recipes;
  final bool isError;

  const _Message({
    required this.fromUser,
    required this.text,
    this.recipes = const [],
    this.isError = false,
  });
}

final _recipeMarker = RegExp(r'\[\[recipe:([^\]]+)\]\]');

const _suggestions = [
  'Apa boleh saya masak dengan ayam, lobak merah dan nasi?',
  'Apa pengganti telur untuk anak saya?',
  'Apa pengganti susu penuh krim?',
];

// ======================================================
// CHATBOT SHEET
// ======================================================

class AIChatbotPage extends StatefulWidget {
  final String ownerId;
  final String? childId;

  const AIChatbotPage({super.key, required this.ownerId, this.childId});

  @override
  State<AIChatbotPage> createState() => _AIChatbotPageState();
}

class _AIChatbotPageState extends State<AIChatbotPage> {
  final _messageController = TextEditingController();
  final _service = ChatService();

  late final Future<_ChatData> _data = _loadData();

  final List<_Message> _messages = [];
  ScrollController? _listController;
  bool _loading = false;

  // Loads the child's age and allergies plus the app's recipes. If anything
  // fails the chat still works, just without personal details.
  Future<_ChatData> _loadData() async {
    var recipes = <Recipe>[];
    int? ageMonths;
    var allergies = <String>[];
    var hasChild = false;

    try {
      final db = DatabaseHelper.instance;

      recipes = (await db.getRecipes())
          .map((row) => Recipe.fromDatabase(Map<String, dynamic>.from(row)))
          .toList();

      final children = await db.getChildren(widget.ownerId);

      if (children.isNotEmpty) {
        final child = children.firstWhere(
          (c) => c['id'] == widget.childId,
          orElse: () => children.first,
        );

        hasChild = true;

        final birth = DateTime.tryParse(child['birth']?.toString() ?? '');

        if (birth != null) {
          final now = DateTime.now();
          var months = (now.year - birth.year) * 12 + now.month - birth.month;
          if (now.day < birth.day) months--;
          if (months >= 0) ageMonths = months;
        }

        final raw = child['foodAllergies'];
        if (raw is List) {
          allergies = raw
              .map((item) => item.toString().trim())
              .where((item) => item.isNotEmpty)
              .toList();
        }
      }
    } catch (e) {
      debugPrint('Chatbot could not load app data: $e');
    }

    return _ChatData(
      system: buildSystemPrompt(
        recipes: recipes,
        ageMonths: ageMonths,
        allergies: allergies,
      ),
      recipesById: {for (final recipe in recipes) recipe.id: recipe},
      hasChild: hasChild,
    );
  }

  Future<void> _sendMessage([String? preset]) async {
    final message = (preset ?? _messageController.text).trim();

    if (message.isEmpty || _loading) return;

    setState(() {
      _messages.add(_Message(fromUser: true, text: message));
      _messageController.clear();
      _loading = true;
    });
    _scrollToBottom();

    try {
      final data = await _data;

      // Only real replies go back to the AI. Error bubbles are skipped.
      final history = [
        for (final m in _messages)
          if (!m.isError) ChatTurn(fromUser: m.fromUser, text: m.text),
      ];

      final reply = await _service.ask(system: data.system, history: history);

      // Turn [[recipe:ID]] markers into tappable recipe buttons.
      final linked = <Recipe>[];
      for (final match in _recipeMarker.allMatches(reply)) {
        final recipe = data.recipesById[match.group(1)!.trim()];
        if (recipe != null && !linked.contains(recipe)) linked.add(recipe);
      }

      final cleaned = reply
          .replaceAll(_recipeMarker, '')
          .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
          .trim();

      if (!mounted) return;

      setState(() {
        _messages.add(
          _Message(fromUser: false, text: cleaned, recipes: linked),
        );
        _loading = false;
      });
    } on ChatServiceException catch (e) {
      if (!mounted) return;
      _showError(e.message, message);
    } catch (e) {
      debugPrint('Chatbot failed: $e');
      if (!mounted) return;
      _showError('Sesuatu tidak kena. Sila cuba lagi.', message);
    }

    _scrollToBottom();
  }

  // The failed question is removed from the history and put back in the
  // input box, so the parent can simply press send again.
  void _showError(String text, String failedQuestion) {
    setState(() {
      if (_messages.isNotEmpty && _messages.last.fromUser) {
        _messages.removeLast();
      }
      _messages.add(_Message(fromUser: false, text: text, isError: true));
      _messageController.text = failedQuestion;
      _loading = false;
    });
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final controller = _listController;

      if (controller != null && controller.hasClients) {
        controller.animateTo(
          controller.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  // ====================================================
  // BUILD
  // ====================================================

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, sheetScrollController) {
        _listController = sheetScrollController;

        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 12),
              Container(
                width: 42,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              _buildHeader(),
              const Divider(height: 1),
              Expanded(child: _buildMessages(sheetScrollController)),
              _buildInput(),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 12, 14),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.green.shade50,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.auto_awesome, color: Colors.green, size: 24),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Bot sembang siCILIK',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
                SizedBox(height: 3),
                Text(
                  'Teman memasak anda 💚',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.keyboard_arrow_down),
            tooltip: 'Tutup chatbot',
          ),
        ],
      ),
    );
  }

  Widget _buildMessages(ScrollController controller) {
    if (_messages.isEmpty) {
      return ListView(
        controller: controller,
        padding: const EdgeInsets.all(20),
        children: [
          const SizedBox(height: 20),
          Icon(Icons.restaurant_menu, size: 55, color: Colors.green.shade300),
          const SizedBox(height: 18),
          const Text(
            'Masak apa hari ini?',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            'Beritahu bahan-bahan yang anda ada, atau tanya apa yang boleh '
            'menggantikan sesuatu bahan. Saya akan cadangkan makanan yang '
            'sesuai dengan umur anak anda.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.grey.shade600,
              height: 1.5,
              fontSize: 14,
            ),
          ),
          FutureBuilder<_ChatData>(
            future: _data,
            builder: (context, snapshot) {
              if (snapshot.hasData && !snapshot.data!.hasChild) {
                return Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    'Tambah profil anak di tab Utama untuk cadangan yang '
                    'sesuai dengan umur.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.orange.shade800,
                      fontSize: 12,
                    ),
                  ),
                );
              }
              return const SizedBox.shrink();
            },
          ),
          const SizedBox(height: 20),
          for (final suggestion in _suggestions)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ActionChip(
                label: Text(suggestion),
                backgroundColor: Colors.green.shade50,
                side: BorderSide.none,
                onPressed: () => _sendMessage(suggestion),
              ),
            ),
        ],
      );
    }

    return ListView.builder(
      controller: controller,
      padding: const EdgeInsets.all(20),
      itemCount: _messages.length + (_loading ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _messages.length) return _buildThinking();

        final message = _messages[index];

        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: message.fromUser
              ? _buildUserBubble(message)
              : _buildReplyBubble(message),
        );
      },
    );
  }

  Widget _buildUserBubble(_Message message) {
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 280),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.green.shade600,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          message.text,
          style: const TextStyle(color: Colors.white, fontSize: 14),
        ),
      ),
    );
  }

  Widget _buildReplyBubble(_Message message) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: message.isError ? Colors.red.shade50 : Colors.green.shade50,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message.text,
              style: TextStyle(
                fontSize: 14,
                height: 1.6,
                color: message.isError ? Colors.red.shade900 : Colors.black87,
              ),
            ),
            if (message.recipes.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final recipe in message.recipes)
                    ActionChip(
                      avatar: Text(recipe.emoji),
                      label: Text('Lihat resipi: ${recipe.name}'),
                      backgroundColor: Colors.white,
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => RecipeDetailPage(recipe: recipe),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildThinking() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.grey.shade100,
          borderRadius: BorderRadius.circular(18),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 17,
              height: 17,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.green,
              ),
            ),
            SizedBox(width: 12),
            Text('Mencari sesuatu yang sedap...', style: TextStyle(fontSize: 13)),
          ],
        ),
      ),
    );
  }

  Widget _buildInput() {
    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: _messageController,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _sendMessage(),
              decoration: InputDecoration(
                hintText: 'Apa bahan-bahan yang kamu ada...',
                filled: true,
                fillColor: Colors.grey.shade100,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 13,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(25),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: _loading ? Colors.green.shade200 : Colors.green,
              shape: BoxShape.circle,
            ),
            child: IconButton(
              onPressed: _loading ? null : () => _sendMessage(),
              icon: const Icon(Icons.send_rounded, color: Colors.white, size: 21),
            ),
          ),
        ],
      ),
    );
  }
}